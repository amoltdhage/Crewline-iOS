import Combine
import Foundation
import Observation

// MARK: - AppSessionViewModel

@MainActor
@Observable
public final class AppSessionViewModel {
    private let container: DIContainer
    public var currentUser: User?
    public var isBootstrapping = true
    public var isLocked = false
    public var errorMessage: String?
    public var syncStatus: SyncStatusState = .idle(lastSyncedAt: nil)
    public var isOfflineSimulated = false

    private var syncObserverTask: Task<Void, Never>?

    public init(container: DIContainer) {
        self.container = container
    }

    public func bootstrap() async {
        isBootstrapping = true
        let session = await container.authService.currentSession()
        currentUser = session?.user
        isOfflineSimulated = await container.syncEngine.isSimulatedOffline()
        syncStatus = await container.syncEngine.currentStatus()
        startObservingSync()
        if currentUser != nil {
            await container.syncEngine.drain()
        }
        isBootstrapping = false
    }

    private func startObservingSync() {
        syncObserverTask?.cancel()
        syncObserverTask = Task { [weak self] in
            guard let self else { return }
            for await status in container.syncEngine.statusStream {
                self.syncStatus = status
            }
        }
    }

    public func signIn(email: String, password: String) async {
        errorMessage = nil
        do {
            let session = try await container.authService.signIn(email: email, password: password)
            currentUser = session.user
            isLocked = false
            await container.syncEngine.drain()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func signInDemo(role: UserRole) async {
        errorMessage = nil
        do {
            let session = try await container.authService.signInDemo(role: role)
            currentUser = session.user
            isLocked = false
            await container.syncEngine.drain()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func signOut() async {
        try? await container.authService.signOut()
        currentUser = nil
        isLocked = false
    }

    public func checkBiometricOnForeground() async {
        if await container.authService.needsBiometricUnlock(now: Date()) {
            isLocked = true
        }
    }

    public func unlockWithBiometrics() async {
        #if canImport(LocalAuthentication) && os(iOS)
        if let concrete = container.authService as? AuthService {
            let ok = await concrete.authenticateWithBiometrics()
            if ok {
                await container.authService.markBiometricUnlocked()
                isLocked = false
            }
            return
        }
        #endif
        await container.authService.markBiometricUnlocked()
        isLocked = false
    }

    public func toggleOfflineSimulation(_ offline: Bool) async {
        isOfflineSimulated = offline
        await container.syncEngine.setSimulatedOffline(offline)
        syncStatus = await container.syncEngine.currentStatus()
    }

    public func triggerManualSync() async {
        await container.syncEngine.drain()
        syncStatus = await container.syncEngine.currentStatus()
    }
}

// MARK: - TodayViewModel

@MainActor
@Observable
public final class TodayViewModel {
    public enum Segment: String, CaseIterable, Identifiable {
        case today = "Today"
        case upcoming = "Upcoming"
        case completed = "Completed"
        public var id: String { rawValue }
    }

    private let container: DIContainer
    private let user: User

    public var jobs: [WorkOrder] = []
    public var sitesByID: [String: Site] = [:]
    public var segment: Segment = .today
    public var isLoading = false
    public var errorMessage: String?

    public init(container: DIContainer, user: User) {
        self.container = container
        self.user = user
    }

    public var filteredJobs: [WorkOrder] {
        let cal = Calendar.current
        switch segment {
        case .today:
            return jobs.filter {
                $0.state != .approved && $0.state != .complete &&
                (cal.isDateInToday($0.scheduledFor) || $0.scheduledFor <= Date().addingTimeInterval(3600 * 14))
            }
        case .upcoming:
            return jobs.filter {
                $0.state != .approved && $0.state != .complete && $0.scheduledFor > Date().addingTimeInterval(3600 * 14)
            }
        case .completed:
            return jobs.filter {
                $0.state == .complete || $0.state == .pendingApproval || $0.state == .approved
            }
        }
    }

    public func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let ucase = FetchTodayJobsUCase(repository: container.workOrderRepo)
            async let fetchedJobs = ucase.execute(for: user)
            async let fetchedSites = container.workOrderRepo.fetchSites()
            let (j, s) = try await (fetchedJobs, fetchedSites)
            jobs = j
            sitesByID = Dictionary(uniqueKeysWithValues: s.map { ($0.id, $0) })
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    public func createDemoJob() async {
        let now = Date()
        let wo = WorkOrder(
            id: ULIDGenerator.generate(date: now),
            number: "WO-\(Int.random(in: 4100...4999))",
            title: "Emergency Valve & Pressure Check",
            description: "Field check requested by site operations.",
            priority: .high,
            state: .assigned,
            siteID: sitesByID.keys.first ?? "site_a",
            assignedTo: user.id,
            scheduledFor: now.addingTimeInterval(900),
            dueAt: now.addingTimeInterval(3600 * 4),
            templateVersionID: "tpl_compressor_v1",
            createdAt: now,
            updatedAt: now,
            localDirty: true
        )
        try? await container.workOrderRepo.create(wo)
        await load()
    }
}

// MARK: - JobDetailViewModel

@MainActor
@Observable
public final class JobDetailViewModel {
    private let container: DIContainer
    private let user: User
    public let workOrderID: String

    public var workOrder: WorkOrder?
    public var site: Site?
    public var asset: Asset?
    public var assignedTechnician: User?
    public var template: InspectionTemplate?
    public var responses: [InspectionResponse] = []
    public var attachments: [Attachment] = []
    public var laborEntries: [LaborEntry] = []
    public var partEntries: [PartEntry] = []
    public var timeline: [TimelineEvent] = []
    public var catalogItems: [CatalogItem] = []

    public var isLoading = false
    public var errorMessage: String?
    public var generatedPDFData: Data?
    public var showReportPreview = false

    public init(container: DIContainer, user: User, workOrderID: String) {
        self.container = container
        self.user = user
        self.workOrderID = workOrderID
    }

    public var laborMinutesTotal: Int {
        laborEntries.reduce(0) { $0 + $1.minutes }
    }

    public var totalLaborAndPartsCost: Double {
        let labor = laborEntries.reduce(0.0) { $0 + $1.totalCost }
        let parts = partEntries.reduce(0.0) { $0 + $1.totalCost }
        return labor + parts
    }

    public func load() async {
        isLoading = true
        errorMessage = nil
        do {
            guard let wo = try await container.workOrderRepo.fetchByID(workOrderID) else {
                errorMessage = "Work order not found."
                isLoading = false
                return
            }
            workOrder = wo
            site = try await container.workOrderRepo.fetchSite(id: wo.siteID)
            if let assetID = wo.assetID {
                let assets = try await container.workOrderRepo.fetchAssets(siteID: wo.siteID)
                asset = assets.first { $0.id == assetID }
            }
            let users = try await container.workOrderRepo.fetchUsers()
            assignedTechnician = users.first { $0.id == wo.assignedTo }

            if let tplID = wo.templateVersionID {
                template = try await container.templateRepo.fetchTemplate(id: tplID)
            } else {
                template = try await container.templateRepo.fetchLatestTemplates().first
            }

            responses = try await container.workOrderRepo.fetchResponses(workOrderID: wo.id)
            attachments = try await container.workOrderRepo.fetchAttachments(workOrderID: wo.id)
            laborEntries = try await container.workOrderRepo.fetchLaborEntries(workOrderID: wo.id)
            partEntries = try await container.workOrderRepo.fetchPartEntries(workOrderID: wo.id)
            timeline = try await container.workOrderRepo.fetchTimeline(workOrderID: wo.id)
            catalogItems = try await container.catalogRepo.fetchCatalogItems()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    public func performPrimaryTransition() async {
        guard let next = workOrder?.state.primaryNextState else { return }
        await transition(to: next)
    }

    public func transition(to nextState: WorkOrderState, blockerReason: String? = nil, blockerNote: String? = nil) async {
        errorMessage = nil
        do {
            let ucase = TransitionWorkOrderUCase(
                repository: container.workOrderRepo,
                templateRepository: container.templateRepo
            )
            let updated = try await ucase.execute(
                workOrderID: workOrderID,
                to: nextState,
                actor: user,
                blockerReason: blockerReason,
                blockerNote: blockerNote,
                geo: site?.geo
            )
            workOrder = updated
            await load()
            if nextState == .pendingApproval || nextState == .complete {
                generatePDFReport()
                showReportPreview = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addLaborEntry(startedAt: Date, minutes: Int, note: String) async {
        let entry = LaborEntry(
            id: ULIDGenerator.generate(),
            workOrderID: workOrderID,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(Double(minutes) * 60.0),
            minutes: minutes,
            hourlyRate: 110.0,
            note: note
        )
        do {
            try await container.workOrderRepo.saveLaborEntry(entry, actorID: user.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addPartEntry(catalogItem: CatalogItem, quantity: Double) async {
        let entry = PartEntry(
            id: ULIDGenerator.generate(),
            workOrderID: workOrderID,
            catalogItemID: catalogItem.id,
            itemName: catalogItem.name,
            sku: catalogItem.sku,
            quantity: quantity,
            unitCost: catalogItem.unitCost
        )
        do {
            try await container.workOrderRepo.savePartEntry(entry, actorID: user.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func saveAttachment(_ attachment: Attachment) async {
        do {
            try await container.workOrderRepo.saveAttachment(attachment, enqueueOutbox: true)
            let evt = TimelineEvent(
                id: ULIDGenerator.generate(),
                workOrderID: workOrderID,
                type: attachment.kind == .signature ? .signature : .attachment,
                actorID: user.id,
                at: Date(),
                geo: site?.geo,
                payloadJSON: "{\"attachmentID\":\"\(attachment.id)\",\"kind\":\"\(attachment.kind.rawValue)\"}"
            )
            try await container.workOrderRepo.appendTimelineEvent(evt, enqueueOutbox: false)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteAttachment(id: String) async {
        do {
            try await container.workOrderRepo.softDeleteAttachment(id: id, actorID: user.id)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func generatePDFReport() {
        guard let workOrder else { return }
        generatedPDFData = container.pdfRenderer.render(
            workOrder: workOrder,
            site: site,
            technicianName: assignedTechnician?.name ?? user.name,
            template: template,
            responses: responses,
            laborEntries: laborEntries,
            partEntries: partEntries,
            attachments: attachments
        )
    }
}

// MARK: - ChecklistViewModel

@MainActor
@Observable
public final class ChecklistViewModel {
    private let container: DIContainer
    private let user: User
    public let workOrderID: String
    public let template: InspectionTemplate

    public var answers: [String: String] = [:]
    public var evaluation: [String: ItemEvaluationState] = [:]
    public var validationError: String?
    public var isSaved = false

    public init(container: DIContainer, user: User, workOrderID: String, template: InspectionTemplate, existingResponses: [InspectionResponse]) {
        self.container = container
        self.user = user
        self.workOrderID = workOrderID
        self.template = template
        self.answers = Dictionary(uniqueKeysWithValues: existingResponses.map { ($0.itemID, $0.value) })
        self.evaluation = SmartLogicEngine.evaluate(template: template, answeredItems: self.answers)
    }

    public var progress: Double {
        let visibleItems = template.sections.flatMap(\.items).filter { evaluation[$0.id]?.isVisible ?? true }
        guard !visibleItems.isEmpty else { return 1.0 }
        let answeredCount = visibleItems.filter { !(answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        return Double(answeredCount) / Double(visibleItems.count)
    }

    public func setAnswer(_ value: String, for itemID: String) {
        answers[itemID] = value
        evaluation = SmartLogicEngine.evaluate(template: template, answeredItems: answers)
        validationError = nil
    }

    public func saveResponses(validateRequired: Bool) async -> Bool {
        if validateRequired {
            let missing = SmartLogicEngine.missingRequiredItems(template: template, answeredItems: answers)
            if !missing.isEmpty {
                validationError = "Please complete required item: \(missing[0].prompt)"
                return false
            }
        }
        let now = Date()
        let models = answers.map { key, val in
            InspectionResponse(workOrderID: workOrderID, itemID: key, value: val, answeredAt: now, answeredBy: user.id)
        }
        do {
            try await container.workOrderRepo.saveResponses(models, workOrderID: workOrderID, actorID: user.id)
            isSaved = true
            return true
        } catch {
            validationError = error.localizedDescription
            return false
        }
    }
}

// MARK: - DispatchBoardViewModel

@MainActor
@Observable
public final class DispatchBoardViewModel {
    private let container: DIContainer
    private let user: User

    public var workOrders: [WorkOrder] = []
    public var users: [User] = []
    public var sites: [Site] = []
    public var selectedSiteID: String?
    public var selectedTechID: String?
    public var selectedStateFilter: WorkOrderState?
    public var isLoading = false
    public var errorMessage: String?

    public let columns: [WorkOrderState] = [.assigned, .inProgress, .blocked, .pendingApproval]

    public init(container: DIContainer, user: User) {
        self.container = container
        self.user = user
    }

    public var technicians: [User] {
        users.filter { $0.role == .technician || $0.role == .admin }
    }

    public func jobs(for column: WorkOrderState) -> [WorkOrder] {
        workOrders.filter { wo in
            let matchesState: Bool
            if column == .inProgress {
                matchesState = (wo.state == .inProgress || wo.state == .enRoute || wo.state == .onSite)
            } else if column == .pendingApproval {
                matchesState = (wo.state == .pendingApproval || wo.state == .complete)
            } else {
                matchesState = (wo.state == column)
            }
            let matchesSite = selectedSiteID == nil || wo.siteID == selectedSiteID
            let matchesTech = selectedTechID == nil || wo.assignedTo == selectedTechID
            let matchesExplicit = selectedStateFilter == nil || wo.state == selectedStateFilter
            return matchesState && matchesSite && matchesTech && matchesExplicit
        }
    }

    public func load() async {
        isLoading = true
        do {
            async let wos = container.workOrderRepo.fetchAll(state: nil, siteID: nil, assignedTo: nil)
            async let usrs = container.workOrderRepo.fetchUsers()
            async let sts = container.workOrderRepo.fetchSites()
            (workOrders, users, sites) = try await (wos, usrs, sts)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    public func reassign(workOrderID: String, to technicianID: String) async {
        errorMessage = nil
        do {
            let ucase = ReassignWorkOrderUCase(repository: container.workOrderRepo)
            _ = try await ucase.execute(workOrderID: workOrderID, toUserID: technicianID, actor: user)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - ApprovalsViewModel

@MainActor
@Observable
public final class ApprovalsViewModel {
    private let container: DIContainer
    private let user: User

    public var pendingOrders: [WorkOrder] = []
    public var attachmentsByOrder: [String: [Attachment]] = [:]
    public var sitesByID: [String: Site] = [:]
    public var errorMessage: String?
    public var isLoading = false

    public init(container: DIContainer, user: User) {
        self.container = container
        self.user = user
    }

    public func load() async {
        isLoading = true
        do {
            let all = try await container.workOrderRepo.fetchAll(state: nil, siteID: nil, assignedTo: nil)
            pendingOrders = all.filter { $0.state == .pendingApproval || $0.state == .complete }
            let sites = try await container.workOrderRepo.fetchSites()
            sitesByID = Dictionary(uniqueKeysWithValues: sites.map { ($0.id, $0) })

            var map: [String: [Attachment]] = [:]
            for wo in pendingOrders {
                map[wo.id] = try await container.workOrderRepo.fetchAttachments(workOrderID: wo.id)
            }
            attachmentsByOrder = map
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    public func decide(workOrderID: String, decision: ApprovalDecision, note: String?) async {
        errorMessage = nil
        do {
            let ucase = ApproveWorkOrderUCase(repository: container.workOrderRepo)
            _ = try await ucase.execute(workOrderID: workOrderID, decision: decision, note: note, approver: user)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - AdminViewModel

@MainActor
@Observable
public final class AdminViewModel {
    private let container: DIContainer
    private let user: User

    public var templates: [InspectionTemplate] = []
    public var users: [User] = []
    public var sites: [Site] = []
    public var assets: [Asset] = []
    public var isLoading = false
    public var errorMessage: String?

    public init(container: DIContainer, user: User) {
        self.container = container
        self.user = user
    }

    public func load() async {
        isLoading = true
        do {
            async let tpls = container.templateRepo.fetchAllTemplates()
            async let usrs = container.workOrderRepo.fetchUsers()
            async let sts = container.workOrderRepo.fetchSites()
            async let asts = container.workOrderRepo.fetchAssets(siteID: nil)
            (templates, users, sites, assets) = try await (tpls, usrs, sts, asts)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    public func publishTemplate(_ draft: InspectionTemplate) async -> InspectionTemplate? {
        do {
            let published = try await container.templateRepo.publishTemplate(draft, actorID: user.id)
            await load()
            return published
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

// MARK: - InsightsViewModel

@MainActor
@Observable
public final class InsightsViewModel {
    private let container: DIContainer
    private let user: User

    public var summary: AnalyticsSummary?
    public var pendingOutboxCount: Int = 0
    public var isLoading = false

    public init(container: DIContainer, user: User) {
        self.container = container
        self.user = user
    }

    public func load() async {
        isLoading = true
        let assigned = user.permissions.canViewTeamAnalytics ? nil : user.id
        let orders = (try? await container.workOrderRepo.fetchAll(state: nil, siteID: nil, assignedTo: assigned)) ?? []
        let outbox = (try? await container.workOrderRepo.fetchPendingOutboxOperations()) ?? []
        pendingOutboxCount = outbox.count

        let completed = orders.filter { $0.state == .approved || $0.state == .complete || $0.state == .pendingApproval }.count
        let pending = orders.filter { $0.state == .pendingApproval }.count
        let blocked = orders.filter { $0.state == .blocked }.count
        let onTime = orders.filter { !$0.isOverdue }.count
        let sla = orders.isEmpty ? 1.0 : Double(onTime) / Double(orders.count)

        let stats = [
            DailyCompletionStat(dayLabel: "Mon", completed: 4, slaTarget: 4),
            DailyCompletionStat(dayLabel: "Tue", completed: 5, slaTarget: 4),
            DailyCompletionStat(dayLabel: "Wed", completed: 3, slaTarget: 4),
            DailyCompletionStat(dayLabel: "Thu", completed: 6, slaTarget: 5),
            DailyCompletionStat(dayLabel: "Fri", completed: max(completed, 2), slaTarget: 4)
        ]
        summary = AnalyticsSummary(
            totalWorkOrders: orders.count,
            completedCount: completed,
            pendingApprovalCount: pending,
            blockedCount: blocked,
            slaComplianceRate: sla,
            avgCompletionMinutes: 54,
            weeklyCompletions: stats
        )
        isLoading = false
    }
}
