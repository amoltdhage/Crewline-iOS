@preconcurrency import CoreData
import Foundation

@objc(CDUser)
public final class CDUser: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var name: String
    @NSManaged public var email: String
    @NSManaged public var roleRaw: String
    @NSManaged public var avatarURL: String?
    @NSManaged public var active: Bool

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDUser> {
        NSFetchRequest<CDUser>(entityName: "CDUser")
    }

    public func toDomain() -> User {
        User(
            id: id,
            name: name,
            email: email,
            role: UserRole(rawValue: roleRaw) ?? .technician,
            avatarURL: avatarURL,
            active: active
        )
    }

    public func apply(_ domain: User) {
        id = domain.id
        name = domain.name
        email = domain.email
        roleRaw = domain.role.rawValue
        avatarURL = domain.avatarURL
        active = domain.active
    }
}

@objc(CDSite)
public final class CDSite: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var name: String
    @NSManaged public var address: String
    @NSManaged public var latitude: NSNumber?
    @NSManaged public var longitude: NSNumber?
    @NSManaged public var contactName: String
    @NSManaged public var contactPhone: String

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDSite> {
        NSFetchRequest<CDSite>(entityName: "CDSite")
    }

    public func toDomain() -> Site {
        let geo: GeoCoordinate? = if let lat = latitude?.doubleValue, let lon = longitude?.doubleValue {
            GeoCoordinate(latitude: lat, longitude: lon)
        } else {
            nil
        }
        return Site(id: id, name: name, address: address, geo: geo, contactName: contactName, contactPhone: contactPhone)
    }

    public func apply(_ domain: Site) {
        id = domain.id
        name = domain.name
        address = domain.address
        latitude = domain.geo.map { NSNumber(value: $0.latitude) }
        longitude = domain.geo.map { NSNumber(value: $0.longitude) }
        contactName = domain.contactName
        contactPhone = domain.contactPhone
    }
}

@objc(CDAsset)
public final class CDAsset: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var siteID: String
    @NSManaged public var name: String
    @NSManaged public var category: String
    @NSManaged public var serial: String
    @NSManaged public var qrCode: String
    @NSManaged public var lastServiceAt: Date?

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDAsset> {
        NSFetchRequest<CDAsset>(entityName: "CDAsset")
    }

    public func toDomain() -> Asset {
        Asset(id: id, siteID: siteID, name: name, category: category, serial: serial, qrCode: qrCode, lastServiceAt: lastServiceAt)
    }

    public func apply(_ domain: Asset) {
        id = domain.id
        siteID = domain.siteID
        name = domain.name
        category = domain.category
        serial = domain.serial
        qrCode = domain.qrCode
        lastServiceAt = domain.lastServiceAt
    }
}

