@preconcurrency import CoreData
import Foundation

/// Core Data–backed WorkOrder repository using `viewContext` for single reads
/// and `newBackgroundContext()` for writes & batch mutations (Roadmap Phase 1).
public final class CoreDataWorkOrderRepository: WorkOrderRepositoryProtocol, @unchecked Sendable {
    private let persistence: PersistenceController

    public init(persistence: PersistenceController) {
        self.persistence = persistence
    }

    public func fetchToday(since cursor: String?, state: WorkOrderState?, assignedTo: String?) async throws -> [WorkOrder] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDWorkOrder.fetchRequest()
            var predicates: [NSPredicate] = [NSPredicate(format: "deletedAt == nil")]
            if let state {
                predicates.append(NSPredicate(format: "stateRaw == %@", state.rawValue))
            }
            if let assignedTo {
                predicates.append(NSPredicate(format: "assignedTo == %@", assignedTo))
            }
            req.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
            req.sortDescriptors = [NSSortDescriptor(key: "scheduledFor", ascending: true)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func fetchAll(state: WorkOrderState?, siteID: String?, assignedTo: String?) async throws -> [WorkOrder] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDWorkOrder.fetchRequest()
            var predicates: [NSPredicate] = [NSPredicate(format: "deletedAt == nil")]
            if let state { predicates.append(NSPredicate(format: "stateRaw == %@", state.rawValue)) }
            if let siteID { predicates.append(NSPredicate(format: "siteID == %@", siteID)) }
            if let assignedTo { predicates.append(NSPredicate(format: "assignedTo == %@", assignedTo)) }
            req.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
            req.sortDescriptors = [NSSortDescriptor(key: "updatedAt", ascending: false)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func fetchByID(_ id: String) async throws -> WorkOrder? {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDWorkOrder.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@ AND deletedAt == nil", id)
            req.fetchLimit = 1
            return try context.fetch(req).first?.toDomain()
        }
    }

    public func create(_ model: WorkOrder) async throws {
        try await persistence.performBackgroundTask { ctx in
            let cd = CDWorkOrder(context: ctx)
            cd.apply(model)
        }
    }

    public func update(_ model: WorkOrder) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDWorkOrder.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", model.id)
            req.fetchLimit = 1
            let cd = try ctx.fetch(req).first ?? CDWorkOrder(context: ctx)
            cd.apply(model)
        }
    }

    public func delete(id: String) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDWorkOrder.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", id)
            req.fetchLimit = 1
            if let cd = try ctx.fetch(req).first {
                cd.deletedAt = Date()
                cd.localDirty = true
            }
        }
    }

    // MARK: - Sites, Assets, Users

    public func fetchSites() async throws -> [Site] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDSite.fetchRequest()
            req.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func fetchSite(id: String) async throws -> Site? {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDSite.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", id)
            req.fetchLimit = 1
            return try context.fetch(req).first?.toDomain()
        }
    }

    public func saveSite(_ site: Site) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDSite.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", site.id)
            req.fetchLimit = 1
            let cd = try ctx.fetch(req).first ?? CDSite(context: ctx)
            cd.apply(site)
        }
    }

    public func fetchAssets(siteID: String?) async throws -> [Asset] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDAsset.fetchRequest()
            if let siteID {
                req.predicate = NSPredicate(format: "siteID == %@", siteID)
            }
            req.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func saveAsset(_ asset: Asset) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDAsset.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", asset.id)
            req.fetchLimit = 1
            let cd = try ctx.fetch(req).first ?? CDAsset(context: ctx)
            cd.apply(asset)
        }
    }

    public func fetchUsers() async throws -> [User] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDUser.fetchRequest()
            req.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func saveUser(_ user: User) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDUser.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", user.id)
            req.fetchLimit = 1
            let cd = try ctx.fetch(req).first ?? CDUser(context: ctx)
            cd.apply(user)
        }
    }

    // MARK: - Timeline, Attachments, Responses, Labor, Parts, Approvals

    public func fetchTimeline(workOrderID: String) async throws -> [TimelineEvent] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDTimelineEvent.fetchRequest()
            req.predicate = NSPredicate(format: "workOrderID == %@", workOrderID)
            req.sortDescriptors = [NSSortDescriptor(key: "at", ascending: false)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func appendTimelineEvent(_ event: TimelineEvent, enqueueOutbox: Bool) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDTimelineEvent.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", event.id)
            req.fetchLimit = 1
            if try ctx.fetch(req).isEmpty {
                let cd = CDTimelineEvent(context: ctx)
                cd.apply(event)
            }
            if enqueueOutbox {
                let op = SyncOperation(
                    id: ULIDGenerator.generate(date: event.at),
                    seq: Int64(event.at.timeIntervalSince1970 * 1000),
                    kind: .upsertEvent,
                    entityID: event.workOrderID,
                    payload: event.payloadJSON,
                    createdAt: event.at
                )
                try ctx.enqueueSyncOperation(op)
            }
        }
    }

    public func fetchAttachments(workOrderID: String) async throws -> [Attachment] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDAttachment.fetchRequest()
            req.predicate = NSPredicate(format: "workOrderID == %@ AND deletedAt == nil", workOrderID)
            req.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func saveAttachment(_ attachment: Attachment, enqueueOutbox: Bool) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDAttachment.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", attachment.id)
            req.fetchLimit = 1
            let cd = try ctx.fetch(req).first ?? CDAttachment(context: ctx)
            cd.apply(attachment)

            if enqueueOutbox {
                let kind: SyncOperationKind = (attachment.kind == .signature) ? .uploadSignature : .uploadAttachment
                let payload = "{\"attachmentID\":\"\(attachment.id)\",\"kind\":\"\(attachment.kind.rawValue)\",\"bytes\":\(attachment.bytes)}"
                let op = SyncOperation(
                    id: ULIDGenerator.generate(date: attachment.createdAt),
                    seq: Int64(attachment.createdAt.timeIntervalSince1970 * 1000),
                    kind: kind,
                    entityID: attachment.workOrderID,
                    payload: payload,
                    createdAt: attachment.createdAt
                )
                try ctx.enqueueSyncOperation(op)
            }
        }
    }

    public func softDeleteAttachment(id: String, actorID: String) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDAttachment.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", id)
            req.fetchLimit = 1
            if let cd = try ctx.fetch(req).first {
                let now = Date()
                cd.deletedAt = now
                let woID = cd.workOrderID
                let op = SyncOperation(
                    id: ULIDGenerator.generate(date: now),
                    seq: Int64(now.timeIntervalSince1970 * 1000),
                    kind: .upsertEvent,
                    entityID: woID,
                    payload: "{\"action\":\"delete_attachment\",\"attachmentID\":\"\(id)\",\"actor\":\"\(actorID)\"}",
                    createdAt: now
                )
                try ctx.enqueueSyncOperation(op)
            }
        }
    }

    public func fetchResponses(workOrderID: String) async throws -> [InspectionResponse] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDInspectionResponse.fetchRequest()
            req.predicate = NSPredicate(format: "workOrderID == %@", workOrderID)
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func saveResponses(_ responses: [InspectionResponse], workOrderID: String, actorID: String) async throws {
        try await persistence.performBackgroundTask { ctx in
            for resp in responses {
                let req = CDInspectionResponse.fetchRequest()
                req.predicate = NSPredicate(format: "id == %@", resp.id)
                req.fetchLimit = 1
                let cd = try ctx.fetch(req).first ?? CDInspectionResponse(context: ctx)
                cd.apply(resp)
            }
            let now = Date()
            let op = SyncOperation(
                id: ULIDGenerator.generate(date: now),
                seq: Int64(now.timeIntervalSince1970 * 1000),
                kind: .upsertEvent,
                entityID: workOrderID,
                payload: "{\"action\":\"inspection_responses\",\"count\":\(responses.count),\"actor\":\"\(actorID)\"}",
                createdAt: now
            )
            try ctx.enqueueSyncOperation(op)
        }
    }

    public func fetchLaborEntries(workOrderID: String) async throws -> [LaborEntry] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDLaborEntry.fetchRequest()
            req.predicate = NSPredicate(format: "workOrderID == %@", workOrderID)
            req.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: false)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func saveLaborEntry(_ entry: LaborEntry, actorID: String) async throws {
        try await persistence.performBackgroundTask { ctx in
            let cd = CDLaborEntry(context: ctx)
            cd.apply(entry)
            let now = Date()
            let evt = CDTimelineEvent(context: ctx)
            evt.apply(TimelineEvent(
                id: ULIDGenerator.generate(date: now),
                workOrderID: entry.workOrderID,
                type: .labor,
                actorID: actorID,
                at: now,
                payloadJSON: "{\"minutes\":\(entry.minutes),\"cost\":\(entry.totalCost)}"
            ))
            let op = SyncOperation(
                id: ULIDGenerator.generate(date: now),
                seq: Int64(now.timeIntervalSince1970 * 1000),
                kind: .labor,
                entityID: entry.workOrderID,
                payload: "{\"laborID\":\"\(entry.id)\",\"minutes\":\(entry.minutes)}",
                createdAt: now
            )
            try ctx.enqueueSyncOperation(op)
        }
    }

    public func fetchPartEntries(workOrderID: String) async throws -> [PartEntry] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDPartEntry.fetchRequest()
            req.predicate = NSPredicate(format: "workOrderID == %@", workOrderID)
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func savePartEntry(_ entry: PartEntry, actorID: String) async throws {
        try await persistence.performBackgroundTask { ctx in
            let cd = CDPartEntry(context: ctx)
            cd.apply(entry)
            let now = Date()
            let evt = CDTimelineEvent(context: ctx)
            evt.apply(TimelineEvent(
                id: ULIDGenerator.generate(date: now),
                workOrderID: entry.workOrderID,
                type: .parts,
                actorID: actorID,
                at: now,
                payloadJSON: "{\"sku\":\"\(entry.sku)\",\"qty\":\(entry.quantity)}"
            ))
            let op = SyncOperation(
                id: ULIDGenerator.generate(date: now),
                seq: Int64(now.timeIntervalSince1970 * 1000),
                kind: .parts,
                entityID: entry.workOrderID,
                payload: "{\"partID\":\"\(entry.id)\",\"sku\":\"\(entry.sku)\",\"qty\":\(entry.quantity)}",
                createdAt: now
            )
            try ctx.enqueueSyncOperation(op)
        }
    }

    public func fetchApprovals(workOrderID: String) async throws -> [Approval] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDApproval.fetchRequest()
            req.predicate = NSPredicate(format: "workOrderID == %@", workOrderID)
            req.sortDescriptors = [NSSortDescriptor(key: "at", ascending: false)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func saveApproval(_ approval: Approval) async throws {
        try await persistence.performBackgroundTask { ctx in
            let cd = CDApproval(context: ctx)
            cd.apply(approval)
        }
    }

    // MARK: - Outbox & Global Search

    public func fetchPendingOutboxOperations() async throws -> [SyncOperation] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDSyncOperation.fetchRequest()
            req.sortDescriptors = [
                NSSortDescriptor(key: "seq", ascending: true),
                NSSortDescriptor(key: "createdAt", ascending: true)
            ]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func enqueueSyncOperation(_ op: SyncOperation) async throws {
        try await persistence.performBackgroundTask { ctx in
            try ctx.enqueueSyncOperation(op)
        }
    }

    public func search(query: String) async throws -> (workOrders: [WorkOrder], sites: [Site], assets: [Asset]) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return ([], [], []) }
        let context = persistence.viewContext
        return try await context.perform {
            let woReq = CDWorkOrder.fetchRequest()
            woReq.predicate = NSPredicate(format: "deletedAt == nil AND (title CONTAINS[cd] %@ OR number CONTAINS[cd] %@ OR descText CONTAINS[cd] %@)", q, q, q)
            let wos = try context.fetch(woReq).map { $0.toDomain() }

            let siteReq = CDSite.fetchRequest()
            siteReq.predicate = NSPredicate(format: "name CONTAINS[cd] %@ OR address CONTAINS[cd] %@", q, q)
            let sites = try context.fetch(siteReq).map { $0.toDomain() }

            let assetReq = CDAsset.fetchRequest()
            assetReq.predicate = NSPredicate(format: "name CONTAINS[cd] %@ OR serial CONTAINS[cd] %@ OR qrCode CONTAINS[cd] %@", q, q, q)
            let assets = try context.fetch(assetReq).map { $0.toDomain() }

            return (wos, sites, assets)
        }
    }
}
