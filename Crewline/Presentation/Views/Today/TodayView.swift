import SwiftUI

public struct TodayView: View {
    @Environment(DIContainer.self) private var container
    @Environment(\.horizontalSizeClass) private var sizeClass

    let currentUser: User
    @Bindable var sessionVM: AppSessionViewModel
    @Binding var deepLinkedJobID: String?
    let onOpenSearch: () -> Void
    let onOpenSettings: () -> Void

    @State private var viewModel: TodayViewModel?
    @State private var selectedJobID: String?

    public init(
        currentUser: User,
        sessionVM: AppSessionViewModel,
        deepLinkedJobID: Binding<String?>,
        onOpenSearch: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.currentUser = currentUser
        self.sessionVM = sessionVM
        self._deepLinkedJobID = deepLinkedJobID
        self.onOpenSearch = onOpenSearch
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        Group {
            if let vm = viewModel {
                content(vm)
            } else {
                ScrollView {
                    VStack(spacing: CrewLayout.insetSM) {
                        CrewSkeleton(height: 96)
                        CrewSkeleton(height: 96)
                        CrewSkeleton(height: 96)
                    }
                    .padding(CrewLayout.insetM)
                }
            }
        }
        .background(CrewColor.background.ignoresSafeArea())
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(sizeClass == .regular ? .inline : .large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: onOpenSearch) {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Global search")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { await sessionVM.triggerManualSync() }
                } label: {
                    CrewProgressPill(
                        text: sessionVM.syncStatus.pillText,
                        isSyncing: sessionVM.syncStatus.isSyncing,
                        isOffline: sessionVM.syncStatus.isOffline,
                        pendingCount: sessionVM.syncStatus.pendingCount
                    )
                }
                .buttonStyle(.plain)

                if currentUser.role == .admin || currentUser.role == .dispatcher {
                    Button {
                        Task { await viewModel?.createDemoJob() }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add demo work order")
                }

                Button(action: onOpenSettings) {
                    Image(systemName: "person.crop.circle")
                }
                .accessibilityLabel("Profile and settings")
            }
        }
        .navigationDestination(item: $selectedJobID) { jobID in
            JobDetailView(currentUser: currentUser, workOrderID: jobID)
        }
        .task {
            if viewModel == nil {
                let vm = TodayViewModel(container: container, user: currentUser)
                viewModel = vm
                await vm.load()
            } else {
                await viewModel?.load()
            }
        }
        .onChange(of: deepLinkedJobID) { _, newValue in
            if let newValue {
                selectedJobID = newValue
                deepLinkedJobID = nil
            }
        }
    }

    @ViewBuilder
    private func content(_ vm: TodayViewModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CrewLayout.insetM) {
                headerBanner(vm)

                if sessionVM.isOfflineSimulated {
                    CrewErrorBanner(
                        title: "Offline Mode Active",
                        message: "Changes, photos, and signatures save locally and drain automatically on reconnect.",
                        icon: "wifi.slash",
                        isWarningOnly: true
                    )
                }

                if let err = vm.errorMessage {
                    CrewErrorBanner(title: "Could not load work orders", message: err, retryTitle: "Retry") {
                        Task { await vm.load() }
                    }
                }

                Picker("Schedule Filter", selection: Bindable(vm).segment) {
                    ForEach(TodayViewModel.Segment.allCases) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Filter work orders by schedule")

                if vm.isLoading && vm.jobs.isEmpty {
                    VStack(spacing: CrewLayout.insetSM) {
                        CrewSkeleton(height: 104)
                        CrewSkeleton(height: 104)
                    }
                } else if vm.filteredJobs.isEmpty {
                    CrewEmptyState(
                        icon: "clipboard",
                        title: "No jobs in \(vm.segment.rawValue)",
                        message: currentUser.role == .admin
                            ? "Tap + to add a demo work order or switch filters."
                            : "Your queue is clear. Pull down to refresh or check Upcoming.",
                        actionTitle: currentUser.role == .admin ? "Add Demo Job" : nil,
                        action: currentUser.role == .admin ? { Task { await vm.createDemoJob() } } : nil
                    )
                    .padding(.top, CrewLayout.insetL)
                } else {
                    let columns = sizeClass == .regular
                        ? [GridItem(.adaptive(minimum: 320), spacing: CrewLayout.insetM)]
                        : [GridItem(.flexible())]
                    LazyVGrid(columns: columns, spacing: CrewLayout.insetSM) {
                        ForEach(vm.filteredJobs) { job in
                            Button {
                                selectedJobID = job.id
                            } label: {
                                JobCardView(job: job, site: vm.sitesByID[job.siteID])
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("jobCard_\(job.number)")
                        }
                    }
                }
            }
            .padding(CrewLayout.insetM)
        }
        .refreshable {
            await sessionVM.triggerManualSync()
            await vm.load()
        }
    }

    private func headerBanner(_ vm: TodayViewModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Hello, \(currentUser.name)")
                .crewTypography(.headline)
                .foregroundStyle(CrewColor.textPrimary)
            Text("\(DateFormatter.localizedString(from: Date(), dateStyle: .full, timeStyle: .none)) • \(vm.filteredJobs.count) \(vm.filteredJobs.count == 1 ? "job" : "jobs")")
                .crewTypography(.footnote)
                .foregroundStyle(CrewColor.textSecondary)
        }
    }
}

public struct JobCardView: View {
    let job: WorkOrder
    let site: Site?

    public init(job: WorkOrder, site: Site?) {
        self.job = job
        self.site = site
    }

    public var body: some View {
        CrewCard {
            VStack(alignment: .leading, spacing: CrewLayout.insetS) {
                HStack(alignment: .center) {
                    Text(job.number)
                        .crewTypography(.caption1)
                        .fontWeight(.semibold)
                        .foregroundStyle(CrewColor.primary)
                    Spacer()
                    CrewBadge(job.priority.displayName, style: priorityStyle(job.priority))
                    CrewBadge(job.state.displayName, style: stateStyle(job.state))
                }

                Text(job.title)
                    .crewTypography(.headline)
                    .foregroundStyle(CrewColor.textPrimary)
                    .multilineTextAlignment(.leading)

                if let site {
                    Label(site.name, systemImage: "mappin.and.ellipse")
                        .crewTypography(.subhead)
                        .foregroundStyle(CrewColor.textSecondary)
                        .lineLimit(1)
                }

                HStack {
                    Label(DateFormatter.localizedString(from: job.scheduledFor, dateStyle: .none, timeStyle: .short), systemImage: "clock")
                        .crewTypography(.caption1)
                        .foregroundStyle(job.isOverdue ? CrewColor.error : CrewColor.textTertiary)
                    Spacer()
                    if job.localDirty {
                        Label("Pending sync", systemImage: "arrow.triangle.2.circlepath")
                            .crewTypography(.caption2)
                            .foregroundStyle(CrewColor.primary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(job.accessibilityLabel)
    }

    private func priorityStyle(_ priority: WorkOrderPriority) -> CrewBadgeStyle {
        switch priority {
        case .urgent: return .accent
        case .high: return .warning
        case .medium: return .primary
        case .low: return .neutral
        }
    }

    private func stateStyle(_ state: WorkOrderState) -> CrewBadgeStyle {
        switch state {
        case .assigned, .enRoute, .onSite: return .primary
        case .inProgress: return .secondary
        case .blocked, .rejected: return .accent
        case .complete, .approved: return .success
        case .pendingApproval: return .warning
        }
    }
}
