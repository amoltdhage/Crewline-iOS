import Foundation

// MARK: - Users & RBAC (PRD §3 & §4)

public enum UserRole: String, Codable, CaseIterable, Sendable {
    case technician
    case dispatcher
    case manager
    case admin

    public var displayName: String {
        switch self {
        case .technician: return "Technician"
        case .dispatcher: return "Dispatcher"
        case .manager: return "Operations Manager"
        case .admin: return "Administrator"
        }
    }
}

public struct Permissions: Equatable, Sendable {
    public let canViewAllWorkOrders: Bool
    public let canExecuteOwnWorkOrders: Bool
    public let canCreateOrEditWorkOrders: Bool
    public let canAssignOrReassign: Bool
    public let canApproveWorkOrders: Bool
    public let canManageTemplatesAndAssets: Bool
    public let canManageUsers: Bool
    public let canViewTeamAnalytics: Bool

    public init(role: UserRole) {
        switch role {
        case .technician:
            canViewAllWorkOrders = false
            canExecuteOwnWorkOrders = true
            canCreateOrEditWorkOrders = false
            canAssignOrReassign = false
            canApproveWorkOrders = false
            canManageTemplatesAndAssets = false
            canManageUsers = false
            canViewTeamAnalytics = false
        case .dispatcher:
            canViewAllWorkOrders = true
            canExecuteOwnWorkOrders = false
            canCreateOrEditWorkOrders = true
            canAssignOrReassign = true
            canApproveWorkOrders = false
            canManageTemplatesAndAssets = false
            canManageUsers = false
            canViewTeamAnalytics = true
        case .manager:
            canViewAllWorkOrders = true
            canExecuteOwnWorkOrders = false
            canCreateOrEditWorkOrders = true
            canAssignOrReassign = true
            canApproveWorkOrders = true
            canManageTemplatesAndAssets = false
            canManageUsers = false
            canViewTeamAnalytics = true
        case .admin:
            canViewAllWorkOrders = true
            canExecuteOwnWorkOrders = true
            canCreateOrEditWorkOrders = true
            canAssignOrReassign = true
            canApproveWorkOrders = true
            canManageTemplatesAndAssets = true
            canManageUsers = true
            canViewTeamAnalytics = true
        }
    }
}

public struct User: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var email: String
    public var role: UserRole
    public var avatarURL: String?
    public var active: Bool

    public init(
        id: String,
        name: String,
        email: String,
        role: UserRole,
        avatarURL: String? = nil,
        active: Bool = true
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.role = role
        self.avatarURL = avatarURL
        self.active = active
    }

    public var permissions: Permissions { Permissions(role: role) }

    public var accessibilityLabel: String {
        "\(name), \(role.displayName), \(active ? "active" : "inactive")"
    }
}

// MARK: - Sites & Assets (PRD §9)

public struct GeoCoordinate: Codable, Equatable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct Site: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var address: String
    public var geo: GeoCoordinate?
    public var contactName: String
    public var contactPhone: String

    public init(
        id: String,
        name: String,
        address: String,
        geo: GeoCoordinate? = nil,
        contactName: String,
        contactPhone: String
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.geo = geo
        self.contactName = contactName
        self.contactPhone = contactPhone
    }

    public var accessibilityLabel: String {
        "\(name), \(address), contact \(contactName)"
    }
}

public struct Asset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var siteID: String
    public var name: String
    public var category: String
    public var serial: String
    public var qrCode: String
    public var lastServiceAt: Date?

    public init(
        id: String,
        siteID: String,
        name: String,
        category: String,
        serial: String,
        qrCode: String,
        lastServiceAt: Date? = nil
    ) {
        self.id = id
        self.siteID = siteID
        self.name = name
        self.category = category
        self.serial = serial
        self.qrCode = qrCode
        self.lastServiceAt = lastServiceAt
    }

    public var accessibilityLabel: String {
        "\(name), \(category), serial \(serial)"
    }
}

// MARK: - Work Orders & State Machine (PRD §5.2 & §9)

public enum WorkOrderPriority: String, Codable, CaseIterable, Comparable, Sendable {
    case low
    case medium
    case high
    case urgent

