@preconcurrency import CoreData
import Foundation
import OSLog

public extension Notification.Name {
    static let syncEngineShouldDrain = Notification.Name("syncEngineShouldDrain")
}

/// Core Data persistence stack using a single `NSPersistentContainer` backed by `crewline.sqlite`
/// with lightweight forward-compatible migrations and parent/child background contexts (Architecture §1.3).
public final class PersistenceController: @unchecked Sendable {
    public static let shared = PersistenceController()

    private static let logger = Logger(subsystem: "io.crewline.app", category: "Persistence")

    public let container: NSPersistentContainer
    public var viewContext: NSManagedObjectContext { container.viewContext }

    public init(inMemory: Bool = false) {
        let model = Self.buildManagedObjectModel()
        let persistentContainer = NSPersistentContainer(name: "Crewline", managedObjectModel: model)

        let description = NSPersistentStoreDescription()
        if inMemory {
            description.type = NSInMemoryStoreType
            description.url = URL(fileURLWithPath: "/dev/null")
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let storeDir = appSupport.appendingPathComponent("Crewline", isDirectory: true)
            try? FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)
            description.type = NSSQLiteStoreType
            description.url = storeDir.appendingPathComponent("crewline.sqlite")
        }
        // Lightweight migration forward-compatibility (PRD §13 & Roadmap Phase 1)
        description.setOption(true as NSNumber, forKey: NSMigratePersistentStoresAutomaticallyOption)
        description.setOption(true as NSNumber, forKey: NSInferMappingModelAutomaticallyOption)
        persistentContainer.persistentStoreDescriptions = [description]

        var loadError: Error?
        persistentContainer.loadPersistentStores { _, error in
            if let error {
                loadError = error
                Self.logger.error("Failed to load Core Data store: \(error.localizedDescription, privacy: .public)")
            }
        }
        if let loadError {
            Self.logger.fault("Persistent store initialization error: \(loadError.localizedDescription, privacy: .public)")
        }

        persistentContainer.viewContext.automaticallyMergesChangesFromParent = true
        persistentContainer.viewContext.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
        persistentContainer.viewContext.name = "Crewline.viewContext"