@objc(CDWorkOrder)
public final class CDWorkOrder: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var number: String
    @NSManaged public var title: String
    @NSManaged public var descText: String
    @NSManaged public var priorityRaw: String
    @NSManaged public var stateRaw: String
    @NSManaged public var siteID: String
    @NSManaged public var assetID: String?
    @NSManaged public var assignedTo: String?
    @NSManaged public var scheduledFor: Date
    @NSManaged public var dueAt: Date
    @NSManaged public var templateVersionID: String?
    @NSManaged public var blockerReason: String?
    @NSManaged public var rejectionNote: String?
    @NSManaged public var createdAt: Date
    @NSManaged public var updatedAt: Date
    @NSManaged public var serverUpdatedAt: Date?
    @NSManaged public var localDirty: Bool
    @NSManaged public var deletedAt: Date?
    @NSManaged public var version: Int64

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDWorkOrder> {
        NSFetchRequest<CDWorkOrder>(entityName: "CDWorkOrder")
    }

    public class func defaultValues() -> WorkOrder {
        let now = Date()
        return WorkOrder(
            id: ULIDGenerator.generate(date: now),
            number: "WO-\(Int.random(in: 1000...9999))",
            title: "New Work Order",
            description: "",
            priority: .medium,
            state: .assigned,
            siteID: "",
            scheduledFor: now,
            dueAt: now.addingTimeInterval(3600 * 4),
            createdAt: now,
            updatedAt: now
        )
    }

    public func toDomain() -> WorkOrder {
        WorkOrder(
            id: id,
            number: number,
            title: title,
            description: descText,
            priority: WorkOrderPriority(rawValue: priorityRaw) ?? .medium,
            state: WorkOrderState(rawValue: stateRaw) ?? .assigned,
            siteID: siteID,
            assetID: assetID,
            assignedTo: assignedTo,
            scheduledFor: scheduledFor,
            dueAt: dueAt,
            templateVersionID: templateVersionID,
            blockerReason: blockerReason,
            rejectionNote: rejectionNote,
            createdAt: createdAt,
            updatedAt: updatedAt,
            serverUpdatedAt: serverUpdatedAt,
            localDirty: localDirty,
            deletedAt: deletedAt,
            version: version
        )
    }

    public func apply(_ domain: WorkOrder) {
        id = domain.id
        number = domain.number
        title = domain.title
        descText = domain.description
        priorityRaw = domain.priority.rawValue
        stateRaw = domain.state.rawValue
        siteID = domain.siteID
        assetID = domain.assetID
        assignedTo = domain.assignedTo
        scheduledFor = domain.scheduledFor
        dueAt = domain.dueAt
        templateVersionID = domain.templateVersionID
        blockerReason = domain.blockerReason
        rejectionNote = domain.rejectionNote
        createdAt = domain.createdAt
        updatedAt = domain.updatedAt
        serverUpdatedAt = domain.serverUpdatedAt
        localDirty = domain.localDirty
        deletedAt = domain.deletedAt
        version = domain.version
    }
}

@objc(CDInspectionTemplate)
public final class CDInspectionTemplate: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var templateGroupID: String
    @NSManaged public var version: Int16
    @NSManaged public var name: String
    @NSManaged public var sectionsJSON: String
    @NSManaged public var createdAt: Date

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDInspectionTemplate> {
        NSFetchRequest<CDInspectionTemplate>(entityName: "CDInspectionTemplate")
    }

    public func toDomain() -> InspectionTemplate {
        let sectionsData = Data(sectionsJSON.utf8)
        let decoded = (try? JSONDecoder().decode([InspectionSection].self, from: sectionsData)) ?? []
        return InspectionTemplate(
            id: id,
            templateGroupID: templateGroupID,
            version: Int(version),
            name: name,
            sections: decoded,
            createdAt: createdAt
        )
    }

    public func apply(_ domain: InspectionTemplate) {
        id = domain.id
        templateGroupID = domain.templateGroupID
        version = Int16(domain.version)
        name = domain.name
        let encoded = (try? JSONEncoder().encode(domain.sections)) ?? Data("[]".utf8)
        sectionsJSON = String(data: encoded, encoding: .utf8) ?? "[]"
        createdAt = domain.createdAt
    }
}

@objc(CDInspectionResponse)
public final class CDInspectionResponse: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var workOrderID: String
    @NSManaged public var itemID: String
    @NSManaged public var value: String
    @NSManaged public var answeredAt: Date
    @NSManaged public var answeredBy: String

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDInspectionResponse> {
        NSFetchRequest<CDInspectionResponse>(entityName: "CDInspectionResponse")
    }

    public func toDomain() -> InspectionResponse {
        InspectionResponse(workOrderID: workOrderID, itemID: itemID, value: value, answeredAt: answeredAt, answeredBy: answeredBy)
    }

    public func apply(_ domain: InspectionResponse) {
        id = domain.id
        workOrderID = domain.workOrderID
        itemID = domain.itemID
        value = domain.value
        answeredAt = domain.answeredAt
        answeredBy = domain.answeredBy
    }
}

