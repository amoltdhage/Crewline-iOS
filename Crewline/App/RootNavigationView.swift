import SwiftUI

public enum CrewTab: String, CaseIterable, Identifiable {
    case today
    case board
    case approvals
    case admin
    case insights

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: return "Today"
        case .board: return "Board"
        case .approvals: return "Approvals"
        case .admin: return "Admin"
        case .insights: return "Insights"
        }
    }

    public var icon: String {
        switch self {
        case .today: return "doc.on.clipboard"
        case .board: return "square.grid.2x2"
        case .approvals: return "hourglass"
        case .admin: return "gear"
        case .insights: return "chart.bar"
        }
    }
}

/// Role-adaptive navigation shell: TabView on iPhone (compact), NavigationSplitView on iPad (regular).
public struct RootNavigationView: View {
    @Environment(DIContainer.self) private var container
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Bindable var sessionVM: AppSessionViewModel
    let currentUser: User
    @Binding var deepLinkedJobID: String?

    @SceneStorage("crewline.selectedTab") private var selectedTabRaw: String = CrewTab.today.rawValue
    @State private var showSettings = false
    @State private var showSearch = false

    private var availableTabs: [CrewTab] {
        let perms = currentUser.permissions
        var tabs: [CrewTab] = [.today]
        if perms.canAssignOrReassign { tabs.append(.board) }
        if perms.canApproveWorkOrders { tabs.append(.approvals) }
        if perms.canManageTemplatesAndAssets { tabs.append(.admin) }
        tabs.append(.insights)
        return tabs
    }

    private var selectedTab: Binding<CrewTab> {
        Binding(
            get: {
                let parsed = CrewTab(rawValue: selectedTabRaw) ?? .today
                return availableTabs.contains(parsed) ? parsed : .today
            },
            set: { selectedTabRaw = $0.rawValue }
        )
    }

    public var body: some View {
        Group {
            if sizeClass == .regular {
                NavigationSplitView {
                    List(availableTabs, selection: Binding<CrewTab?>(
                        get: { selectedTab.wrappedValue },
                        set: { if let val = $0 { selectedTab.wrappedValue = val } }
                    )) { tab in
                        Label(tab.title, systemImage: tab.icon)
                            .tag(tab)
                    }
                    .navigationTitle("Crewline")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            syncStatusPill
                        }
                    }
                } detail: {
                    tabContent(selectedTab.wrappedValue)
                }
            } else {
                TabView(selection: selectedTab) {
                    ForEach(availableTabs) { tab in
                        NavigationStack {
                            tabContent(tab)
                        }
                        .tabItem {
                            Label(tab.title, systemImage: tab.icon)
                        }
                        .tag(tab)
                    }
                }
                .tint(CrewColor.primary)
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView(sessionVM: sessionVM, currentUser: currentUser)
            }
        }
        .sheet(isPresented: $showSearch) {
            NavigationStack {
                GlobalSearchView(currentUser: currentUser)
            }
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: CrewTab) -> some View {
        switch tab {
        case .today:
            TodayView(
                currentUser: currentUser,
                sessionVM: sessionVM,
                deepLinkedJobID: $deepLinkedJobID,
                onOpenSearch: { showSearch = true },
                onOpenSettings: { showSettings = true }
            )
        case .board:
            DispatchBoardView(currentUser: currentUser, onOpenSettings: { showSettings = true })
        case .approvals:
            ApprovalsView(currentUser: currentUser, onOpenSettings: { showSettings = true })
        case .admin:
            AdminView(currentUser: currentUser, onOpenSettings: { showSettings = true })
        case .insights:
            InsightsView(currentUser: currentUser, onOpenSettings: { showSettings = true })
        }
    }

    private var syncStatusPill: some View {
        CrewProgressPill(
            text: sessionVM.syncStatus.pillText,
            isSyncing: sessionVM.syncStatus.isSyncing,
            isOffline: sessionVM.syncStatus.isOffline,
            pendingCount: sessionVM.syncStatus.pendingCount
        )
    }
}
