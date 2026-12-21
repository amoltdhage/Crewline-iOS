import SwiftUI

/// Root view applying `DIDependencyModifier`, restoring state, handling deep links
/// (`crewline://job/{id}`), biometric re-lock after 5 minutes, and foreground sync drains.
public struct AppEntry: View {
    private let container: DIContainer
    @State private var sessionVM: AppSessionViewModel?
    @State private var deepLinkedJobID: String?
    @Environment(\.scenePhase) private var scenePhase

    public init(container: DIContainer = .shared) {
        self.container = container
    }

    public var body: some View {
        Group {
            if let sessionVM {
                RootGateView(sessionVM: sessionVM, deepLinkedJobID: $deepLinkedJobID)
            } else {
                LaunchView()
            }
        }
        .onSyncOperationEnqueued()
        .modifier(DIDependencyModifier(container: container))
        .task {
            try? await DemoDataSeeder.seedIfEmpty(persistence: container.persistence)
            let vm = AppSessionViewModel(container: container)
            await vm.bootstrap()
            sessionVM = vm
        }
        .onOpenURL { url in
            if url.scheme == "crewline", url.host == "job",
               let jobID = url.pathComponents.dropFirst().first {
                deepLinkedJobID = jobID
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard let sessionVM else { return }
            if newPhase == .background {
                Task {
                    await container.authService.recordBackgroundTimestamp(at: Date())
                    await container.syncEngine.drain()
                }
            } else if newPhase == .active {
                Task {
                    await sessionVM.checkBiometricOnForeground()
                    await container.syncEngine.drain()
                }
            }
        }
    }
}

private struct RootGateView: View {
    @Bindable var sessionVM: AppSessionViewModel
    @Binding var deepLinkedJobID: String?

    var body: some View {
        Group {
            if sessionVM.isBootstrapping {
                LaunchView()
            } else if let user = sessionVM.currentUser {
                ZStack {
                    RootNavigationView(sessionVM: sessionVM, currentUser: user, deepLinkedJobID: $deepLinkedJobID)
                    if sessionVM.isLocked {
                        BiometricLockView(user: user) {
                            await sessionVM.unlockWithBiometrics()
                        } onSignOut: {
                            await sessionVM.signOut()
                        }
                        .transition(.opacity)
                    }
                }
            } else {
                SignInView(sessionVM: sessionVM)
            }
        }
    }
}
