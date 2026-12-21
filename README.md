# Crewline — Offline-First Field Operations Platform for iOS

> *"Crewline is an offline-first field operations platform: technicians execute work orders and inspections with zero connectivity — photos, signatures, checklists, parts, labor — and everything reconciles to the back office through a deterministic, conflict-resolving sync engine built on Core Data, Swift 6 structured concurrency, and a custom outbox."*

Built with **Swift 6 strict concurrency**, **SwiftUI** (Universal iPhone + iPad), **MVVM + Clean Architecture**, **Core Data** (programmatic `NSPersistentContainer` + FIFO outbox), **URLSession** + `MockURLProtocol` demo backend, **Keychain** + Face ID lock, **MapKit**, **Swift Charts**, and **PDFKit** — with **zero third-party dependencies**.

---

## Architecture & Key Capabilities

- **Clean Architecture (`Domain/` · `Data/` · `Presentation/`)**: Pure Swift domain layer (`WorkOrder` 9-state machine, `SmartLogicEngine`, `ConflictResolver`, `ULIDGenerator`, UseCases) decoupled from Core Data, networking, and SwiftUI.
- **Deterministic Offline Sync Engine (`SyncEngine` actor)**:
  - Atomic Core Data outbox (`CDSyncOperation`) enqueued alongside every mutation.
  - Serial FIFO drain per `entityID`; concurrent across independent jobs via `TaskGroup` (capped at 4).
  - Pull → Push → Pull reconciliation, RFC-7807 `ProblemDetail` error mapping, and `409 Conflict` batch rejection handling (appends `.batchRejected` timeline event and re-queues singly).
- **Dynamic Inspection Engine (`SmartLogicEngine`)**: Supports `boolean`, `singleChoice`, `multiChoice`, `numeric`, `text`, `photo`, and `signature` items with live `show` / `hide` / `require` rules and pinned template versions.
- **Field Evidence & On-Device PDF Reports**: Compressed JPEG capture + 256×256 thumbnails, markup annotation overlay, privacy-redacted signature canvas, labor & catalog parts totals, and paginated PDF work order report generation.
- **Role-Based Access Control (RBAC)**: Adaptive iPhone `TabView` / iPad `NavigationSplitView` across Technician, Dispatcher (Kanban board + drag/sheet reassignment), Manager (Approvals + SLA Insights), and Admin (Template Builder).
- **Design System (`CrewColor`, `CrewFont`, `CrewLayout`)**: Complete 32-token light/dark color system, Dynamic Type `@ScaledMetric` typography, 4pt spacing grid, 5-elevation shadows, and WCAG 2.2 AA contrast.

---

## Running & Testing

1. Open `Crewline.xcodeproj` in Xcode 16+ (iOS 17+ Simulator or device) and run the `Crewline` scheme.
2. On the Sign In screen, tap any **Quick Persona Demo** card (`Technician`, `Dispatcher`, `Operations Manager`, or `Administrator`) to explore each RBAC workflow, or toggle **Simulate Offline Mode** in Settings to test offline execution → reconnect sync.
3. Run the headless Swift Package test suite from CLI:

```bash
swift test --disable-sandbox
```

---

## License

MIT License — see [LICENSE](LICENSE) for details.

