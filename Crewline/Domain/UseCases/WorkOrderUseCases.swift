import Foundation

// MARK: - Use Cases (Clean Architecture Domain Layer)

public struct FetchTodayJobsUCase: Sendable {
    private let repository: WorkOrderRepositoryProtocol

    public init(repository: WorkOrderRepositoryProtocol) {
        self.repository = repository
    }

    public func execute(for user: User, stateFilter: WorkOrderState? = nil) async throws -> [WorkOrder] {
        let assignedFilter = user.permissions.canViewAllWorkOrders ? nil : user.id
        let jobs = try await repository.fetchToday(since: nil, state: stateFilter, assignedTo: assignedFilter)
        return jobs.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority < rhs.priority
            }
            return lhs.scheduledFor < rhs.scheduledFor
        }
    }
}

public struct TransitionWorkOrderUCase: Sendable {
    private let repository: WorkOrderRepositoryProtocol
    private let templateRepository: TemplateRepositoryProtocol
    private let dateProvider: DateProviding

    public init(
        repository: WorkOrderRepositoryProtocol,
        templateRepository: TemplateRepositoryProtocol,
        dateProvider: DateProviding = SystemDateProvider()
    ) {
        self.repository = repository
        self.templateRepository = templateRepository
        self.dateProvider = dateProvider
    }