    public var sortRank: Int {
        switch self {
        case .urgent: return 0
        case .high: return 1
        case .medium: return 2
        case .low: return 3
        }
    }

    public static func < (lhs: WorkOrderPriority, rhs: WorkOrderPriority) -> Bool {
        lhs.sortRank < rhs.sortRank
    }

    public var displayName: String {
        rawValue.capitalized
    }
}

public enum WorkOrderState: String, Codable, CaseIterable, Sendable {
    case assigned
    case enRoute = "en_route"
    case onSite = "on_site"
    case inProgress = "in_progress"
    case blocked
    case complete
    case pendingApproval = "pending_approval"
    case approved
    case rejected

    public var displayName: String {
        switch self {
        case .assigned: return "Assigned"
        case .enRoute: return "En Route"
        case .onSite: return "On Site"
        case .inProgress: return "In Progress"
        case .blocked: return "Blocked"
        case .complete: return "Complete"
        case .pendingApproval: return "Pending Approval"
        case .approved: return "Approved"
        case .rejected: return "Rejected"
        }
    }

    /// Valid legal next states enforced by the WorkOrder state machine (PRD FR-2).
    public var allowedNextStates: [WorkOrderState] {
        switch self {
        case .assigned: return [.enRoute, .onSite, .blocked]
        case .enRoute: return [.onSite, .blocked]
        case .onSite: return [.inProgress, .blocked]
        case .inProgress: return [.blocked, .complete, .pendingApproval]
        case .blocked: return [.inProgress]
        case .complete: return [.pendingApproval, .approved, .inProgress]
        case .pendingApproval: return [.approved, .rejected, .inProgress]
        case .approved: return []
        case .rejected: return [.inProgress]
        }
    }

    public func canTransition(to next: WorkOrderState) -> Bool {
        allowedNextStates.contains(next)
    }

    public var isTechControlled: Bool {
        switch self {
        case .assigned, .enRoute, .onSite, .inProgress, .blocked, .complete:
            return true
        case .pendingApproval, .approved, .rejected:
            return false
        }
    }

    public var primaryActionTitle: String? {
        switch self {
        case .assigned: return "Start Travel"
        case .enRoute: return "Arrive On Site"
        case .onSite: return "Start Work"
        case .inProgress: return "Complete Job"
        case .blocked: return "Resume Work"
        case .complete: return "Submit for Approval"
        case .pendingApproval: return nil
        case .approved: return nil
        case .rejected: return "Reopen Work"
        }
    }

    public var primaryNextState: WorkOrderState? {
        switch self {
        case .assigned: return .enRoute
        case .enRoute: return .onSite
        case .onSite: return .inProgress
        case .inProgress: return .pendingApproval
        case .blocked: return .inProgress
        case .complete: return .pendingApproval
        case .pendingApproval: return nil
        case .approved: return nil
        case .rejected: return .inProgress
        }
    }
}

public enum BlockerReason: String, Codable, CaseIterable, Sendable {
    case siteAccessDenied = "Site Access Denied"
    case partsUnavailable = "Parts Unavailable"
    case safetyHazard = "Safety Hazard"
    case powerOutage = "Power / Utility Shutoff"
    case customerReschedule = "Customer Requested Reschedule"
    case other = "Other"
}

