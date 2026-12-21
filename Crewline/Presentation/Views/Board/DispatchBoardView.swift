import SwiftUI

public struct DispatchBoardView: View {
    @Environment(DIContainer.self) private var container
    @Environment(\.horizontalSizeClass) private var sizeClass

    let currentUser: User
    let onOpenSettings: () -> Void

    @State private var viewModel: DispatchBoardViewModel?
    @State private var reassignTargetOrder: WorkOrder?

    public init(currentUser: User, onOpenSettings: @escaping () -> Void) {
        self.currentUser = currentUser
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        Group {
            if let vm = viewModel {
                boardContent(vm)
            } else {
                ProgressView("Loading dispatch board…")
            }
        }
        .background(CrewColor.background.ignoresSafeArea())
        .navigationTitle("Dispatch Board")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) {
                    Image(systemName: "person.crop.circle")
                }
            }
        }
        .task {
            if viewModel == nil {
                let vm = DispatchBoardViewModel(container: container, user: currentUser)
                viewModel = vm
                await vm.load()
            } else {
                await viewModel?.load()
            }
        }
        .confirmationDialog(
            "Reassign \(reassignTargetOrder?.number ?? "Work Order")",
            isPresented: Binding(get: { reassignTargetOrder != nil }, set: { if !$0 { reassignTargetOrder = nil } }),
            titleVisibility: .visible
        ) {
            if let vm = viewModel, let order = reassignTargetOrder {
                ForEach(vm.technicians) { tech in
                    Button("Assign to \(tech.name)") {
                        Task { await vm.reassign(workOrderID: order.id, to: tech.id) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func boardContent(_ vm: DispatchBoardViewModel) -> some View {
        VStack(spacing: 0) {
            filterBar(vm)
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: CrewLayout.insetM) {
                    technicianDropSidebar(vm)
                        .frame(width: 240)
                    ScrollView(.horizontal, showsIndicators: true) {
                        HStack(alignment: .top, spacing: CrewLayout.insetM) {
                            ForEach(vm.columns, id: \.rawValue) { column in
                                kanbanColumn(vm, state: column)
                                    .frame(width: 290)
                            }
                        }
                        .padding(CrewLayout.insetM)
                    }
                }
            } else {
                ScrollView {
                    VStack(spacing: CrewLayout.insetM) {
                        ForEach(vm.columns, id: \.rawValue) { column in
                            kanbanColumn(vm, state: column)
                        }
                    }
                    .padding(CrewLayout.insetM)
                }
            }
        }
        .refreshable { await vm.load() }
    }

    private func filterBar(_ vm: DispatchBoardViewModel) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: CrewLayout.insetS) {
                CrewChip("All Sites", isSelected: vm.selectedSiteID == nil) {
                    vm.selectedSiteID = nil
                }
                ForEach(vm.sites) { site in
                    CrewChip(site.name, isSelected: vm.selectedSiteID == site.id) {
                        vm.selectedSiteID = (vm.selectedSiteID == site.id) ? nil : site.id
                    }
                }
            }
            .padding(.horizontal, CrewLayout.insetM)
            .padding(.vertical, CrewLayout.insetS)
        }
        .background(CrewColor.surface)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(CrewColor.divider), alignment: .bottom)
    }

    private func technicianDropSidebar(_ vm: DispatchBoardViewModel) -> some View {
        List {
            Section("Drag Job Here to Reassign") {
                ForEach(vm.technicians) { tech in
                    HStack {
                        Image(systemName: "person.fill")
                            .foregroundStyle(CrewColor.primary)
                        Text(tech.name)
                            .crewTypography(.subhead)
                    }
                    .padding(.vertical, 6)
                    .dropDestination(for: String.self) { items, _ in
                        guard let jobID = items.first else { return false }
                        Task { await vm.reassign(workOrderID: jobID, to: tech.id) }
                        return true
                    }
                }
            }
        }
    }

    private func kanbanColumn(_ vm: DispatchBoardViewModel, state: WorkOrderState) -> some View {
        let jobs = vm.jobs(for: state)
        return VStack(alignment: .leading, spacing: CrewLayout.insetS) {
            HStack {
                Text(state.displayName)
                    .crewTypography(.headline)
                    .foregroundStyle(CrewColor.textPrimary)
                Spacer()
                CrewBadge("\(jobs.count)", style: state == .blocked ? .accent : .neutral)
            }
            .padding(CrewLayout.insetSM)
            .background(CrewColor.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd))

            if jobs.isEmpty {
                CrewEmptyState(icon: "tray", title: "No \(state.displayName)", message: "Adjust filters or drag jobs.")
                    .background(CrewColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd))
            } else {
                ForEach(jobs) { job in
                    let site = vm.sites.first { $0.id == job.siteID }
                    NavigationLink {
                        JobDetailView(currentUser: currentUser, workOrderID: job.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            JobCardView(job: job, site: site)
                            HStack {
                                let owner = vm.users.first { $0.id == job.assignedTo }?.name ?? "Unassigned"
                                Text("Tech: \(owner)")
                                    .crewTypography(.caption1)
                                    .foregroundStyle(CrewColor.textSecondary)
                                Spacer()
                                Button("Reassign") {
                                    reassignTargetOrder = job
                                }
                                .buttonStyle(CrewButtonStyle(.small))
                            }
                            .padding(.horizontal, CrewLayout.insetS)
                        }
                    }
                    .buttonStyle(.plain)
                    .draggable(job.id)
                }
            }
        }
    }
}
