import MapKit
import SwiftUI

public struct JobDetailView: View {
    public enum DetailTab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case checklist = "Checklist"
        case evidence = "Evidence"
        case timeParts = "Time & Parts"
        public var id: String { rawValue }
    }

    @Environment(DIContainer.self) private var container
    @Environment(\.horizontalSizeClass) private var sizeClass

    let currentUser: User
    let workOrderID: String

    @State private var viewModel: JobDetailViewModel?
    @State private var selectedTab: DetailTab = .overview
    @State private var showBlockSheet = false
    @State private var showPhotoCapture = false
    @State private var showSignaturePad = false
    @State private var showTimeLogger = false
    @State private var showPartPicker = false

    public init(currentUser: User, workOrderID: String) {
        self.currentUser = currentUser
        self.workOrderID = workOrderID
    }

    public var body: some View {
        Group {
            if let vm = viewModel, let wo = vm.workOrder {
                detailContent(vm, workOrder: wo)
            } else if let err = viewModel?.errorMessage {
                CrewErrorBanner(title: "Error", message: err)
                    .padding()
            } else {
                ProgressView("Loading work order…")
            }
        }
        .background(CrewColor.background.ignoresSafeArea())
        .navigationTitle(viewModel?.workOrder?.number ?? "Work Order")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel?.generatePDFReport()
                    viewModel?.showReportPreview = true
                } label: {
                    Image(systemName: "doc.richtext")
                }
                .accessibilityLabel("Preview PDF report")
            }
        }
        .task {
            if viewModel == nil {
                let vm = JobDetailViewModel(container: container, user: currentUser, workOrderID: workOrderID)
                viewModel = vm
                await vm.load()
            } else {
                await viewModel?.load()
            }
        }
        .sheet(isPresented: $showBlockSheet) {
            if let vm = viewModel {
                BlockJobSheet { reason, note in
                    await vm.transition(to: .blocked, blockerReason: reason, blockerNote: note)
                }
            }
        }
        .fullScreenCover(isPresented: $showPhotoCapture) {
            if let vm = viewModel {
                PhotoCaptureView(workOrderID: woID(vm)) { attachment in
                    await vm.saveAttachment(attachment)
                }
            }
        }
        .fullScreenCover(isPresented: $showSignaturePad) {
            if let vm = viewModel {
                SignatureCanvasView(workOrderID: woID(vm)) { attachment in
                    await vm.saveAttachment(attachment)
                }
            }
        }
        .sheet(isPresented: $showTimeLogger) {
            if let vm = viewModel {
                TimeLoggerView { startedAt, minutes, note in
                    await vm.addLaborEntry(startedAt: startedAt, minutes: minutes, note: note)
                }
            }
        }
        .sheet(isPresented: $showPartPicker) {
            if let vm = viewModel {
                PartPickerView(catalogItems: vm.catalogItems) { item, qty in
                    await vm.addPartEntry(catalogItem: item, quantity: qty)
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel?.showReportPreview ?? false },
            set: { viewModel?.showReportPreview = $0 }
        )) {
            if let data = viewModel?.generatedPDFData, let wo = viewModel?.workOrder {
                ReportPreviewSheet(workOrderNumber: wo.number, pdfData: data)
            }
        }
    }

    private func woID(_ vm: JobDetailViewModel) -> String {
        vm.workOrder?.id ?? workOrderID
    }

    @ViewBuilder
    private func detailContent(_ vm: JobDetailViewModel, workOrder: WorkOrder) -> some View {
        VStack(spacing: 0) {
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: CrewLayout.insetM) {
                    ScrollView {
                        mainColumn(vm, workOrder: workOrder)
                            .padding(CrewLayout.insetM)
                    }
                    .frame(maxWidth: .infinity)

                    ScrollView {
                        TimelineSectionView(events: vm.timeline)
                            .padding(CrewLayout.insetM)
                    }
                    .frame(width: 340)
                    .background(CrewColor.surfaceHigh)
                }
            } else {
                ScrollView {
                    mainColumn(vm, workOrder: workOrder)
                        .padding(CrewLayout.insetM)
                }
            }

            if let actionTitle = workOrder.state.primaryActionTitle,
               currentUser.permissions.canExecuteOwnWorkOrders || currentUser.role == .admin {
                bottomActionBar(vm, workOrder: workOrder, actionTitle: actionTitle)
            }
        }
    }

    @ViewBuilder
    private func mainColumn(_ vm: JobDetailViewModel, workOrder: WorkOrder) -> some View {
        VStack(alignment: .leading, spacing: CrewLayout.insetM) {
            if let rejectionNote = workOrder.rejectionNote, !rejectionNote.isEmpty {
                CrewErrorBanner(
                    title: "Returned by Manager",
                    message: rejectionNote,
                    icon: "arrow.uturn.backward.circle.fill"
                )
            }

            if let blocker = workOrder.blockerReason, workOrder.state == .blocked {
                CrewErrorBanner(
                    title: "Blocked",
                    message: blocker,
                    icon: "hand.raised.fill",
                    isWarningOnly: true
                )
            }

            if let err = vm.errorMessage {
                CrewErrorBanner(title: "Action Required", message: err)
            }

            // Header Card
            CrewCard {
                VStack(alignment: .leading, spacing: CrewLayout.insetS) {
                    HStack {
                        Text(workOrder.number)
                            .crewTypography(.headline)
                            .foregroundStyle(CrewColor.primary)
                        Spacer()
                        CrewBadge(workOrder.priority.displayName, style: workOrder.priority == .urgent ? .accent : .warning)
                        CrewBadge(workOrder.state.displayName, style: workOrder.state == .approved ? .success : .primary)
                    }
                    Text(workOrder.title)
                        .crewTypography(.title1)
                        .foregroundStyle(CrewColor.textPrimary)
                    Text(workOrder.description)
                        .crewTypography(.body)
                        .foregroundStyle(CrewColor.textSecondary)
                }
            }

            Picker("Section", selection: $selectedTab) {
                ForEach(DetailTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            switch selectedTab {
            case .overview:
                overviewSection(vm, workOrder: workOrder)
            case .checklist:
                if let template = vm.template {
                    ChecklistView(
                        currentUser: currentUser,
                        workOrderID: workOrder.id,
                        template: template,
                        existingResponses: vm.responses,
                        onOpenPhotoCapture: { showPhotoCapture = true },
                        onOpenSignaturePad: { showSignaturePad = true },
                        onSaved: { Task { await vm.load() } }
                    )
                } else {
                    CrewEmptyState(icon: "checklist", title: "No inspection template", message: "Template not linked to this work order.")
                }
            case .evidence:
                EvidenceGalleryView(
                    attachments: vm.attachments,
                    onAddPhoto: { showPhotoCapture = true },
                    onAddSignature: { showSignaturePad = true },
                    onDelete: { id in Task { await vm.deleteAttachment(id: id) } }
                )
            case .timeParts:
                timeAndPartsSection(vm)
            }
        }
    }

    @ViewBuilder
    private func overviewSection(_ vm: JobDetailViewModel, workOrder: WorkOrder) -> some View {
        VStack(alignment: .leading, spacing: CrewLayout.insetM) {
            if let site = vm.site {
                SiteMapCard(site: site, asset: vm.asset)
            }
            if sizeClass != .regular {
                TimelineSectionView(events: vm.timeline)
            }
        }
    }

    @ViewBuilder
    private func timeAndPartsSection(_ vm: JobDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: CrewLayout.insetM) {
            CrewCard {
                VStack(alignment: .leading, spacing: CrewLayout.insetS) {
                    HStack {
                        Text("Totals Summary")
                            .crewTypography(.headline)
                            .foregroundStyle(CrewColor.textPrimary)
                        Spacer()
                        Text(String(format: "$%.2f", vm.totalLaborAndPartsCost))
                            .crewTypography(.title2)
                            .foregroundStyle(CrewColor.success)
                    }
                    Text("\(vm.laborMinutesTotal) min labor • \(vm.partEntries.count) parts logged")
                        .crewTypography(.footnote)
                        .foregroundStyle(CrewColor.textSecondary)

                    HStack(spacing: CrewLayout.insetS) {
                        Button("Log Time") { showTimeLogger = true }
                            .buttonStyle(CrewButtonStyle(.outline))
                        Button("Add Part") { showPartPicker = true }
                            .buttonStyle(CrewButtonStyle(.outline))
                    }
                }
            }

            if !vm.laborEntries.isEmpty {
                CrewCard {
                    VStack(alignment: .leading, spacing: CrewLayout.insetS) {
                        Text("Labor Entries")
                            .crewTypography(.headline)
                        ForEach(vm.laborEntries) { entry in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(entry.note.isEmpty ? "Field labor" : entry.note)
                                        .crewTypography(.subhead)
                                    Text("\(entry.minutes) min")
                                        .crewTypography(.caption1)
                                        .foregroundStyle(CrewColor.textSecondary)
                                }
                                Spacer()
                                Text(String(format: "$%.2f", entry.totalCost))
                                    .crewTypography(.subhead)
                                    .fontWeight(.semibold)
                            }
                            Divider()
                        }
                    }
                }
            }

            if !vm.partEntries.isEmpty {
                CrewCard {
                    VStack(alignment: .leading, spacing: CrewLayout.insetS) {
                        Text("Parts Used")
                            .crewTypography(.headline)
                        ForEach(vm.partEntries) { part in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(part.itemName)
                                        .crewTypography(.subhead)
                                    Text("\(part.sku) × \(String(format: "%.0f", part.quantity))")
                                        .crewTypography(.caption1)
                                        .foregroundStyle(CrewColor.textSecondary)
                                }
                                Spacer()
                                Text(String(format: "$%.2f", part.totalCost))
                                    .crewTypography(.subhead)
                                    .fontWeight(.semibold)
                            }
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func bottomActionBar(_ vm: JobDetailViewModel, workOrder: WorkOrder, actionTitle: String) -> some View {
        HStack(spacing: CrewLayout.insetS) {
            if workOrder.state.canTransition(to: .blocked) {
                Button("Block") { showBlockSheet = true }
                    .buttonStyle(CrewButtonStyle(.outline))
                    .frame(maxWidth: 110)
            }
            Button(actionTitle) {
                Task { await vm.performPrimaryTransition() }
            }
            .buttonStyle(CrewButtonStyle(.primary))
            .accessibilityIdentifier("primaryTransitionButton")
        }
        .padding(CrewLayout.insetM)
        .background(CrewColor.surfaceElevated)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(CrewColor.divider), alignment: .top)
    }
}

public struct SiteMapCard: View {
    let site: Site
    let asset: Asset?

    public var body: some View {
        CrewCard {
            VStack(alignment: .leading, spacing: CrewLayout.insetS) {
                Text(site.name)
                    .crewTypography(.headline)
                    .foregroundStyle(CrewColor.textPrimary)
                Text(site.address)
                    .crewTypography(.subhead)
                    .foregroundStyle(CrewColor.textSecondary)

                if let geo = site.geo {
                    let coord = CLLocationCoordinate2D(latitude: geo.latitude, longitude: geo.longitude)
                    Map(initialPosition: .region(MKCoordinateRegion(center: coord, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))) {
                        Marker(site.name, coordinate: coord)
                    }
                    .frame(height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusLg, style: .continuous))
                }

                HStack {
                    Label("\(site.contactName) • \(site.contactPhone)", systemImage: "phone")
                        .crewTypography(.footnote)
                        .foregroundStyle(CrewColor.textSecondary)
                    Spacer()
                }

                if let asset {
                    Divider()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Asset: \(asset.name)")
                            .crewTypography(.subhead)
                            .fontWeight(.semibold)
                        Text("Serial: \(asset.serial) • QR: \(asset.qrCode)")
                            .crewTypography(.caption1)
                            .foregroundStyle(CrewColor.textSecondary)
                    }
                }
            }
        }
    }
}

