import Foundation
import Observation
import SwiftUI

/// Centralized dependency injection container (Architecture §1.2).
@MainActor
@Observable
public final class DIContainer {
    public static let shared = DIContainer()

    public let persistence: PersistenceController
    public let api: APIServiceProtocol
    public let keychain: KeychainServiceProtocol
    public let authService: AuthServiceProtocol
    public let syncEngine: SyncEngineProtocol
    public let workOrderRepo: WorkOrderRepositoryProtocol
    public let templateRepo: TemplateRepositoryProtocol
    public let catalogRepo: CatalogRepositoryProtocol
    public let pdfRenderer: PDFReportRenderer

    public init(
        persistence: PersistenceController = .shared,
        api: APIServiceProtocol = APIService(),
        keychain: KeychainServiceProtocol = KeychainService.shared
    ) {
        self.persistence = persistence
        self.api = api
        self.keychain = keychain
        let auth = AuthService(keychain: keychain)
        self.authService = auth
        self.syncEngine = SyncEngine(persistence: persistence, api: api, authService: auth)
        self.workOrderRepo = CoreDataWorkOrderRepository(persistence: persistence)
        self.templateRepo = CoreDataTemplateRepository(persistence: persistence)
        self.catalogRepo = CoreDataCatalogRepository(persistence: persistence)
        self.pdfRenderer = PDFReportRenderer()
    }

    public static func makeInMemoryTestContainer() -> DIContainer {
        DIContainer(
            persistence: PersistenceController(inMemory: true),
            api: APIService(),
            keychain: TestKeychainService()
        )
    }
}

/// Injects `DIContainer` into the SwiftUI environment at the root (Architecture §1.2).
public struct DIDependencyModifier: ViewModifier {
    private let container: DIContainer

    public init(container: DIContainer = .shared) {
        self.container = container
    }

    public func body(content: Content) -> some View {
        content
            .environment(container)
    }
}

/// Listens for `syncEngineShouldDrain` notifications and drains the SyncEngine actor (Roadmap Phase 2).
public struct SyncDrainOnEnqueueModifier: ViewModifier {
    @Environment(DIContainer.self) private var container

    public func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .syncEngineShouldDrain)) { _ in
                Task {
                    await container.syncEngine.drain()
                }
            }
    }
}

public extension View {
    func onSyncOperationEnqueued() -> some View {
        modifier(SyncDrainOnEnqueueModifier())
    }
}