        self.container = persistentContainer
    }

    public func newBackgroundContext() -> NSManagedObjectContext {
        let ctx = container.newBackgroundContext()
        ctx.automaticallyMergesChangesFromParent = true
        ctx.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
        ctx.name = "Crewline.backgroundContext"
        return ctx
    }

    public func save(context: NSManagedObjectContext? = nil) throws {
        let target = context ?? viewContext
        guard target.hasChanges else { return }
        do {
            try target.save()
        } catch {
            Self.logger.error("Core Data save failed: \(error.localizedDescription, privacy: .public)")
            throw DomainError.persistenceFailure(error.localizedDescription)
        }
    }

    public func performBackgroundTask<T: Sendable>(_ work: @Sendable @escaping (NSManagedObjectContext) throws -> T) async throws -> T {
        let context = newBackgroundContext()
        return try await context.perform {
            let result = try work(context)
            if context.hasChanges {
                try context.save()
            }
            return result
        }
    }

    // MARK: - Programmatic NSManagedObjectModel

    private static func buildManagedObjectModel() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        func attr(_ name: String, _ type: NSAttributeType, optional: Bool = false, defaultValue: Any? = nil) -> NSAttributeDescription {
            let a = NSAttributeDescription()
            a.name = name
            a.attributeType = type
            a.isOptional = optional
            a.defaultValue = defaultValue
            return a
        }

        // 1. CDUser
        let userEntity = NSEntityDescription()
        userEntity.name = "CDUser"
        userEntity.managedObjectClassName = NSStringFromClass(CDUser.self)
        userEntity.properties = [
            attr("id", .stringAttributeType),
            attr("name", .stringAttributeType),
            attr("email", .stringAttributeType),
            attr("roleRaw", .stringAttributeType),
            attr("avatarURL", .stringAttributeType, optional: true),
            attr("active", .booleanAttributeType, defaultValue: true)
        ]

        // 2. CDSite
        let siteEntity = NSEntityDescription()
        siteEntity.name = "CDSite"
        siteEntity.managedObjectClassName = NSStringFromClass(CDSite.self)
        siteEntity.properties = [
            attr("id", .stringAttributeType),
            attr("name", .stringAttributeType),
            attr("address", .stringAttributeType),
            attr("latitude", .doubleAttributeType, optional: true),
            attr("longitude", .doubleAttributeType, optional: true),
            attr("contactName", .stringAttributeType),
            attr("contactPhone", .stringAttributeType)
        ]

        // 3. CDAsset
        let assetEntity = NSEntityDescription()
        assetEntity.name = "CDAsset"
        assetEntity.managedObjectClassName = NSStringFromClass(CDAsset.self)
        assetEntity.properties = [
            attr("id", .stringAttributeType),
            attr("siteID", .stringAttributeType),
            attr("name", .stringAttributeType),
            attr("category", .stringAttributeType),
            attr("serial", .stringAttributeType),
            attr("qrCode", .stringAttributeType),
            attr("lastServiceAt", .dateAttributeType, optional: true)
        ]

        // 4. CDWorkOrder
        let woEntity = NSEntityDescription()
        woEntity.name = "CDWorkOrder"
        woEntity.managedObjectClassName = NSStringFromClass(CDWorkOrder.self)
        woEntity.properties = [
            attr("id", .stringAttributeType),
            attr("number", .stringAttributeType),
            attr("title", .stringAttributeType),
            attr("descText", .stringAttributeType, defaultValue: ""),
            attr("priorityRaw", .stringAttributeType, defaultValue: "medium"),
            attr("stateRaw", .stringAttributeType, defaultValue: "assigned"),
            attr("siteID", .stringAttributeType),
            attr("assetID", .stringAttributeType, optional: true),
            attr("assignedTo", .stringAttributeType, optional: true),
            attr("scheduledFor", .dateAttributeType),
            attr("dueAt", .dateAttributeType),
            attr("templateVersionID", .stringAttributeType, optional: true),
            attr("blockerReason", .stringAttributeType, optional: true),
            attr("rejectionNote", .stringAttributeType, optional: true),
            attr("createdAt", .dateAttributeType),
            attr("updatedAt", .dateAttributeType),
            attr("serverUpdatedAt", .dateAttributeType, optional: true),
            attr("localDirty", .booleanAttributeType, defaultValue: false),
            attr("deletedAt", .dateAttributeType, optional: true),
            attr("version", .integer64AttributeType, defaultValue: Int64(1))
        ]

        // 5. CDInspectionTemplate
        let tplEntity = NSEntityDescription()
        tplEntity.name = "CDInspectionTemplate"
        tplEntity.managedObjectClassName = NSStringFromClass(CDInspectionTemplate.self)
        tplEntity.properties = [
            attr("id", .stringAttributeType),
            attr("templateGroupID", .stringAttributeType),
            attr("version", .integer16AttributeType, defaultValue: Int16(1)),
            attr("name", .stringAttributeType),
            attr("sectionsJSON", .stringAttributeType),
            attr("createdAt", .dateAttributeType)
        ]

        // 6. CDInspectionResponse
        let respEntity = NSEntityDescription()
        respEntity.name = "CDInspectionResponse"
        respEntity.managedObjectClassName = NSStringFromClass(CDInspectionResponse.self)
        respEntity.properties = [
            attr("id", .stringAttributeType),
            attr("workOrderID", .stringAttributeType),
            attr("itemID", .stringAttributeType),
            attr("value", .stringAttributeType),
            attr("answeredAt", .dateAttributeType),
            attr("answeredBy", .stringAttributeType)
        ]

        // 7. CDTimelineEvent
        let eventEntity = NSEntityDescription()
        eventEntity.name = "CDTimelineEvent"
        eventEntity.managedObjectClassName = NSStringFromClass(CDTimelineEvent.self)
        eventEntity.properties = [
            attr("id", .stringAttributeType),
            attr("workOrderID", .stringAttributeType),
            attr("typeRaw", .stringAttributeType),
            attr("actorID", .stringAttributeType),
            attr("at", .dateAttributeType),
            attr("serverReceivedAt", .dateAttributeType, optional: true),
            attr("latitude", .doubleAttributeType, optional: true),
            attr("longitude", .doubleAttributeType, optional: true),
            attr("payloadJSON", .stringAttributeType)
        ]

        // 8. CDAttachment
        let attachEntity = NSEntityDescription()
        attachEntity.name = "CDAttachment"
        attachEntity.managedObjectClassName = NSStringFromClass(CDAttachment.self)
        attachEntity.properties = [
            attr("id", .stringAttributeType),
            attr("workOrderID", .stringAttributeType),
            attr("kindRaw", .stringAttributeType),
            attr("localURL", .stringAttributeType),
            attr("remoteURL", .stringAttributeType, optional: true),
            attr("thumbURL", .stringAttributeType, optional: true),
            attr("annotatedOverlayJSON", .stringAttributeType, optional: true),
            attr("signerName", .stringAttributeType, optional: true),
            attr("signerRole", .stringAttributeType, optional: true),
            attr("width", .integer32AttributeType, defaultValue: Int32(0)),
            attr("height", .integer32AttributeType, defaultValue: Int32(0)),
            attr("bytes", .integer32AttributeType, defaultValue: Int32(0)),
            attr("createdAt", .dateAttributeType),
            attr("deletedAt", .dateAttributeType, optional: true)
        ]

        // 9. CDLaborEntry
        let laborEntity = NSEntityDescription()
        laborEntity.name = "CDLaborEntry"
        laborEntity.managedObjectClassName = NSStringFromClass(CDLaborEntry.self)
        laborEntity.properties = [
            attr("id", .stringAttributeType),
            attr("workOrderID", .stringAttributeType),
            attr("startedAt", .dateAttributeType),
            attr("endedAt", .dateAttributeType, optional: true),
            attr("minutes", .integer32AttributeType, defaultValue: Int32(0)),
            attr("hourlyRate", .doubleAttributeType, defaultValue: 95.0),
            attr("note", .stringAttributeType, defaultValue: "")
        ]

        // 10. CDPartEntry
        let partEntity = NSEntityDescription()
        partEntity.name = "CDPartEntry"
        partEntity.managedObjectClassName = NSStringFromClass(CDPartEntry.self)
        partEntity.properties = [
            attr("id", .stringAttributeType),
            attr("workOrderID", .stringAttributeType),
            attr("catalogItemID", .stringAttributeType),
            attr("itemName", .stringAttributeType),
            attr("sku", .stringAttributeType),
            attr("quantity", .doubleAttributeType, defaultValue: 1.0),
            attr("unitCost", .doubleAttributeType, defaultValue: 0.0)
        ]

        // 11. CDCatalogItem
        let catalogEntity = NSEntityDescription()
        catalogEntity.name = "CDCatalogItem"
        catalogEntity.managedObjectClassName = NSStringFromClass(CDCatalogItem.self)
        catalogEntity.properties = [
            attr("id", .stringAttributeType),
            attr("sku", .stringAttributeType),
            attr("name", .stringAttributeType),
            attr("unit", .stringAttributeType),
            attr("unitCost", .doubleAttributeType, defaultValue: 0.0)
        ]

        // 12. CDApproval
        let approvalEntity = NSEntityDescription()
        approvalEntity.name = "CDApproval"
        approvalEntity.managedObjectClassName = NSStringFromClass(CDApproval.self)
        approvalEntity.properties = [
            attr("id", .stringAttributeType),
            attr("workOrderID", .stringAttributeType),
            attr("approverID", .stringAttributeType),
            attr("decisionRaw", .stringAttributeType),
            attr("note", .stringAttributeType, optional: true),
            attr("at", .dateAttributeType)
        ]

        // 13. CDSyncOperation (Outbox)
        let syncEntity = NSEntityDescription()
        syncEntity.name = "CDSyncOperation"
        syncEntity.managedObjectClassName = NSStringFromClass(CDSyncOperation.self)
        syncEntity.properties = [
            attr("id", .stringAttributeType),
            attr("seq", .integer64AttributeType, defaultValue: Int64(0)),
            attr("kindRaw", .stringAttributeType),
            attr("entityID", .stringAttributeType),
            attr("payload", .stringAttributeType),
            attr("attempts", .integer16AttributeType, defaultValue: Int16(0)),
            attr("lastError", .stringAttributeType, optional: true),
            attr("createdAt", .dateAttributeType)
        ]

        model.entities = [
            userEntity, siteEntity, assetEntity, woEntity, tplEntity,
            respEntity, eventEntity, attachEntity, laborEntity,
            partEntity, catalogEntity, approvalEntity, syncEntity
        ]
        return model
    }
}

public extension NSManagedObjectContext {
    /// Atomically inserts an outbox operation, saves the context, and triggers `SyncEngine.drain()` (Roadmap Phase 2).
    func enqueueSyncOperation(_ op: SyncOperation) throws {
        let managed = CDSyncOperation(context: self)
        managed.apply(op)
        if hasChanges {
            try save()
        }
        NotificationCenter.default.post(name: .syncEngineShouldDrain, object: nil)
    }
}