public struct TimelineSectionView: View {
    let events: [TimelineEvent]

    public var body: some View {
        CrewCard {
            VStack(alignment: .leading, spacing: CrewLayout.insetSM) {
                Text("Audit Timeline (\(events.count))")
                    .crewTypography(.headline)
                    .foregroundStyle(CrewColor.textPrimary)

                if events.isEmpty {
                    Text("No timeline events recorded yet.")
                        .crewTypography(.footnote)
                        .foregroundStyle(CrewColor.textSecondary)
                } else {
                    ForEach(events) { evt in
                        HStack(alignment: .top, spacing: CrewLayout.insetS) {
                            Image(systemName: icon(for: evt.type))
                                .foregroundStyle(CrewColor.primary)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(evt.type.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .crewTypography(.subhead)
                                    .fontWeight(.semibold)
                                Text(evt.payloadJSON)
                                    .crewTypography(.caption2)
                                    .foregroundStyle(CrewColor.textSecondary)
                                    .lineLimit(2)
                                Text(DateFormatter.localizedString(from: evt.serverReceivedAt ?? evt.at, dateStyle: .short, timeStyle: .short))
                                    .crewTypography(.caption2)
                                    .foregroundStyle(CrewColor.textTertiary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func icon(for type: TimelineEventType) -> String {
        switch type {
        case .stateChange: return "arrow.triangle.swap"
        case .note: return "note.text"
        case .attachment: return "camera.fill"
        case .labor: return "clock.fill"
        case .parts: return "wrench.and.screwdriver.fill"
        case .signature: return "signature"
        case .conflict, .batchRejected: return "exclamationmark.triangle.fill"
        case .reassigned: return "person.2.fill"
        }
    }
}

public struct BlockJobSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedReason: BlockerReason = .siteAccessDenied
    @State private var note = ""
    let onSubmit: (String, String) async -> Void

    public var body: some View {
        NavigationStack {
            Form {
                Section("Blocker Reason") {
                    Picker("Reason", selection: $selectedReason) {
                        ForEach(BlockerReason.allCases, id: \.self) { reason in
                            Text(reason.rawValue).tag(reason)
                        }
                    }
                    .pickerStyle(.inline)
                }
                Section("Details") {
                    TextField("Explain the blocker for dispatch…", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("Report Blocker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Block Job") {
                        Task {
                            await onSubmit(selectedReason.rawValue, note)
                            dismiss()
                        }
                    }
                    .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