@objc(CDTimelineEvent)
public final class CDTimelineEvent: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var workOrderID: String
    @NSManaged public var typeRaw: String
    @NSManaged public var actorID: String
    @NSManaged public var at: Date
    @NSManaged public var serverReceivedAt: Date?
    @NSManaged public var latitude: NSNumber?
    @NSManaged public var longitude: NSNumber?
    @NSManaged public var payloadJSON: String

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDTimelineEvent> {
        NSFetchRequest<CDTimelineEvent>(entityName: "CDTimelineEvent")
    }

    public func toDomain() -> TimelineEvent {
        let geo: GeoCoordinate? = if let lat = latitude?.doubleValue, let lon = longitude?.doubleValue {
            GeoCoordinate(latitude: lat, longitude: lon)
        } else {
            nil
        }
        return TimelineEvent(
            id: id,
            workOrderID: workOrderID,
            type: TimelineEventType(rawValue: typeRaw) ?? .note,
            actorID: actorID,
            at: at,
            serverReceivedAt: serverReceivedAt,
            geo: geo,
            payloadJSON: payloadJSON
        )
    }

    public func apply(_ domain: TimelineEvent) {
        id = domain.id
        workOrderID = domain.workOrderID
        typeRaw = domain.type.rawValue
        actorID = domain.actorID
        at = domain.at
        serverReceivedAt = domain.serverReceivedAt
        latitude = domain.geo.map { NSNumber(value: $0.latitude) }
        longitude = domain.geo.map { NSNumber(value: $0.longitude) }
        payloadJSON = domain.payloadJSON
    }
}

@objc(CDAttachment)
public final class CDAttachment: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var workOrderID: String
    @NSManaged public var kindRaw: String
    @NSManaged public var localURL: String
    @NSManaged public var remoteURL: String?
    @NSManaged public var thumbURL: String?
    @NSManaged public var annotatedOverlayJSON: String?
    @NSManaged public var signerName: String?
    @NSManaged public var signerRole: String?
    @NSManaged public var width: Int32
    @NSManaged public var height: Int32
    @NSManaged public var bytes: Int32
    @NSManaged public var createdAt: Date
    @NSManaged public var deletedAt: Date?

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDAttachment> {
        NSFetchRequest<CDAttachment>(entityName: "CDAttachment")
    }

    public func toDomain() -> Attachment {
        Attachment(
            id: id,
            workOrderID: workOrderID,
            kind: AttachmentKind(rawValue: kindRaw) ?? .photo,
            localURL: localURL,
            remoteURL: remoteURL,
            thumbURL: thumbURL,
            annotatedOverlayJSON: annotatedOverlayJSON,
            signerName: signerName,
            signerRole: signerRole,
            width: Int(width),
            height: Int(height),
            bytes: Int(bytes),
            createdAt: createdAt,
            deletedAt: deletedAt
        )
    }

    public func apply(_ domain: Attachment) {
        id = domain.id
        workOrderID = domain.workOrderID
        kindRaw = domain.kind.rawValue
        localURL = domain.localURL
        remoteURL = domain.remoteURL
        thumbURL = domain.thumbURL
        annotatedOverlayJSON = domain.annotatedOverlayJSON
        signerName = domain.signerName
        signerRole = domain.signerRole
        width = Int32(domain.width)
        height = Int32(domain.height)
        bytes = Int32(domain.bytes)
        createdAt = domain.createdAt
        deletedAt = domain.deletedAt
    }
}

@objc(CDLaborEntry)
public final class CDLaborEntry: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var workOrderID: String
    @NSManaged public var startedAt: Date
    @NSManaged public var endedAt: Date?
    @NSManaged public var minutes: Int32
    @NSManaged public var hourlyRate: Double
    @NSManaged public var note: String

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDLaborEntry> {
        NSFetchRequest<CDLaborEntry>(entityName: "CDLaborEntry")
    }

    public func toDomain() -> LaborEntry {
        LaborEntry(id: id, workOrderID: workOrderID, startedAt: startedAt, endedAt: endedAt, minutes: Int(minutes), hourlyRate: hourlyRate, note: note)
    }

    public func apply(_ domain: LaborEntry) {
        id = domain.id
        workOrderID = domain.workOrderID
        startedAt = domain.startedAt
        endedAt = domain.endedAt
        minutes = Int32(domain.minutes)
        hourlyRate = domain.hourlyRate
        note = domain.note
    }
}

