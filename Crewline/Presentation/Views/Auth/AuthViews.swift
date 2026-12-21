import SwiftUI

public struct LaunchView: View {
    public init() {}

    public var body: some View {
        ZStack {
            CrewColor.background.ignoresSafeArea()
            VStack(spacing: CrewLayout.insetM) {
                CrewlineLogoMark(width: 92)
                Text("Crewline")
                    .crewTypography(.display1)
                    .foregroundStyle(CrewColor.textPrimary)
                CrewLoadingIndicator(label: "Restoring field workspace…")
            }
        }
    }
}

public struct SignInView: View {
    @Bindable var sessionVM: AppSessionViewModel
    @State private var email = "marco@crewline.io"
    @State private var password = "password"

    public init(sessionVM: AppSessionViewModel) {
        self.sessionVM = sessionVM
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: CrewLayout.insetL) {
                VStack(spacing: CrewLayout.insetS) {
                    CrewlineLogoMark(width: 84)
                    Text("Crewline")
                        .crewTypography(.display1)
                        .foregroundStyle(CrewColor.textPrimary)
                    Text("Your field operations, clarified.")
                        .crewTypography(.subhead)
                        .foregroundStyle(CrewColor.textSecondary)
                }
                .padding(.top, CrewLayout.insetXL)

                CrewCard {
                    VStack(spacing: CrewLayout.insetM) {
                        CrewTextField(
                            title: "Work Email",
                            placeholder: "name@company.io",
                            text: $email
                        )
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)

                        CrewTextField(
                            title: "Password",
                            placeholder: "Enter password",
                            text: $password,
                            isSecure: true
                        )

                        if let err = sessionVM.errorMessage {
                            CrewErrorBanner(title: "Sign in failed", message: err)
                        }

                        Button("Sign In") {
                            Task { await sessionVM.signIn(email: email, password: password) }
                        }
                        .buttonStyle(CrewButtonStyle(.primary))
                        .accessibilityIdentifier("signInButton")
                    }
                }

                VStack(alignment: .leading, spacing: CrewLayout.insetSM) {
                    Text("Quick Persona Demo (RBAC)")
                        .crewTypography(.footnote)
                        .foregroundStyle(CrewColor.textSecondary)
                        .padding(.horizontal, CrewLayout.insetXS)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: CrewLayout.insetS)], spacing: CrewLayout.insetS) {
                        ForEach(UserRole.allCases, id: \.rawValue) { role in
                            Button {
                                Task { await sessionVM.signInDemo(role: role) }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(role.displayName)
                                        .crewTypography(.subhead)
                                        .fontWeight(.semibold)
                                    Text(demoSubtitle(for: role))
                                        .crewTypography(.caption2)
                                        .foregroundStyle(CrewColor.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(CrewLayout.insetSM)
                                .background(CrewColor.surface)
                                .clipShape(RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: CrewLayout.cornerRadiusMd, style: .continuous)
                                        .stroke(CrewColor.divider, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("demoRole_\(role.rawValue)")
                        }
                    }
                }
            }
            .padding(CrewLayout.insetL)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity)
        }
        .background(CrewColor.background.ignoresSafeArea())
    }

    private func demoSubtitle(for role: UserRole) -> String {
        switch role {
        case .technician: return "Marco · Execute jobs"
        case .dispatcher: return "Priya · Dispatch board"
        case .manager: return "Dana · Approvals & SLA"
        case .admin: return "Alex · Templates & RBAC"
        }
    }
}

public struct BiometricLockView: View {
    let user: User
    let onUnlock: () async -> Void
    let onSignOut: () async -> Void

    public var body: some View {
        ZStack {
            CrewColor.background.opacity(0.98).ignoresSafeArea()
            VStack(spacing: CrewLayout.insetL) {
                Image(systemName: "faceid")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(CrewColor.primary)
                Text("Session Locked")
                    .crewTypography(.title1)
                    .foregroundStyle(CrewColor.textPrimary)
                Text("Signed in as \(user.name). Unlock with Face ID or passcode to resume.")
                    .crewTypography(.subhead)
                    .foregroundStyle(CrewColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, CrewLayout.insetL)

                Button("Unlock Session") {
                    Task { await onUnlock() }
                }
                .buttonStyle(CrewButtonStyle(.primary))
                .frame(maxWidth: 260)

                Button("Sign Out") {
                    Task { await onSignOut() }
                }
                .buttonStyle(CrewButtonStyle(.text))
            }
            .padding(CrewLayout.insetL)
        }
    }
}
