import SwiftUI

public struct ApprovalsView: View {
    @Environment(DIContainer.self) private var container
    let currentUser: User
    let onOpenSettings: () -> Void

    @State private var viewModel: ApprovalsViewModel?
    @State private var rejectingOrder: WorkOrder?
    @State private var rejectionNote = ""

    public init(currentUser: User, onOpenSettings: @escaping () -> Void) {
        self.currentUser = currentUser
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        Group {
            if let vm = viewModel {
                content(vm)
            } else {
                ProgressView("Loading approvals queue…")
            }
        }
        .background(CrewColor.background.ignoresSafeArea())
        .navigationTitle("Approvals")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) { Image(systemName: "person.crop.circle") }
            }
        }
        .task {
            if viewModel == nil {
                let vm = ApprovalsViewModel(container: container, user: currentUser)
                viewModel = vm
                await vm.load()
            } else {
                await viewModel?.load()
            }
        }
        .sheet(item: $rejectingOrder) { order in
            NavigationStack {
                Form {
                    Section("Mandatory Rejection Note") {
                        TextField("Explain what the technician needs to rework…", text: $rejectionNote, axis: .vertical)
                            .lineLimit(3...6)
                    }
                }
                .navigationTitle("Reject \(order.number)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { rejectingOrder = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Return Job") {
                            Task {
                                await viewModel?.decide(workOrderID: order.id, decision: .rejected, note: rejectionNote)
                                rejectionNote = ""
                                rejectingOrder = nil
                            }
                        }
                        .disabled(rejectionNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ vm: ApprovalsViewModel) -> some View {
        ScrollView {
            VStack(spacing: CrewLayout.insetM) {
                if let err = vm.errorMessage {
                    CrewErrorBanner(title: "Approval Error", message: err)
                }

                if vm.pendingOrders.isEmpty {
                    CrewEmptyState(
                        icon: "checkmark.seal",
                        title: "Approvals queue is clear",
                        message: "Completed jobs awaiting manager sign-off will appear here."
                    )
                    .padding(.top, CrewLayout.insetXL)
                } else {
                    ForEach(vm.pendingOrders) { order in
                        CrewCard {
                            VStack(alignment: .leading, spacing: CrewLayout.insetSM) {
                                HStack {
                                    Text(order.number)
                                        .crewTypography(.caption1)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(CrewColor.primary)
                                    Spacer()
                                    CrewBadge(order.state.displayName, style: .warning)
                                }
                                Text(order.title)
                                    .crewTypography(.headline)
                                    .foregroundStyle(CrewColor.textPrimary)

                                if let site = vm.sitesByID[order.siteID] {
                                    Text(site.name)
                                        .crewTypography(.subhead)
                                        .foregroundStyle(CrewColor.textSecondary)
                                }

                                let count = vm.attachmentsByOrder[order.id]?.count ?? 0
                                Text("\(count) evidence attachment\(count == 1 ? "" : "s") captured")
                                    .crewTypography(.caption1)
                                    .foregroundStyle(CrewColor.textSecondary)

                                HStack(spacing: CrewLayout.insetS) {
                                    Button("Reject + Note") {
                                        rejectingOrder = order
                                    }
                                    .buttonStyle(CrewButtonStyle(.danger))

                                    Button("Approve") {
                                        Task { await vm.decide(workOrderID: order.id, decision: .approved, note: "Approved via mobile review") }
                                    }
                                    .buttonStyle(CrewButtonStyle(.success))
                                }
                            }
                        }
                    }
                }
            }
            .padding(CrewLayout.insetM)
        }
        .refreshable { await vm.load() }
    }
}