@objc(CDPartEntry)
public final class CDPartEntry: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var workOrderID: String
    @NSManaged public var catalogItemID: String
    @NSManaged public var itemName: String
    @NSManaged public var sku: String
    @NSManaged public var quantity: Double
    @NSManaged public var unitCost: Double

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDPartEntry> {
        NSFetchRequest<CDPartEntry>(entityName: "CDPartEntry")
    }

    public func toDomain() -> PartEntry {
        PartEntry(id: id, workOrderID: workOrderID, catalogItemID: catalogItemID, itemName: itemName, sku: sku, quantity: quantity, unitCost: unitCost)
    }

    public func apply(_ domain: PartEntry) {
        id = domain.id
        workOrderID = domain.workOrderID
        catalogItemID = domain.catalogItemID
        itemName = domain.itemName
        sku = domain.sku
        quantity = domain.quantity
        unitCost = domain.unitCost
    }
}

@objc(CDCatalogItem)
public final class CDCatalogItem: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var sku: String
    @NSManaged public var name: String
    @NSManaged public var unit: String
    @NSManaged public var unitCost: Double

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDCatalogItem> {
        NSFetchRequest<CDCatalogItem>(entityName: "CDCatalogItem")
    }

    public func toDomain() -> CatalogItem {
        CatalogItem(id: id, sku: sku, name: name, unit: unit, unitCost: unitCost)
    }

    public func apply(_ domain: CatalogItem) {
        id = domain.id
        sku = domain.sku
        name = domain.name
        unit = domain.unit
        unitCost = domain.unitCost
    }
}

@objc(CDApproval)
public final class CDApproval: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var workOrderID: String
    @NSManaged public var approverID: String
    @NSManaged public var decisionRaw: String
    @NSManaged public var note: String?
    @NSManaged public var at: Date

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDApproval> {
        NSFetchRequest<CDApproval>(entityName: "CDApproval")
    }

    public func toDomain() -> Approval {
        Approval(
            id: id,
            workOrderID: workOrderID,
            approverID: approverID,
            decision: ApprovalDecision(rawValue: decisionRaw) ?? .approved,
            note: note,
            at: at
        )
    }

    public func apply(_ domain: Approval) {
        id = domain.id
        workOrderID = domain.workOrderID
        approverID = domain.approverID
        decisionRaw = domain.decision.rawValue
        note = domain.note
        at = domain.at
    }
}

@objc(CDSyncOperation)
public final class CDSyncOperation: NSManagedObject {
    @NSManaged public var id: String
    @NSManaged public var seq: Int64
    @NSManaged public var kindRaw: String
    @NSManaged public var entityID: String
    @NSManaged public var payload: String
    @NSManaged public var attempts: Int16
    @NSManaged public var lastError: String?
    @NSManaged public var createdAt: Date

    @nonobjc public class func fetchRequest() -> NSFetchRequest<CDSyncOperation> {
        NSFetchRequest<CDSyncOperation>(entityName: "CDSyncOperation")
    }

    public convenience init(context: NSManagedObjectContext, kind: SyncOperationKind, entityID: String, payload: String) {
        self.init(context: context)
        let now = Date()
        self.id = ULIDGenerator.generate(date: now)
        self.seq = Int64(now.timeIntervalSince1970 * 1000)
        self.kindRaw = kind.rawValue
        self.entityID = entityID
        self.payload = payload
        self.attempts = 0
        self.lastError = nil
        self.createdAt = now
    }

    public func toDomain() -> SyncOperation {
        SyncOperation(
            id: id,
            seq: seq,
            kind: SyncOperationKind(rawValue: kindRaw) ?? .upsertEvent,
            entityID: entityID,
            payload: payload,
            attempts: Int(attempts),
            lastError: lastError,
            createdAt: createdAt
        )
    }

    public func apply(_ domain: SyncOperation) {
        id = domain.id
        seq = domain.seq
        kindRaw = domain.kind.rawValue
        entityID = domain.entityID
        payload = domain.payload
        attempts = Int16(domain.attempts)
        lastError = domain.lastError
        createdAt = domain.createdAt
    }
}