public struct WorkOrder: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var number: String
    public var title: String
    public var description: String
    public var priority: WorkOrderPriority
    public var state: WorkOrderState
    public var siteID: String
    public var assetID: String?
    public var assignedTo: String?
    public var scheduledFor: Date
    public var dueAt: Date
    public var templateVersionID: String?
    public var blockerReason: String?
    public var rejectionNote: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var serverUpdatedAt: Date?
    public var localDirty: Bool
    public var deletedAt: Date?
    public var version: Int64

    public init(
        id: String,
        number: String,
        title: String,
        description: String,
        priority: WorkOrderPriority,
        state: WorkOrderState,
        siteID: String,
        assetID: String? = nil,
        assignedTo: String? = nil,
        scheduledFor: Date,
        dueAt: Date,
        templateVersionID: String? = nil,
        blockerReason: String? = nil,
        rejectionNote: String? = nil,
        createdAt: Date,
        updatedAt: Date,
        serverUpdatedAt: Date? = nil,
        localDirty: Bool = false,
        deletedAt: Date? = nil,
        version: Int64 = 1
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.description = description
        self.priority = priority
        self.state = state
        self.siteID = siteID
        self.assetID = assetID
        self.assignedTo = assignedTo
        self.scheduledFor = scheduledFor
        self.dueAt = dueAt
        self.templateVersionID = templateVersionID
        self.blockerReason = blockerReason
        self.rejectionNote = rejectionNote
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.serverUpdatedAt = serverUpdatedAt
        self.localDirty = localDirty
        self.deletedAt = deletedAt
        self.version = version
    }

    public var isOverdue: Bool {
        dueAt < Date() && state != .approved && state != .complete && state != .pendingApproval
    }

    public var accessibilityLabel: String {
        "\(number), \(title), priority \(priority.displayName), status \(state.displayName)"
    }
}

// MARK: - Dynamic Inspection Templates & Smart Logic (PRD §9)

public enum InspectionItemType: String, Codable, CaseIterable, Sendable {
    case boolean
    case singleChoice = "single_choice"
    case multiChoice = "multi_choice"
    case numeric
    case text
    case photo
    case signature

    public var displayName: String {
        switch self {
        case .boolean: return "Yes / No"
        case .singleChoice: return "Single Choice"
        case .multiChoice: return "Multi Choice"
        case .numeric: return "Numeric Reading"
        case .text: return "Text Note"
        case .photo: return "Photo Required"
        case .signature: return "Signature"
        }
    }
}

public enum LogicOperator: String, Codable, CaseIterable, Sendable {
    case equals
    case notEquals = "not_equals"
    case gt
    case lt
    case includes

    public var displayName: String {
        switch self {
        case .equals: return "Equals"
        case .notEquals: return "Does Not Equal"
        case .gt: return "Greater Than"
        case .lt: return "Less Than"
        case .includes: return "Includes"
        }
    }
}

public enum LogicAction: String, Codable, CaseIterable, Sendable {
    case show
    case hide
    case require
}

public struct SmartLogicRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var whenItemID: String
    public var op: LogicOperator
    public var value: String
    public var thenAction: LogicAction

    public init(
        id: String = UUID().uuidString,
        whenItemID: String,
        op: LogicOperator,
        value: String,
        thenAction: LogicAction
    ) {
        self.id = id
        self.whenItemID = whenItemID
        self.op = op
        self.value = value
        self.thenAction = thenAction
    }
}

public struct InspectionItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var prompt: String
    public var type: InspectionItemType
    public var required: Bool
    public var choices: [String]
    public var min: Double?
    public var max: Double?
    public var logic: [SmartLogicRule]

    public init(
        id: String,
        prompt: String,
        type: InspectionItemType,
        required: Bool = false,
        choices: [String] = [],
        min: Double? = nil,
        max: Double? = nil,
        logic: [SmartLogicRule] = []
    ) {
        self.id = id
        self.prompt = prompt
        self.type = type
        self.required = required
        self.choices = choices
        self.min = min
        self.max = max
        self.logic = logic
    }
}

public struct InspectionSection: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var items: [InspectionItem]

    public init(id: String, title: String, items: [InspectionItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public struct InspectionTemplate: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var templateGroupID: String
    public var version: Int
    public var name: String
    public var sections: [InspectionSection]
    public var createdAt: Date

    public init(
        id: String,
        templateGroupID: String,
        version: Int,
        name: String,
        sections: [InspectionSection],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.templateGroupID = templateGroupID
        self.version = version
        self.name = name
        self.sections = sections
        self.createdAt = createdAt
    }
}

public struct InspectionResponse: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String { "\(workOrderID)_\(itemID)" }
    public let workOrderID: String
    public let itemID: String
    public var value: String
    public var answeredAt: Date
    public var answeredBy: String

    public init(
        workOrderID: String,
        itemID: String,
        value: String,
        answeredAt: Date = Date(),
        answeredBy: String
    ) {
        self.workOrderID = workOrderID
        self.itemID = itemID
        self.value = value
        self.answeredAt = answeredAt
        self.answeredBy = answeredBy
    }
}

