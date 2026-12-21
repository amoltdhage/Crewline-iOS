@preconcurrency import CoreData
import Foundation

/// Seeds realistic enterprise field-ops fixtures on first launch so Crewline is immediately
/// demonstrable across all 4 RBAC personas (Marco, Priya, Dana, Admin) offline and online.
public enum DemoDataSeeder {
    public static let techMarco = User(id: "usr_marco", name: "Marco Rossi", email: "marco@crewline.io", role: .technician)
    public static let techElena = User(id: "usr_elena", name: "Elena Vance", email: "elena@crewline.io", role: .technician)
    public static let dispatcherPriya = User(id: "usr_priya", name: "Priya Nair", email: "priya@crewline.io", role: .dispatcher)
    public static let managerDana = User(id: "usr_dana", name: "Dana Mercer", email: "dana@crewline.io", role: .manager)
    public static let adminAlex = User(id: "usr_alex", name: "Alex Chen", email: "alex@crewline.io", role: .admin)

    public static let allUsers: [User] = [techMarco, techElena, dispatcherPriya, managerDana, adminAlex]

    public static func defaultTemplate(now: Date = Date()) -> InspectionTemplate {
        let safetySection = InspectionSection(
            id: "sec_safety",
            title: "Pre-Work Safety & Lockout",
            items: [
                InspectionItem(id: "itm_ppe", prompt: "PPE & arc-flash gear verified?", type: .boolean, required: true),
                InspectionItem(id: "itm_loto", prompt: "Lockout / Tagout applied and verified zero energy", type: .boolean, required: true),
                InspectionItem(
                    id: "itm_hazard",
                    prompt: "Site condition rating",
                    type: .singleChoice,
                    required: true,
                    choices: ["Clear", "Restricted Access", "Confined Space"]
                )
            ]
        )

        let mechanicalSection = InspectionSection(
            id: "sec_mech",
            title: "Mechanical & Telemetry Readings",
            items: [
                InspectionItem(id: "itm_pressure", prompt: "Discharge pressure (PSI)", type: .numeric, required: true, min: 0, max: 350),
                InspectionItem(id: "itm_abnormal", prompt: "Abnormal readings or vibration detected?", type: .boolean, required: true),
                InspectionItem(
                    id: "itm_severity",
                    prompt: "Corrective severity level",
                    type: .singleChoice,
                    required: false,
                    choices: ["Minor Advisory", "Schedule Follow-up", "Critical Shutdown"],
                    logic: [SmartLogicRule(whenItemID: "itm_abnormal", op: .equals, value: "true", thenAction: .show),
                            SmartLogicRule(whenItemID: "itm_abnormal", op: .equals, value: "true", thenAction: .require)]
                ),
                InspectionItem(
                    id: "itm_finding_notes",
                    prompt: "Describe abnormal finding & corrective action",
                    type: .text,
                    required: false,
                    logic: [SmartLogicRule(whenItemID: "itm_abnormal", op: .equals, value: "true", thenAction: .show),
                            SmartLogicRule(whenItemID: "itm_abnormal", op: .equals, value: "true", thenAction: .require)]
                ),
                InspectionItem(
                    id: "itm_checks",
                    prompt: "Subsystems serviced",
                    type: .multiChoice,
                    required: false,
                    choices: ["Oil Filter", "Belt Tension", "Condenser Coil", "Relay Contacts"]
                )
            ]
        )

        let closeoutSection = InspectionSection(
            id: "sec_close",
            title: "Verification & Sign-off",
            items: [
                InspectionItem(id: "itm_photo_check", prompt: "After-service unit photo captured", type: .photo, required: true),
                InspectionItem(id: "itm_sig_check", prompt: "Site supervisor sign-off obtained", type: .signature, required: true)
            ]
        )

        return InspectionTemplate(
            id: "tpl_compressor_v1",
            templateGroupID: "grp_compressor",
            version: 1,
            name: "Compressor & HVAC Preventive Inspection",
            sections: [safetySection, mechanicalSection, closeoutSection],
            createdAt: now.addingTimeInterval(-86400 * 7)
        )
    }

