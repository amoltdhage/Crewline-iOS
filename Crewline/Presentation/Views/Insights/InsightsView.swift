import Charts
import SwiftUI

public struct InsightsView: View {
    @Environment(DIContainer.self) private var container
    let currentUser: User
    let onOpenSettings: () -> Void

    @State private var viewModel: InsightsViewModel?

    public init(currentUser: User, onOpenSettings: @escaping () -> Void) {
        self.currentUser = currentUser
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CrewLayout.insetM) {
                if let summary = viewModel?.summary {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: CrewLayout.insetSM)], spacing: CrewLayout.insetSM) {
                        kpiCard(title: "Completed", value: "\(summary.completedCount)/\(summary.totalWorkOrders)", tint: CrewColor.primary)
                        kpiCard(title: "SLA Compliance", value: "\(Int(summary.slaComplianceRate * 100))%", tint: CrewColor.success)
                        kpiCard(title: "Blocked Jobs", value: "\(summary.blockedCount)", tint: CrewColor.accent)
                        kpiCard(title: "Pending Sync", value: "\(viewModel?.pendingOutboxCount ?? 0)", tint: CrewColor.primaryVariant)
                    }

                    CrewCard {
                        VStack(alignment: .leading, spacing: CrewLayout.insetSM) {
                            Text("Weekly Work Order Completions")
                                .crewTypography(.headline)
                                .foregroundStyle(CrewColor.textPrimary)

                            Chart(summary.weeklyCompletions) { item in
                                BarMark(
                                    x: .value("Day", item.dayLabel),
                                    y: .value("Completed", item.completed)
                                )
                                .foregroundStyle(CrewColor.primary)
                                .cornerRadius(4)

                                RuleMark(y: .value("SLA Target", item.slaTarget))
                                    .foregroundStyle(CrewColor.secondary)
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4]))
                            }
                            .frame(height: 220)
                            .accessibilityLabel("Weekly completion bar chart")
                        }
                    }

                    CrewCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Sync Engine Health")
                                    .crewTypography(.headline)
                                Text("Avg closure time: \(summary.avgCompletionMinutes) min • Core Data Outbox FIFO")
                                    .crewTypography(.footnote)
                                    .foregroundStyle(CrewColor.textSecondary)
                            }
                            Spacer()
                            CrewBadge("Healthy", style: .success)
                        }
                    }
                } else {
                    CrewSkeleton(height: 120)
                    CrewSkeleton(height: 220)
                }
            }
            .padding(CrewLayout.insetM)
        }
        .background(CrewColor.background.ignoresSafeArea())
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) { Image(systemName: "person.crop.circle") }
            }
        }
        .task {
            if viewModel == nil {
                let vm = InsightsViewModel(container: container, user: currentUser)
                viewModel = vm
                await vm.load()
            } else {
                await viewModel?.load()
            }
        }
    }

    private func kpiCard(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .crewTypography(.caption1)
                .foregroundStyle(Color.white.opacity(0.85))
            Text(value)
                .crewTypography(.display2)
                .foregroundStyle(Color.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(CrewLayout.insetM)
        .background(tint)
        .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous))
        .crewShadow(.level2)
        .accessibilityElement(children: .combine)
    }
}

public struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var sessionVM: AppSessionViewModel
    let currentUser: User

    public init(sessionVM: AppSessionViewModel, currentUser: User) {
        self.sessionVM = sessionVM
        self.currentUser = currentUser
    }

    public var body: some View {
        Form {
            Section("Field Account") {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(currentUser.name).crewTypography(.headline)
                        Text(currentUser.email).crewTypography(.footnote).foregroundStyle(CrewColor.textSecondary)
                    }
                    Spacer()
                    CrewBadge(currentUser.role.displayName, style: .primary)
                }
            }

            Section("Sync & Offline Diagnostics") {
                HStack {
                    Text("Sync Status")
                    Spacer()
                    Text(sessionVM.syncStatus.pillText)
                        .foregroundStyle(CrewColor.textSecondary)
                }

                #if DEBUG
                Toggle("Simulate Offline Mode", isOn: Binding(
                    get: { sessionVM.isOfflineSimulated },
                    set: { val in
                        Task { await sessionVM.toggleOfflineSimulation(val) }
                    }
                ))
                #endif

                Button("Drain Outbox Now") {
                    Task { await sessionVM.triggerManualSync() }
                }
            }

            Section("Switch Demo Persona") {
                ForEach(UserRole.allCases, id: \.rawValue) { role in
                    Button("Switch to \(role.displayName)") {
                        Task {
                            await sessionVM.signInDemo(role: role)
                            dismiss()
                        }
                    }
                }
            }

            Section {
                Button("Sign Out", role: .destructive) {
                    Task {
                        await sessionVM.signOut()
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}

public struct GlobalSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DIContainer.self) private var container
    let currentUser: User

    @State private var query = ""
    @State private var workOrders: [WorkOrder] = []
    @State private var sites: [Site] = []
    @State private var assets: [Asset] = []

    public init(currentUser: User) {
        self.currentUser = currentUser
    }

    public var body: some View {
        List {
            if !workOrders.isEmpty {
                Section("Work Orders") {
                    ForEach(workOrders) { wo in
                        NavigationLink("\(wo.number) — \(wo.title)") {
                            JobDetailView(currentUser: currentUser, workOrderID: wo.id)
                        }
                    }
                }
            }
            if !sites.isEmpty {
                Section("Sites") {
                    ForEach(sites) { site in
                        VStack(alignment: .leading) {
                            Text(site.name).crewTypography(.subhead)
                            Text(site.address).crewTypography(.caption1).foregroundStyle(CrewColor.textSecondary)
                        }
                    }
                }
            }
            if !assets.isEmpty {
                Section("Assets") {
                    ForEach(assets) { asset in
                        VStack(alignment: .leading) {
                            Text(asset.name).crewTypography(.subhead)
                            Text("Serial: \(asset.serial) • QR: \(asset.qrCode)")
                                .crewTypography(.caption1)
                                .foregroundStyle(CrewColor.textSecondary)
                        }
                    }
                }
            }
            if query.isEmpty {
                Text("Search offline across work orders, sites, and asset QR/serial numbers.")
                    .crewTypography(.footnote)
                    .foregroundStyle(CrewColor.textSecondary)
            }
        }
        .searchable(text: $query, prompt: "Search jobs, sites, assets…")
        .onChange(of: query) { _, newValue in
            Task {
                let res = try? await container.workOrderRepo.search(query: newValue)
                workOrders = res?.workOrders ?? []
                sites = res?.sites ?? []
                assets = res?.assets ?? []
            }
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}