// MARK: - Timeline, Evidence, Labor, Parts, Approvals, Sync Outbox (PRD §9)

public enum TimelineEventType: String, Codable, CaseIterable, Sendable {
    case stateChange = "state_change"
    case note
    case attachment
    case labor
    case parts
    case signature
    case conflict
    case batchRejected = "batch_rejected"
    case reassigned
}

public struct TimelineEvent: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let workOrderID: String
    public var type: TimelineEventType
    public var actorID: String
    public var at: Date
    public var serverReceivedAt: Date?
    public var geo: GeoCoordinate?
    public var payloadJSON: String

    public init(
        id: String,
        workOrderID: String,
        type: TimelineEventType,
        actorID: String,
        at: Date,
        serverReceivedAt: Date? = nil,
        geo: GeoCoordinate? = nil,
        payloadJSON: String
    ) {
        self.id = id
        self.workOrderID = workOrderID
        self.type = type
        self.actorID = actorID
        self.at = at
        self.serverReceivedAt = serverReceivedAt
        self.geo = geo
        self.payloadJSON = payloadJSON
    }
}

public enum AttachmentKind: String, Codable, Sendable {
    case photo
    case signature
}

public struct Attachment: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let workOrderID: String
    public var kind: AttachmentKind
    public var localURL: String
    public var remoteURL: String?
    public var thumbURL: String?
    public var annotatedOverlayJSON: String?
    public var signerName: String?
    public var signerRole: String?
    public var width: Int
    public var height: Int
    public var bytes: Int
    public var createdAt: Date
    public var deletedAt: Date?

    public init(
        id: String,
        workOrderID: String,
        kind: AttachmentKind,
        localURL: String,
        remoteURL: String? = nil,
        thumbURL: String? = nil,
        annotatedOverlayJSON: String? = nil,
        signerName: String? = nil,
        signerRole: String? = nil,
        width: Int,
        height: Int,
        bytes: Int,
        createdAt: Date = Date(),
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.workOrderID = workOrderID
        self.kind = kind
        self.localURL = localURL
        self.remoteURL = remoteURL
        self.thumbURL = thumbURL
        self.annotatedOverlayJSON = annotatedOverlayJSON
        self.signerName = signerName
        self.signerRole = signerRole
        self.width = width
        self.height = height
        self.bytes = bytes
        self.createdAt = createdAt
        self.deletedAt = deletedAt
    }
}

public struct LaborEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let workOrderID: String
    public var startedAt: Date
    public var endedAt: Date?
    public var minutes: Int
    public var hourlyRate: Double
    public var note: String

    public init(
        id: String,
        workOrderID: String,
        startedAt: Date,
        endedAt: Date? = nil,
        minutes: Int,
        hourlyRate: Double = 95.0,
        note: String = ""
    ) {
        self.id = id
        self.workOrderID = workOrderID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.minutes = minutes
        self.hourlyRate = hourlyRate
        self.note = note
    }

    public var totalCost: Double {
        (Double(minutes) / 60.0) * hourlyRate
    }
}

public struct CatalogItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var sku: String
    public var name: String
    public var unit: String
    public var unitCost: Double

    public init(id: String, sku: String, name: String, unit: String, unitCost: Double) {
        self.id = id
        self.sku = sku
        self.name = name
        self.unit = unit
        self.unitCost = unitCost
    }
}

public struct PartEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let workOrderID: String
    public var catalogItemID: String
    public var itemName: String
    public var sku: String
    public var quantity: Double
    public var unitCost: Double

    public init(
        id: String,
        workOrderID: String,
        catalogItemID: String,
        itemName: String,
        sku: String,
        quantity: Double,
        unitCost: Double
    ) {
        self.id = id
        self.workOrderID = workOrderID
        self.catalogItemID = catalogItemID
        self.itemName = itemName
        self.sku = sku
        self.quantity = quantity
        self.unitCost = unitCost
    }

    public var totalCost: Double {
        quantity * unitCost
    }
}