    public static func seedIfEmpty(persistence: PersistenceController) async throws {
        let count = try await persistence.performBackgroundTask { ctx in
            let req = CDWorkOrder.fetchRequest()
            return try ctx.count(for: req)
        }
        guard count == 0 else { return }

        let now = Date()
        let tpl = defaultTemplate(now: now)

        let sites = [
            Site(id: "site_a", name: "Northgate Logistics Hub", address: "4200 Harbor Way, Oakland, CA", geo: GeoCoordinate(latitude: 37.7955, longitude: -122.2792), contactName: "Samira Patel", contactPhone: "(510) 555-0142"),
            Site(id: "site_b", name: "Pacific Cold Storage — Plant B", address: "880 Industrial Pkwy, San Jose, CA", geo: GeoCoordinate(latitude: 37.3382, longitude: -121.8863), contactName: "David Kim", contactPhone: "(408) 555-0198"),
            Site(id: "site_c", name: "Bayview Medical Pavilion", address: "1550 Mission St, San Francisco, CA", geo: GeoCoordinate(latitude: 37.7749, longitude: -122.4194), contactName: "Claire Moreau", contactPhone: "(415) 555-0117")
        ]

        let assets = [
            Asset(id: "ast_1", siteID: "site_b", name: "Rotary Screw Compressor #4", category: "HVAC / Compression", serial: "IR-99204-B", qrCode: "CREW-AST-001", lastServiceAt: now.addingTimeInterval(-86400 * 45)),
            Asset(id: "ast_2", siteID: "site_a", name: "Rooftop Chiller Unit 2", category: "Chiller", serial: "TRN-4412-R2", qrCode: "CREW-AST-002", lastServiceAt: now.addingTimeInterval(-86400 * 90)),
            Asset(id: "ast_3", siteID: "site_c", name: "Backup Diesel Generator 750kW", category: "Power Gen", serial: "CAT-750-M9", qrCode: "CREW-AST-003", lastServiceAt: now.addingTimeInterval(-86400 * 30))
        ]

        let catalog = [
            CatalogItem(id: "cat_1", sku: "FLT-402", name: "High-Capacity Oil Separator Filter", unit: "ea", unitCost: 84.50),
            CatalogItem(id: "cat_2", sku: "BLT-118", name: "V-Belt Drive Set (Matched Pair)", unit: "set", unitCost: 46.00),
            CatalogItem(id: "cat_3", sku: "SNS-904", name: "Discharge Pressure Transducer 0-500 PSI", unit: "ea", unitCost: 135.00),
            CatalogItem(id: "cat_4", sku: "LUB-012", name: "Synthetic Compressor Oil (5 Gal)", unit: "pail", unitCost: 162.00)
        ]

        let workOrders = [
            WorkOrder(
                id: "wo_101",
                number: "WO-4081",
                title: "Compressor inspection — Plant B",
                description: "Quarterly preventive inspection on Rotary Screw Compressor #4. Plant room basement has limited cellular reception.",
                priority: .urgent,
                state: .assigned,
                siteID: "site_b",
                assetID: "ast_1",
                assignedTo: techMarco.id,
                scheduledFor: now.addingTimeInterval(1800),
                dueAt: now.addingTimeInterval(3600 * 4),
                templateVersionID: tpl.id,
                createdAt: now.addingTimeInterval(-3600 * 12),
                updatedAt: now.addingTimeInterval(-3600 * 2)
            ),
            WorkOrder(
                id: "wo_102",
                number: "WO-4082",
                title: "Chiller condenser coil service",
                description: "Perform chemical coil wash, check refrigerant subcooling, and inspect fan motor amperage.",
                priority: .high,
                state: .inProgress,
                siteID: "site_a",
                assetID: "ast_2",
                assignedTo: techMarco.id,
                scheduledFor: now.addingTimeInterval(3600 * 2),
                dueAt: now.addingTimeInterval(3600 * 6),
                templateVersionID: tpl.id,
                createdAt: now.addingTimeInterval(-3600 * 20),
                updatedAt: now.addingTimeInterval(-1800)
            ),
            WorkOrder(
                id: "wo_103",
                number: "WO-4083",
                title: "Backup generator load bank test",
                description: "2-hour full load bank verification and transfer switch simulation.",
                priority: .medium,
                state: .blocked,
                siteID: "site_c",
                assetID: "ast_3",
                assignedTo: techElena.id,
                scheduledFor: now.addingTimeInterval(-3600),
                dueAt: now.addingTimeInterval(3600 * 3),
                templateVersionID: tpl.id,
                blockerReason: "Site Access Denied: Security badge desk closed until 14:00",
                createdAt: now.addingTimeInterval(-3600 * 24),
                updatedAt: now.addingTimeInterval(-2400)
            ),
            WorkOrder(
                id: "wo_104",
                number: "WO-4079",
                title: "Cold storage evaporator defrost calibration",
                description: "Verify defrost termination thermostat and drain pan heaters.",
                priority: .high,
                state: .pendingApproval,
                siteID: "site_b",
                assetID: "ast_1",
                assignedTo: techMarco.id,
                scheduledFor: now.addingTimeInterval(-3600 * 8),
                dueAt: now.addingTimeInterval(-3600 * 2),
                templateVersionID: tpl.id,
                createdAt: now.addingTimeInterval(-3600 * 36),
                updatedAt: now.addingTimeInterval(-3600)
            ),
            WorkOrder(
                id: "wo_105",
                number: "WO-4075",
                title: "Quarterly air handler belt replacement",
                description: "Replaced matched drive belts and aligned pulley sheaves.",
                priority: .low,
                state: .approved,
                siteID: "site_a",
                assetID: "ast_2",
                assignedTo: techElena.id,
                scheduledFor: now.addingTimeInterval(-86400),
                dueAt: now.addingTimeInterval(-3600 * 12),
                templateVersionID: tpl.id,
                createdAt: now.addingTimeInterval(-86400 * 2),
                updatedAt: now.addingTimeInterval(-3600 * 14)
            )
        ]

        try await persistence.performBackgroundTask { ctx in
            for u in allUsers {
                let cd = CDUser(context: ctx)
                cd.apply(u)
            }
            for s in sites {
                let cd = CDSite(context: ctx)
                cd.apply(s)
            }
            for a in assets {
                let cd = CDAsset(context: ctx)
                cd.apply(a)
            }
            for c in catalog {
                let cd = CDCatalogItem(context: ctx)
                cd.apply(c)
            }
            let cdTpl = CDInspectionTemplate(context: ctx)
            cdTpl.apply(tpl)

            for wo in workOrders {
                let cd = CDWorkOrder(context: ctx)
                cd.apply(wo)

                let evt = CDTimelineEvent(context: ctx)
                evt.apply(TimelineEvent(
                    id: ULIDGenerator.generate(date: wo.createdAt),
                    workOrderID: wo.id,
                    type: .stateChange,
                    actorID: dispatcherPriya.id,
                    at: wo.createdAt,
                    serverReceivedAt: wo.createdAt,
                    payloadJSON: "{\"from\":\"created\",\"to\":\"\(wo.state.rawValue)\"}"
                ))
            }

            let labor = CDLaborEntry(context: ctx)
            labor.apply(LaborEntry(id: "lab_104", workOrderID: "wo_104", startedAt: now.addingTimeInterval(-7200), endedAt: now.addingTimeInterval(-3600), minutes: 60, hourlyRate: 110, note: "Defrost sensor calibration & test cycle"))

            let part = CDPartEntry(context: ctx)
            part.apply(PartEntry(id: "prt_104", workOrderID: "wo_104", catalogItemID: "cat_3", itemName: "Discharge Pressure Transducer 0-500 PSI", sku: "SNS-904", quantity: 1, unitCost: 135.00))
        }
    }
}