    public func execute(
        workOrderID: String,
        to nextState: WorkOrderState,
        actor: User,
        blockerReason: String? = nil,
        blockerNote: String? = nil,
        geo: GeoCoordinate? = nil
    ) async throws -> WorkOrder {
        guard var order = try await repository.fetchByID(workOrderID) else {
            throw DomainError.notFound("Work order \(workOrderID)")
        }
        guard order.state.canTransition(to: nextState) else {
            throw DomainError.invalidStateTransition(from: order.state, to: nextState)
        }

        if nextState == .blocked {
            let trimmedReason = (blockerReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedNote = (blockerNote ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedReason.isEmpty || trimmedNote.isEmpty {
                throw DomainError.blockerReasonRequired
            }
            order.blockerReason = "\(trimmedReason): \(trimmedNote)"
        } else if nextState == .inProgress {
            order.blockerReason = nil
        }

        // Pin latest template version when work starts if not yet pinned (PRD FR-4)
        if nextState == .inProgress && order.templateVersionID == nil {
            if let latest = try await templateRepository.fetchLatestTemplates().first {
                order.templateVersionID = latest.id
            }
        }

        // Closure evidence gates (PRD FR-2)
        if nextState == .complete || nextState == .pendingApproval {
            try await validateClosureEvidence(for: order)
        }

        let now = dateProvider.now()
        let previousState = order.state
        order.state = nextState
        order.updatedAt = now
        order.localDirty = true
        try await repository.update(order)

        let payload = "{\"from\":\"\(previousState.rawValue)\",\"to\":\"\(nextState.rawValue)\",\"note\":\"\(Self.escapeJSON(blockerNote ?? ""))\"}"
        let event = TimelineEvent(
            id: ULIDGenerator.generate(date: now),
            workOrderID: order.id,
            type: .stateChange,
            actorID: actor.id,
            at: now,
            geo: geo,
            payloadJSON: payload
        )
        try await repository.appendTimelineEvent(event, enqueueOutbox: true)

        let op = SyncOperation(
            id: ULIDGenerator.generate(date: now),
            seq: Int64(now.timeIntervalSince1970 * 1000),
            kind: .stateChange,
            entityID: order.id,
            payload: payload,
            createdAt: now
        )
        try await repository.enqueueSyncOperation(op)
        return order
    }

    private func validateClosureEvidence(for order: WorkOrder) async throws {
        let attachments = try await repository.fetchAttachments(workOrderID: order.id)
            .filter { $0.deletedAt == nil }
        let hasPhoto = attachments.contains { $0.kind == .photo }
        let hasSignature = attachments.contains { $0.kind == .signature }

        if !hasPhoto {
            throw DomainError.missingClosureEvidence("At least 1 inspection photo is required.")
        }
        if !hasSignature {
            throw DomainError.missingClosureEvidence("Customer signature is required.")
        }

        if let templateID = order.templateVersionID,
           let template = try await templateRepository.fetchTemplate(id: templateID) {
            let responses = try await repository.fetchResponses(workOrderID: order.id)
            let map = Dictionary(uniqueKeysWithValues: responses.map { ($0.itemID, $0.value) })
            let missing = SmartLogicEngine.missingRequiredItems(template: template, answeredItems: map)
            if !missing.isEmpty {
                throw DomainError.missingClosureEvidence("Complete required checklist item: \(missing[0].prompt)")
            }
        }
    }

    private static func escapeJSON(_ str: String) -> String {
        str.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}

public struct ReassignWorkOrderUCase: Sendable {
    private let repository: WorkOrderRepositoryProtocol
    private let dateProvider: DateProviding

    public init(repository: WorkOrderRepositoryProtocol, dateProvider: DateProviding = SystemDateProvider()) {
        self.repository = repository
        self.dateProvider = dateProvider
    }

    public func execute(workOrderID: String, toUserID: String, actor: User) async throws -> WorkOrder {
        guard actor.permissions.canAssignOrReassign else {
            throw DomainError.unauthorized("Only Dispatchers, Managers, or Admins can reassign work orders.")
        }
        guard var order = try await repository.fetchByID(workOrderID) else {
            throw DomainError.notFound("Work order \(workOrderID)")
        }

        let now = dateProvider.now()
        let previous = order.assignedTo ?? "unassigned"
        order.assignedTo = toUserID
        if order.state == .blocked {
            order.state = .assigned
        }
        order.updatedAt = now
        order.localDirty = true
        try await repository.update(order)

        let payload = "{\"from\":\"\(previous)\",\"to\":\"\(toUserID)\"}"
        let event = TimelineEvent(
            id: ULIDGenerator.generate(date: now),
            workOrderID: order.id,
            type: .reassigned,
            actorID: actor.id,
            at: now,
            payloadJSON: payload
        )
        try await repository.appendTimelineEvent(event, enqueueOutbox: true)

        let op = SyncOperation(
            id: ULIDGenerator.generate(date: now),
            seq: Int64(now.timeIntervalSince1970 * 1000),
            kind: .stateChange,
            entityID: order.id,
            payload: "{\"action\":\"reassign\",\"assignedTo\":\"\(toUserID)\"}",
            createdAt: now
        )
        try await repository.enqueueSyncOperation(op)
        return order
    }
}

public struct ApproveWorkOrderUCase: Sendable {
    private let repository: WorkOrderRepositoryProtocol
    private let dateProvider: DateProviding

    public init(repository: WorkOrderRepositoryProtocol, dateProvider: DateProviding = SystemDateProvider()) {
        self.repository = repository
        self.dateProvider = dateProvider
    }

    public func execute(
        workOrderID: String,
        decision: ApprovalDecision,
        note: String?,
        approver: User
    ) async throws -> WorkOrder {
        guard approver.permissions.canApproveWorkOrders else {
            throw DomainError.unauthorized("Only Operations Managers or Admins can approve work orders.")
        }
        guard var order = try await repository.fetchByID(workOrderID) else {
            throw DomainError.notFound("Work order \(workOrderID)")
        }

        let trimmedNote = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if decision == .rejected && trimmedNote.isEmpty {
            throw DomainError.rejectionNoteRequired
        }

        let now = dateProvider.now()
        let nextState: WorkOrderState = (decision == .approved) ? .approved : .inProgress
        guard order.state.canTransition(to: nextState) || order.state == .complete else {
            throw DomainError.invalidStateTransition(from: order.state, to: nextState)
        }

        let previous = order.state
        order.state = nextState
        order.rejectionNote = (decision == .rejected) ? trimmedNote : nil
        order.updatedAt = now
        order.localDirty = true
        try await repository.update(order)

        let approval = Approval(
            id: ULIDGenerator.generate(date: now),
            workOrderID: order.id,
            approverID: approver.id,
            decision: decision,
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            at: now
        )
        try await repository.saveApproval(approval)

        let payload = "{\"from\":\"\(previous.rawValue)\",\"to\":\"\(nextState.rawValue)\",\"decision\":\"\(decision.rawValue)\"}"
        let event = TimelineEvent(
            id: ULIDGenerator.generate(date: now),
            workOrderID: order.id,
            type: .stateChange,
            actorID: approver.id,
            at: now,
            payloadJSON: payload
        )
        try await repository.appendTimelineEvent(event, enqueueOutbox: true)

        let op = SyncOperation(
            id: ULIDGenerator.generate(date: now),
            seq: Int64(now.timeIntervalSince1970 * 1000),
            kind: .stateChange,
            entityID: order.id,
            payload: payload,
            createdAt: now
        )
        try await repository.enqueueSyncOperation(op)
        return order
    }
}
