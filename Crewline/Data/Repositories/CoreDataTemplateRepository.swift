@preconcurrency import CoreData
import Foundation

public final class CoreDataTemplateRepository: TemplateRepositoryProtocol, @unchecked Sendable {
    private let persistence: PersistenceController

    public init(persistence: PersistenceController) {
        self.persistence = persistence
    }

    public func fetchAllTemplates() async throws -> [InspectionTemplate] {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDInspectionTemplate.fetchRequest()
            req.sortDescriptors = [
                NSSortDescriptor(key: "name", ascending: true),
                NSSortDescriptor(key: "version", ascending: false)
            ]
            return try context.fetch(req).map { $0.toDomain() }
        }
    }

    public func fetchLatestTemplates() async throws -> [InspectionTemplate] {
        let all = try await fetchAllTemplates()
        var latestByGroup: [String: InspectionTemplate] = [:]
        for tpl in all {
            if let existing = latestByGroup[tpl.templateGroupID] {
                if tpl.version > existing.version {
                    latestByGroup[tpl.templateGroupID] = tpl
                }
            } else {
                latestByGroup[tpl.templateGroupID] = tpl
            }
        }
        return latestByGroup.values.sorted { $0.name < $1.name }
    }

    public func fetchTemplate(id: String) async throws -> InspectionTemplate? {
        let context = persistence.viewContext
        return try await context.perform {
            let req = CDInspectionTemplate.fetchRequest()
            req.predicate = NSPredicate(format: "id == %@", id)
            req.fetchLimit = 1
            return try context.fetch(req).first?.toDomain()
        }
    }

    public func publishTemplate(_ template: InspectionTemplate, actorID: String) async throws -> InspectionTemplate {
        let existing = try await fetchAllTemplates().filter { $0.templateGroupID == template.templateGroupID }
        let nextVersion = (existing.map(\.version).max() ?? 0) + 1
        let now = Date()
        let published = InspectionTemplate(
            id: "tpl_\(ULIDGenerator.generate(date: now))",
            templateGroupID: template.templateGroupID,
            version: nextVersion,
            name: template.name,
            sections: template.sections,
            createdAt: now
        )

        try await persistence.performBackgroundTask { ctx in
            let cd = CDInspectionTemplate(context: ctx)
            cd.apply(published)
            let op = SyncOperation(
                id: ULIDGenerator.generate(date: now),
                seq: Int64(now.timeIntervalSince1970 * 1000),
                kind: .templatePublish,
                entityID: published.id,
                payload: "{\"templateGroupID\":\"\(published.templateGroupID)\",\"version\":\(published.version),\"actor\":\"\(actorID)\"}",
                createdAt: now
            )
            try ctx.enqueueSyncOperation(op)
        }
        return published
    }
}
