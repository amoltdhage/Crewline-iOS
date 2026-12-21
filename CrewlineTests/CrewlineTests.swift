import CoreData
import Foundation
import XCTest
#if canImport(CrewlineCore)
@testable import CrewlineCore
#else
@testable import Crewline
#endif

final class CrewlineTests: XCTestCase {

    // MARK: - Helpers

    private func makeInMemoryStack() -> (PersistenceController, CoreDataWorkOrderRepository, CoreDataTemplateRepository) {
        let persistence = PersistenceController(inMemory: true)
        let woRepo = CoreDataWorkOrderRepository(persistence: persistence)
        let tplRepo = CoreDataTemplateRepository(persistence: persistence)
        return (persistence, woRepo, tplRepo)
    }

    private func makeMockAPIService(handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)) -> APIService {
        MockURLProtocol.reset()
        MockURLProtocol.requestHandler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return APIService(session: URLSession(configuration: config), baseURL: "https://mock.crewline.io")
    }

    // MARK: - 1. State Machine & Closure Evidence Gates

    func testWorkOrderStateTransitionsAndEvidenceGates() async throws {
        let (persistence, woRepo, tplRepo) = makeInMemoryStack()
        try await DemoDataSeeder.seedIfEmpty(persistence: persistence)
        let tech = DemoDataSeeder.techMarco
        let ucase = TransitionWorkOrderUCase(repository: woRepo, templateRepository: tplRepo)

        // Legal transitions: assigned -> enRoute -> onSite -> inProgress
        let s1 = try await ucase.execute(workOrderID: "wo_101", to: .enRoute, actor: tech)
        XCTAssertEqual(s1.state, .enRoute)

        let s2 = try await ucase.execute(workOrderID: "wo_101", to: .onSite, actor: tech)
        XCTAssertEqual(s2.state, .onSite)

        let s3 = try await ucase.execute(workOrderID: "wo_101", to: .inProgress, actor: tech)
        XCTAssertEqual(s3.state, .inProgress)

        // Illegal transition: inProgress -> approved directly must fail
        do {
            _ = try await ucase.execute(workOrderID: "wo_101", to: .approved, actor: tech)
            XCTFail("Expected invalidStateTransition")
        } catch let err as DomainError {
            XCTAssertEqual(err, .invalidStateTransition(from: .inProgress, to: .approved))
        }

        // Blocker without note must fail
        do {
            _ = try await ucase.execute(workOrderID: "wo_101", to: .blocked, actor: tech, blockerReason: "Safety Hazard", blockerNote: "")
            XCTFail("Expected blockerReasonRequired")
        } catch let err as DomainError {
            XCTAssertEqual(err, .blockerReasonRequired)
        }

        // Closure without photo/signature must fail
        do {
            _ = try await ucase.execute(workOrderID: "wo_101", to: .pendingApproval, actor: tech)
            XCTFail("Expected missingClosureEvidence")
        } catch let err as DomainError {
            if case .missingClosureEvidence = err {
                // expected
            } else {
                XCTFail("Unexpected error: \(err)")
            }
        }

        // Add required photo, signature, and checklist answers -> closure succeeds
        try await woRepo.saveAttachment(
            Attachment(id: "att_p1", workOrderID: "wo_101", kind: .photo, localURL: "/tmp/p.jpg", width: 100, height: 100, bytes: 1024),
            enqueueOutbox: true
        )
        try await woRepo.saveAttachment(
            Attachment(id: "att_s1", workOrderID: "wo_101", kind: .signature, localURL: "/tmp/s.png", signerName: "Samira", width: 200, height: 100, bytes: 512),
            enqueueOutbox: true
        )
        let responses = [
            InspectionResponse(workOrderID: "wo_101", itemID: "itm_ppe", value: "true", answeredBy: tech.id),
            InspectionResponse(workOrderID: "wo_101", itemID: "itm_loto", value: "true", answeredBy: tech.id),
            InspectionResponse(workOrderID: "wo_101", itemID: "itm_hazard", value: "Clear", answeredBy: tech.id),
            InspectionResponse(workOrderID: "wo_101", itemID: "itm_pressure", value: "120", answeredBy: tech.id),
            InspectionResponse(workOrderID: "wo_101", itemID: "itm_abnormal", value: "false", answeredBy: tech.id),
            InspectionResponse(workOrderID: "wo_101", itemID: "itm_photo_check", value: "photo_captured", answeredBy: tech.id),
            InspectionResponse(workOrderID: "wo_101", itemID: "itm_sig_check", value: "signature_captured", answeredBy: tech.id)
        ]
        try await woRepo.saveResponses(responses, workOrderID: "wo_101", actorID: tech.id)

        let closed = try await ucase.execute(workOrderID: "wo_101", to: .pendingApproval, actor: tech)
        XCTAssertEqual(closed.state, .pendingApproval)
    }

    // MARK: - 2. SmartLogicEngine

    func testSmartLogicShowHideAndRequireRules() {
        let template = DemoDataSeeder.defaultTemplate()

        // When abnormal = false, severity & finding notes are hidden and not required
        let normalEval = SmartLogicEngine.evaluate(template: template, answeredItems: ["itm_abnormal": "false"])
        XCTAssertEqual(normalEval["itm_severity"]?.isVisible, false)
        XCTAssertEqual(normalEval["itm_severity"]?.isRequired, false)
        XCTAssertEqual(normalEval["itm_finding_notes"]?.isVisible, false)

        // When abnormal = true, severity & finding notes become visible AND required
        let abnormalEval = SmartLogicEngine.evaluate(template: template, answeredItems: ["itm_abnormal": "true"])
        XCTAssertEqual(abnormalEval["itm_severity"]?.isVisible, true)
        XCTAssertEqual(abnormalEval["itm_severity"]?.isRequired, true)
        XCTAssertEqual(abnormalEval["itm_finding_notes"]?.isVisible, true)
        XCTAssertEqual(abnormalEval["itm_finding_notes"]?.isRequired, true)

        // Numeric gt/lt & multiChoice includes
        let gtRule = SmartLogicRule(whenItemID: "p", op: .gt, value: "200", thenAction: .require)
        XCTAssertTrue(SmartLogicEngine.evaluateRule(gtRule, against: "215.5"))
        XCTAssertFalse(SmartLogicEngine.evaluateRule(gtRule, against: "199"))

        let incRule = SmartLogicRule(whenItemID: "c", op: .includes, value: "Oil Filter", thenAction: .show)
        XCTAssertTrue(SmartLogicEngine.evaluateRule(incRule, against: "Belt Tension, Oil Filter"))
        XCTAssertFalse(SmartLogicEngine.evaluateRule(incRule, against: "Belt Tension"))
    }

    // MARK: - 3. Core Data Repository CRUD & Template Version Pinning

    func testWorkOrderRepositoryCRUDAndTemplateVersioning() async throws {
        let (_, woRepo, tplRepo) = makeInMemoryStack()
        let now = Date()
        let wo = WorkOrder(
            id: "wo_crud_1",
            number: "WO-9001",
            title: "Boiler Relief Valve Inspection",
            description: "Annual ASME check",
            priority: .high,
            state: .assigned,
            siteID: "site_a",
            assignedTo: "usr_marco",
            scheduledFor: now,
            dueAt: now.addingTimeInterval(7200),
            createdAt: now,
            updatedAt: now
        )
        try await woRepo.create(wo)
        let fetched = try await woRepo.fetchToday(since: nil, state: .assigned, assignedTo: "usr_marco")
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.number, "WO-9001")

        var updated = wo
        updated.title = "Boiler Relief Valve — Updated"
        try await woRepo.update(updated)
        let reloaded = try await woRepo.fetchByID("wo_crud_1")
        XCTAssertEqual(reloaded?.title, "Boiler Relief Valve — Updated")

        // Template versioning: publishing v2 leaves v1 intact
        let v1 = DemoDataSeeder.defaultTemplate(now: now)
        let published1 = try await tplRepo.publishTemplate(v1, actorID: "usr_alex")
        let published2 = try await tplRepo.publishTemplate(published1, actorID: "usr_alex")
        XCTAssertEqual(published1.version, 1)
        XCTAssertEqual(published2.version, 2)
        let fetchedV1 = try await tplRepo.fetchTemplate(id: published1.id)
        XCTAssertNotNil(fetchedV1)

        try await woRepo.delete(id: "wo_crud_1")
        let afterDelete = try await woRepo.fetchByID("wo_crud_1")
        XCTAssertNil(afterDelete)
    }

    // MARK: - 4. SyncEngine Offline Burst -> Reconnect & 409 Conflict Handling

    func testSyncEngineOfflineBurstDrainSuccess() async throws {
        let (persistence, woRepo, _) = makeInMemoryStack()
        let keychain = TestKeychainService()
        let auth = AuthService(keychain: keychain)
        _ = try await auth.signInDemo(role: .technician)

        let api = makeMockAPIService { request in
            let url = request.url!
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data: Data
            if url.path.hasSuffix("/events") {
                data = try encoder.encode(SyncBatchResponse(success: true, acceptedCount: 1))
            } else {
                data = try encoder.encode(DeltaSyncPage(items: [], nextCursor: "c1"))
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, data)
        }

        let engine = SyncEngine(persistence: persistence, api: api, authService: auth)
        await engine.setSimulatedOffline(true)

        let now = Date()
        let wo = WorkOrder(
            id: "wo_sync_1",
            number: "WO-5001",
            title: "Offline Test Job",
            description: "Created offline",
            priority: .urgent,
            state: .inProgress,
            siteID: "site_b",
            assignedTo: "usr_marco",
            scheduledFor: now,
            dueAt: now.addingTimeInterval(3600),
            createdAt: now,
            updatedAt: now,
            localDirty: true
        )
        try await woRepo.create(wo)
        try await woRepo.enqueueSyncOperation(SyncOperation(
            id: ULIDGenerator.generate(date: now),
            seq: 1,
            kind: .stateChange,
            entityID: wo.id,
            payload: "{\"to\":\"in_progress\"}",
            createdAt: now
        ))

        let pendingWhileOffline = try await woRepo.fetchPendingOutboxOperations()
        XCTAssertEqual(pendingWhileOffline.count, 1)

        // Reconnect and drain
        await engine.setSimulatedOffline(false)

        let remainingAfterDrain = try await woRepo.fetchPendingOutboxOperations()
        XCTAssertTrue(remainingAfterDrain.isEmpty)

        let timeline = try await woRepo.fetchTimeline(workOrderID: wo.id)
        XCTAssertTrue(timeline.contains { $0.payloadJSON.contains("sync_batch_committed") })

        let syncedOrder = try await woRepo.fetchByID(wo.id)
        XCTAssertEqual(syncedOrder?.localDirty, false)
    }

    func testSyncEngineHandles409ConflictByAppendingBatchRejectedAndRequeuing() async throws {
        let (persistence, woRepo, _) = makeInMemoryStack()
        let auth = AuthService(keychain: TestKeychainService())
        _ = try await auth.signInDemo(role: .technician)

        let lock = NSLock()
        nonisolated(unsafe) var postCount = 0

        let api = makeMockAPIService { request in
            let url = request.url!
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601

            if url.path.hasSuffix("/events") {
                lock.lock()
                postCount += 1
                let current = postCount
                lock.unlock()

                if current == 1 {
                    let data = try encoder.encode(SyncBatchResponse(success: true, acceptedCount: 1))
                    return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, data)
                } else {
                    let data = Data("{\"title\":\"Out of order sequence\"}".utf8)
                    return (HTTPURLResponse(url: url, statusCode: 409, httpVersion: "HTTP/1.1", headerFields: nil)!, data)
                }
            }
            let data = try encoder.encode(DeltaSyncPage(items: [], nextCursor: "c2"))
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, data)
        }

        let engine = SyncEngine(persistence: persistence, api: api, authService: auth, maxConcurrency: 1)
        let now = Date()

        // Group A (succeeds)
        try await woRepo.enqueueSyncOperation(SyncOperation(id: "op_a1", seq: 1, kind: .stateChange, entityID: "wo_a", payload: "{}", createdAt: now))
        // Group B (2 ops -> 409 Conflict)
        try await woRepo.enqueueSyncOperation(SyncOperation(id: "op_b1", seq: 2, kind: .stateChange, entityID: "wo_b", payload: "{}", createdAt: now))
        try await woRepo.enqueueSyncOperation(SyncOperation(id: "op_b2", seq: 3, kind: .upsertEvent, entityID: "wo_b", payload: "{}", createdAt: now))

        await engine.drain()

        let remaining = try await woRepo.fetchPendingOutboxOperations()
        XCTAssertEqual(remaining.count, 2)
        XCTAssertTrue(remaining.allSatisfy { $0.entityID == "wo_b" && $0.attempts == 1 })

        let timelineB = try await woRepo.fetchTimeline(workOrderID: "wo_b")
        XCTAssertTrue(timelineB.contains { $0.type == .batchRejected })
    }

    // MARK: - 5. ConflictResolver Deterministic Rules

    func testConflictResolverApprovalAuthorityAndReassignmentPreservation() {
        let now = Date()
        let local = WorkOrder(
            id: "wo_c",
            number: "WO-700",
            title: "Local Title",
            description: "Local Desc",
            priority: .medium,
            state: .complete,
            siteID: "site_a",
            assignedTo: "usr_marco",
            scheduledFor: now,
            dueAt: now.addingTimeInterval(3600),
            templateVersionID: "tpl_v1",
            createdAt: now,
            updatedAt: now
        )
        let remote = WorkOrder(
            id: "wo_c",
            number: "WO-700",
            title: "Updated Dispatch Title",
            description: "Local Desc",
            priority: .urgent,
            state: .rejected,
            siteID: "site_a",
            assignedTo: "usr_elena",
            scheduledFor: now,
            dueAt: now.addingTimeInterval(3600),
            templateVersionID: "tpl_v2",
            rejectionNote: "Missing serial plate photo",
            createdAt: now,
            updatedAt: now.addingTimeInterval(120),
            serverUpdatedAt: now.addingTimeInterval(120),
            version: 2
        )

        let resolved = ConflictResolver.resolve(local: local, remote: remote, actorID: "usr_dana", now: now)
        XCTAssertEqual(resolved.mergedWorkOrder.state, .rejected)
        XCTAssertEqual(resolved.mergedWorkOrder.rejectionNote, "Missing serial plate photo")
        XCTAssertEqual(resolved.mergedWorkOrder.assignedTo, "usr_elena")
        XCTAssertEqual(resolved.mergedWorkOrder.templateVersionID, "tpl_v1") // Pinned version never upgraded mid-job
        XCTAssertNotNil(resolved.reassignmentNotice)
        XCTAssertEqual(resolved.auditEvents.count, 2)
    }

    // MARK: - 6. Keychain, Auth Biometric Grace, PDF Renderer, WCAG Contrast

    func testKeychainAndBiometricTimeout() async throws {
        let kc = TestKeychainService()
        let auth = AuthService(keychain: kc)
        let session = try await auth.signIn(email: "marco@crewline.io", password: "password")
        XCTAssertEqual(session.user.role, .technician)

        let now = Date()
        await auth.recordBackgroundTimestamp(at: now)
        let needsAt2Min = await auth.needsBiometricUnlock(now: now.addingTimeInterval(120))
        XCTAssertFalse(needsAt2Min)

        let needsAt6Min = await auth.needsBiometricUnlock(now: now.addingTimeInterval(360))
        XCTAssertTrue(needsAt6Min)

        await auth.markBiometricUnlocked()
        let needsAfterUnlock = await auth.needsBiometricUnlock(now: now.addingTimeInterval(365))
        XCTAssertFalse(needsAfterUnlock)
    }

    func testPDFReportRendererProducesValidPDFData() {
        let now = Date()
        let wo = WorkOrder(
            id: "wo_pdf",
            number: "WO-888",
            title: "Chiller Verification",
            description: "Full check",
            priority: .high,
            state: .pendingApproval,
            siteID: "site_a",
            scheduledFor: now,
            dueAt: now.addingTimeInterval(3600),
            createdAt: now,
            updatedAt: now
        )
        let site = Site(id: "site_a", name: "Northgate", address: "4200 Harbor Way", contactName: "Samira", contactPhone: "555-0100")
        let tpl = DemoDataSeeder.defaultTemplate(now: now)
        let renderer = PDFReportRenderer()
        let data = renderer.render(
            workOrder: wo,
            site: site,
            technicianName: "Marco Rossi",
            template: tpl,
            responses: [InspectionResponse(workOrderID: "wo_pdf", itemID: "itm_ppe", value: "true", answeredBy: "usr_marco")],
            laborEntries: [LaborEntry(id: "l1", workOrderID: "wo_pdf", startedAt: now, minutes: 90)],
            partEntries: [PartEntry(id: "p1", workOrderID: "wo_pdf", catalogItemID: "c1", itemName: "Filter", sku: "FLT-1", quantity: 1, unitCost: 50)],
            attachments: []
        )
        XCTAssertGreaterThan(data.count, 500)
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "%PDF")
    }

    func testWCAGContrastMeetsAA() {
        let lightRatio = AccessibilityContrastHelper.contrastRatio(foregroundHex: "#202020", backgroundHex: "#FAFAFA")
        let darkRatio = AccessibilityContrastHelper.contrastRatio(foregroundHex: "#E8E8E8", backgroundHex: "#1F1F1F")
        XCTAssertGreaterThanOrEqual(lightRatio, 4.5)
        XCTAssertGreaterThanOrEqual(darkRatio, 4.5)
    }

    func testAPIServiceErrorMapping() async {
        let api = makeMockAPIService { request in
            let body = Data("{\"title\":\"Maintenance\",\"status\":503,\"detail\":\"Backend upgrading\"}".utf8)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (resp, body)
        }
        do {
            _ = try await api.fetch(APIService.Request(path: "/v1/me"), decodeTo: User.self, maxRetries: 0)
            XCTFail("Expected server error")
        } catch let err as APIError {
            XCTAssertEqual(err, .server(ProblemDetail(title: "Maintenance", status: 503, detail: "Backend upgrading")))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
