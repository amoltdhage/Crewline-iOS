@preconcurrency import CoreData
import Foundation

public final class CoreDataCatalogRepository: CatalogRepositoryProtocol, @unchecked Sendable {
    private let persistence: PersistenceController

    public init(persistence: PersistenceController) {
        self.persistence = persistence
    }

    public func fetchCatalogItems() async throws -> [CatalogItem] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDCatalogItem.fetchRequest()
            req.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func saveCatalogItem(_ item: CatalogItem) async throws {
        try await persistence.performBackgroundTask { ctx in
            let req = CDCatalogItem.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", item.id)
            req.fetchLimit = 1
            let cd = try ctx.fetch(req).first ?? CDCatalogItem(context: ctx)
            cd.apply(item)
        }
    }
}