public enum ApprovalDecision: String, Codable, Sendable {
    case approved
    case rejected
}

public struct Approval: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let workOrderID: String
    public var approverID: String
    public var decision: ApprovalDecision
    public var note: String?
    public var at: Date

    public init(
        id: String,
        workOrderID: String,
        approverID: String,
        decision: ApprovalDecision,
        note: String? = nil,
        at: Date = Date()
    ) {
        self.id = id
        self.workOrderID = workOrderID
        self.approverID = approverID
        self.decision = decision
        self.note = note
        self.at = at
    }
}

// MARK: - Sync Outbox Models

public enum SyncOperationKind: String, Codable, CaseIterable, Sendable {
    case upsertEvent
    case uploadAttachment
    case uploadSignature
    case stateChange
    case labor
    case parts
    case templatePublish
}

public struct SyncOperation: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let seq: Int64
    public var kind: SyncOperationKind
    public var entityID: String
    public var payload: String
    public var attempts: Int
    public var lastError: String?
    public var createdAt: Date

    public init(
        id: String,
        seq: Int64,
        kind: SyncOperationKind,
        entityID: String,
        payload: String,
        attempts: Int = 0,
        lastError: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.seq = seq
        self.kind = kind
        self.entityID = entityID
        self.payload = payload
        self.attempts = attempts
        self.lastError = lastError
        self.createdAt = createdAt
    }
}

public enum SyncStatusState: Equatable, Sendable {
    case idle(lastSyncedAt: Date?)
    case syncing(pendingCount: Int)
    case offline(pendingCount: Int)
    case failed(message: String, pendingCount: Int)

    public var pillText: String {
        switch self {
        case .idle(let last):
            if let last {
                let rel = RelativeDateTimeFormatter()
                rel.unitsStyle = .abbreviated
                return "Synced \(rel.localizedString(for: last, relativeTo: Date()))"
            }
            return "All synced"
        case .syncing(let pending):
            return "Syncing (\(pending))…"
        case .offline(let pending):
            return pending > 0 ? "Offline · \(pending) queued" : "Offline"
        case .failed(_, let pending):
            return "Sync issue (\(pending))"
        }
    }

    public var pendingCount: Int {
        switch self {
        case .idle: return 0
        case .syncing(let p), .offline(let p), .failed(_, let p): return p
        }
    }

    public var isSyncing: Bool {
        if case .syncing = self { return true }
        return false
    }

    public var isOffline: Bool {
        if case .offline = self { return true }
        return false
    }
}

public struct AuthSession: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let user: User
    public let expiresAt: Date

    public init(accessToken: String, refreshToken: String, user: User, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.user = user
        self.expiresAt = expiresAt
    }
}

public struct AnalyticsSummary: Codable, Equatable, Sendable {
    public let totalWorkOrders: Int
    public let completedCount: Int
    public let pendingApprovalCount: Int
    public let blockedCount: Int
    public let slaComplianceRate: Double
    public let avgCompletionMinutes: Int
    public let weeklyCompletions: [DailyCompletionStat]

    public init(
        totalWorkOrders: Int,
        completedCount: Int,
        pendingApprovalCount: Int,
        blockedCount: Int,
        slaComplianceRate: Double,
        avgCompletionMinutes: Int,
        weeklyCompletions: [DailyCompletionStat]
    ) {
        self.totalWorkOrders = totalWorkOrders
        self.completedCount = completedCount
        self.pendingApprovalCount = pendingApprovalCount
        self.blockedCount = blockedCount
        self.slaComplianceRate = slaComplianceRate
        self.avgCompletionMinutes = avgCompletionMinutes
        self.weeklyCompletions = weeklyCompletions
    }
}

public struct DailyCompletionStat: Identifiable, Codable, Equatable, Sendable {
    public var id: String { dayLabel }
    public let dayLabel: String
    public let completed: Int
    public let slaTarget: Int

    public init(dayLabel: String, completed: Int, slaTarget: Int) {
        self.dayLabel = dayLabel
        self.completed = completed
        self.slaTarget = slaTarget
    }
}
