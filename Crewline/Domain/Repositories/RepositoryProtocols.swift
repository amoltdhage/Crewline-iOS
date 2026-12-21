import Combine
import Foundation

// MARK: - Repository & Infrastructure Protocols (Domain Layer)

public protocol WorkOrderRepositoryProtocol: Sendable {
    func fetchToday(since cursor: String?, state: WorkOrderState?, assignedTo: String?) async throws -> [WorkOrder]
    func fetchAll(state: WorkOrderState?, siteID: String?, assignedTo: String?) async throws -> [WorkOrder]
    func fetchByID(_ id: String) async throws -> WorkOrder?
    func create(_ model: WorkOrder) async throws
    func update(_ model: WorkOrder) async throws
    func delete(id: String) async throws

    func fetchSites() async throws -> [Site]
    func fetchSite(id: String) async throws -> Site?
    func saveSite(_ site: Site) async throws

    func fetchAssets(siteID: String?) async throws -> [Asset]
    func saveAsset(_ asset: Asset) async throws

    func fetchUsers() async throws -> [User]
    func saveUser(_ user: User) async throws

    func fetchTimeline(workOrderID: String) async throws -> [TimelineEvent]
    func appendTimelineEvent(_ event: TimelineEvent, enqueueOutbox: Bool) async throws

    func fetchAttachments(workOrderID: String) async throws -> [Attachment]
    func saveAttachment(_ attachment: Attachment, enqueueOutbox: Bool) async throws
    func softDeleteAttachment(id: String, actorID: String) async throws

    func fetchResponses(workOrderID: String) async throws -> [InspectionResponse]
    func saveResponses(_ responses: [InspectionResponse], workOrderID: String, actorID: String) async throws

    func fetchLaborEntries(workOrderID: String) async throws -> [LaborEntry]
    func saveLaborEntry(_ entry: LaborEntry, actorID: String) async throws

    func fetchPartEntries(workOrderID: String) async throws -> [PartEntry]
    func savePartEntry(_ entry: PartEntry, actorID: String) async throws

    func fetchApprovals(workOrderID: String) async throws -> [Approval]
    func saveApproval(_ approval: Approval) async throws

    func fetchPendingOutboxOperations() async throws -> [SyncOperation]
    func enqueueSyncOperation(_ op: SyncOperation) async throws
    func search(query: String) async throws -> (workOrders: [WorkOrder], sites: [Site], assets: [Asset])
}

public protocol TemplateRepositoryProtocol: Sendable {
    func fetchAllTemplates() async throws -> [InspectionTemplate]
    func fetchLatestTemplates() async throws -> [InspectionTemplate]
    func fetchTemplate(id: String) async throws -> InspectionTemplate?
    func publishTemplate(_ template: InspectionTemplate, actorID: String) async throws -> InspectionTemplate
}

public protocol CatalogRepositoryProtocol: Sendable {
    func fetchCatalogItems() async throws -> [CatalogItem]
    func saveCatalogItem(_ item: CatalogItem) async throws
}

public protocol KeychainServiceProtocol: Sendable {
    func save(_ data: Data, forKey key: String) throws
    func read(forKey key: String) throws -> Data?
    func delete(forKey key: String) throws
    func purgeAll() throws
}

public protocol AuthServiceProtocol: Sendable {
    func currentSession() async -> AuthSession?
    func signIn(email: String, password: String) async throws -> AuthSession
    func signInDemo(role: UserRole) async throws -> AuthSession
    func refreshSession() async throws -> AuthSession
    func signOut() async throws
    func needsBiometricUnlock(now: Date) async -> Bool
    func recordBackgroundTimestamp(at date: Date) async
    func markBiometricUnlocked() async
}

public protocol SyncEngineProtocol: Sendable {
    var statusStream: AsyncStream<SyncStatusState> { get }
    func currentStatus() async -> SyncStatusState
    func setSimulatedOffline(_ offline: Bool) async
    func isSimulatedOffline() async -> Bool
    func drain() async
    func pullDelta() async
}
