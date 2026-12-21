@preconcurrency import CoreData
import Foundation
import OSLog

/// Actor-isolated offline-first SyncEngine (Architecture §1.8 & PRD §11).
/// - Serializes outbox draining per `entityID` (FIFO ordering within a work order is sacred).
/// - Parallelizes independent entity groups via `TaskGroup` capped at `maxConcurrency = 4`.
/// - Runs Pull → Push → Pull reconciliation and handles `409 Conflict` batch rejection by
///   appending a `.batchRejected` TimelineEvent and re-queuing operations singly.
public actor SyncEngine: SyncEngineProtocol {
    private static let logger = Logger(subsystem: "io.crewline.app", category: "SyncEngine")

    private let persistence: PersistenceController
    private let api: APIServiceProtocol
    private let authService: AuthServiceProtocol
    private let maxConcurrency: Int

    private var simulatedOffline = false
    private var isDraining = false
    private var lastSyncedAt: Date?
    private var lastSyncCursor: String?
    private var status: SyncStatusState = .idle(lastSyncedAt: nil)
    private var continuations: [UUID: AsyncStream<SyncStatusState>.Continuation] = [:]

    public nonisolated let statusStream: AsyncStream<SyncStatusState>

    public init(
        persistence: PersistenceController,
        api: APIServiceProtocol,
        authService: AuthServiceProtocol,
        maxConcurrency: Int = 4
    ) {
        self.persistence = persistence
        self.api = api
        self.authService = authService
        self.maxConcurrency = max(1, maxConcurrency)

        var capturedContinuation: AsyncStream<SyncStatusState>.Continuation?
        self.statusStream = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        if let continuation = capturedContinuation {
            let token = UUID()
            self.continuations[token] = continuation
        }
    }

    public func currentStatus() async -> SyncStatusState {
        status
    }

    public func setSimulatedOffline(_ offline: Bool) async {
        simulatedOffline = offline
        let pending = (try? await pendingOperationCount()) ?? 0
        if offline {
            updateStatus(.offline(pendingCount: pending))
        } else {
            await drain()
        }
    }

    public func isSimulatedOffline() async -> Bool {
        simulatedOffline
    }

    public func pullDelta() async {
        guard !simulatedOffline else { return }
        let token = await authService.currentSession()?.accessToken
        let actorID = await authService.currentSession()?.user.id ?? "system"
        do {
            let page = try await api.fetchDeltaWorkOrders(since: lastSyncCursor, accessToken: token)
            if !page.items.isEmpty {
                try await persistence.performBackgroundTask { ctx in
                    for remote in page.items {
                        let req = CDWorkOrder.fetchRequest()
                        req.predicate = NSPredicate(format: "id == %@", remote.id)
                        req.fetchLimit = 1
                        if let existing = try ctx.fetch(req).first {
                            let resolved = ConflictResolver.resolve(
                                local: existing.toDomain(),
                                remote: remote,
                                actorID: actorID
                            )
                            existing.apply(resolved.mergedWorkOrder)
                            for audit in resolved.auditEvents {
                                let evt = CDTimelineEvent(context: ctx)
                                evt.apply(audit)
                            }
                        } else {
                            let cd = CDWorkOrder(context: ctx)
                            cd.apply(remote)
                        }
                    }
                }
            }
            if let next = page.nextCursor {
                lastSyncCursor = next
            }
        } catch {
            Self.logger.debug("Delta pull deferred: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func drain() async {
        guard !isDraining else { return }
        let pendingOps = (try? await fetchAllPendingOperations()) ?? []

        if simulatedOffline {
            updateStatus(.offline(pendingCount: pendingOps.count))
            return
        }

        isDraining = true
        defer { isDraining = false }

        // Phase 1: Pull before push (PRD §11)
        await pullDelta()

        guard !pendingOps.isEmpty else {
            lastSyncedAt = Date()
            updateStatus(.idle(lastSyncedAt: lastSyncedAt))
            return
        }

        updateStatus(.syncing(pendingCount: pendingOps.count))

        // Group operations by entityID while preserving FIFO seq ordering per group
        var grouped: [String: [SyncOperation]] = [:]
        var groupOrder: [String] = []
        for op in pendingOps {
            if grouped[op.entityID] == nil {
                groupOrder.append(op.entityID)
            }
            grouped[op.entityID, default: []].append(op)
        }

        let token = await authService.currentSession()?.accessToken
        let actorID = await authService.currentSession()?.user.id ?? "system"
        var lastErrorMsg: String?

        // Process independent entity groups concurrently up to maxConcurrency = 4
        var index = 0
        while index < groupOrder.count {
            let end = min(index + maxConcurrency, groupOrder.count)
            let chunk = Array(groupOrder[index..<end])

            await withTaskGroup(of: String?.self) { group in
                for entityID in chunk {
                    let ops = grouped[entityID] ?? []
                    group.addTask { [self] in
                        await self.processEntityGroup(entityID: entityID, operations: ops, accessToken: token, actorID: actorID)
                    }
                }
                for await err in group {
                    if let err {
                        lastErrorMsg = err
                    }
                }
            }
            index = end
        }

        // Phase 3: Reconcile server derivations after push
        await pullDelta()

        let remaining = (try? await pendingOperationCount()) ?? 0
        if remaining == 0 {
            lastSyncedAt = Date()
            updateStatus(.idle(lastSyncedAt: lastSyncedAt))
        } else if let lastErrorMsg {
            updateStatus(.failed(message: lastErrorMsg, pendingCount: remaining))
        } else {
            updateStatus(.offline(pendingCount: remaining))
        }
    }

    private func processEntityGroup(
        entityID: String,
        operations: [SyncOperation],
        accessToken: String?,
        actorID: String
    ) async -> String? {
        guard !operations.isEmpty else { return nil }

        // Separate attachment uploads from transactional event/state batches
        let attachmentOps = operations.filter { $0.kind == .uploadAttachment || $0.kind == .uploadSignature }
        let batchOps = operations.filter { $0.kind != .uploadAttachment && $0.kind != .uploadSignature }

        for attOp in attachmentOps {
            do {
                let response = try await api.uploadAttachment(
                    workOrderID: entityID,
                    attachmentID: attOp.id,
                    payloadJSON: attOp.payload,
                    accessToken: accessToken
                )
                try await markAttachmentUploaded(operation: attOp, remoteURL: response.remoteURL)
            } catch let apiError as APIError {
                try? await recordFailure(for: [attOp], error: apiError.localizedDescription)
                return apiError.localizedDescription
            } catch {
                try? await recordFailure(for: [attOp], error: error.localizedDescription)
                return error.localizedDescription
            }
        }

        guard !batchOps.isEmpty else { return nil }

        do {
            _ = try await api.pushEventBatch(workOrderID: entityID, operations: batchOps, accessToken: accessToken)
            try await completeBatch(entityID: entityID, operations: batchOps, actorID: actorID)
            return nil
        } catch let apiError as APIError {
            if case .conflict(let detail) = apiError {
                // Roadmap Phase 2 & Architecture §1.11: append batchRejected timeline event & re-queue singly
                try? await handleBatchConflict(entityID: entityID, operations: batchOps, actorID: actorID, detail: detail)
                return apiError.localizedDescription
            }
            try? await recordFailure(for: batchOps, error: apiError.localizedDescription)
            return apiError.localizedDescription
        } catch {
            try? await recordFailure(for: batchOps, error: error.localizedDescription)
            return error.localizedDescription
        }
    }

    private func completeBatch(entityID: String, operations: [SyncOperation], actorID: String) async throws {
        let opIDs = Set(operations.map(\.id))
        let now = Date()
        try await persistence.performBackgroundTask { ctx in
            // Delete drained outbox operations
            let req = CDSyncOperation.fetchRequest()
            req.predicate = NSPredicate(format: "id IN %@", opIDs)
            for managed in try ctx.fetch(req) {
                ctx.delete(managed)
            }

            // Clear localDirty on work order if synced
            let woReq = CDWorkOrder.fetchRequest()
            woReq.predicate = NSPredicate(format: "id == %@", entityID)
            woReq.fetchLimit = 1
            if let wo = try ctx.fetch(woReq).first {
                wo.localDirty = false
                wo.serverUpdatedAt = now
                wo.version += 1
            }

            // Append synced timeline confirmation event
            let evt = CDTimelineEvent(context: ctx)
            evt.apply(TimelineEvent(
                id: ULIDGenerator.generate(date: now),
                workOrderID: entityID,
                type: .note,
                actorID: actorID,
                at: now,
                serverReceivedAt: now,
                payloadJSON: "{\"action\":\"sync_batch_committed\",\"count\":\(operations.count)}"
            ))
        }
    }

    private func markAttachmentUploaded(operation: SyncOperation, remoteURL: String) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDSyncOperation.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", operation.id)
            for managed in try ctx.fetch(req) {
                ctx.delete(managed)
            }
            if let data = operation.payload.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let attID = json["attachmentID"] as? String {
                let attReq = CDAttachment.fetchRequest()
                attReq.predicate = NSPredicate(format: "id == %@", attID)
                attReq.fetchLimit = 1
                if let att = try ctx.fetch(attReq).first {
                    att.remoteURL = remoteURL
                }
            }
        }
    }

    private func handleBatchConflict(entityID: String, operations: [SyncOperation], actorID: String, detail: String) async throws {
        let now = Date()
        let opIDs = Set(operations.map(\.id))
        try await persistence.performBackgroundTask { ctx in
            let evt = CDTimelineEvent(context: ctx)
            evt.apply(TimelineEvent(
                id: ULIDGenerator.generate(date: now),
                workOrderID: entityID,
                type: .batchRejected,
                actorID: actorID,
                at: now,
                payloadJSON: "{\"reason\":\"batch_rejected_409\",\"count\":\(operations.count)}"
            ))

            // Re-queue singly with incremented attempt & updated seq
            let req = CDSyncOperation.fetchRequest()
            req.predicate = NSPredicate(format: "id IN %@", opIDs)
            let existing = try ctx.fetch(req)
            for (idx, managed) in existing.enumerated() {
                managed.attempts += 1
                managed.lastError = detail
                managed.seq = Int64(now.timeIntervalSince1970 * 1000) + Int64(idx)
            }
        }
    }

    private func recordFailure(for operations: [SyncOperation], error: String) async throws {
        let opIDs = Set(operations.map(\.id))
        try await persistence.performBackgroundTask { ctx in
            let req = CDSyncOperation.fetchRequest()
            req.predicate = NSPredicate(format: "id IN %@", opIDs)
            for managed in try ctx.fetch(req) {
                managed.attempts += 1
                managed.lastError = error
            }
        }
    }

    private func fetchAllPendingOperations() async throws -> [SyncOperation] {
        let ctx = persistence.newBackgroundContext()
        return try await ctx.perform {
            let req = CDSyncOperation.fetchRequest()
            req.sortDescriptors = [
                NSSortDescriptor(key: "seq", ascending: true),
                NSSortDescriptor(key: "createdAt", ascending: true)
            ]
            return try ctx.fetch(req).map { $0.toDomain() }
        }
    }

    private func pendingOperationCount() async throws -> Int {
        let ctx = persistence.newBackgroundContext()
        return try await ctx.perform {
            try ctx.count(for: CDSyncOperation.fetchRequest())
        }
    }

    private func updateStatus(_ newStatus: SyncStatusState) {
        status = newStatus
        for continuation in continuations.values {
            continuation.yield(newStatus)
        }
    }
}
