import SwiftUI

/// Asks for the parental PIN; `onUnlock` runs once it is accepted.
struct ParentalPINPrompt: View {
    @Environment(SessionManager.self) private var sessionManager

    var message = String(localized: "parental.pin.enter.message")
    let onUnlock: () -> Void
    let onCancel: () -> Void

    @State private var isRecovering = false

    var body: some View {
        PINPrompt(
            title: String(localized: "parental.pin.enter.title"),
            message: message,
            purpose: .check(check),
            onCancel: onCancel,
        ) {
            Button("parental.pin.forgot") { isRecovering = true }
                .actionButtonStyle(.secondary)
        }
        .taskPresentation(isPresented: $isRecovering, style: .fullScreen) {
            ParentalPINRecoveryView {
                isRecovering = false
                onUnlock()
            } onCancel: {
                isRecovering = false
            }
        }
    }

    private func check(_ pin: String) -> String? {
        switch sessionManager.parentalPINStore.verify(pin) {
        case .accepted:
            onUnlock()
            return nil
        case .rejected:
            return String(localized: "profiles.pin.wrong")
        case let .locked(until):
            let time = until.formatted(date: .omitted, time: .shortened)
            return String(localized: "parental.pin.locked \(time)")
        }
    }
}

/// Defines the parental PIN, typed twice.
struct ParentalPINDefinitionView: View {
    @Environment(SessionManager.self) private var sessionManager

    let onDefined: () -> Void
    let onCancel: () -> Void

    var body: some View {
        PINPrompt(
            title: String(localized: "parental.pin.create.title"),
            message: String(localized: "parental.pin.create.message"),
            purpose: .define(save),
            onCancel: onCancel,
        )
    }

    private func save(_ pin: String) -> String? {
        do {
            try sessionManager.parentalPINStore.setPIN(pin)
            onDefined()
            return nil
        } catch {
            ErrorReporter.capture(error)
            return String(localized: "parental.pin.saveFailed")
        }
    }
}

/// Changes the parental PIN after checking the current one.
struct ParentalPINChangeView: View {
    let onFinished: () -> Void

    @State private var isVerified = false

    var body: some View {
        if isVerified {
            ParentalPINDefinitionView(onDefined: onFinished, onCancel: onFinished)
        } else {
            ParentalPINPrompt(onUnlock: { isVerified = true }, onCancel: onFinished)
        }
    }
}

/// Asks for the parental PIN, or has it defined first when there is none yet. Once a child profile exists, a missing
/// PIN (a Keychain lost in a restore) can only be replaced through account recovery, not defined by whoever holds
/// the device.
struct ParentalPINGate: View {
    @Environment(SessionManager.self) private var sessionManager

    var message = String(localized: "parental.pin.enter.message")
    let onUnlock: () -> Void
    let onCancel: () -> Void

    var body: some View {
        if sessionManager.parentalPINStore.hasPIN {
            ParentalPINPrompt(message: message, onUnlock: onUnlock, onCancel: onCancel)
        } else if sessionManager.hasChildProfile {
            ParentalPINRecoveryView(onRecovered: onUnlock, onCancel: onCancel)
        } else {
            ParentalPINDefinitionView(onDefined: onUnlock, onCancel: onCancel)
        }
    }
}

extension View {
    /// Presents the parental PIN while `isPresented`; `onUnlock` runs after the PIN was accepted and the prompt closed.
    func parentalPINPrompt(
        isPresented: Binding<Bool>,
        message: String = String(localized: "parental.pin.enter.message"),
        onUnlock: @escaping () -> Void,
    ) -> some View {
        modifier(ParentalPINPromptModifier(isPresented: isPresented, message: message, onUnlock: onUnlock))
    }
}

private struct ParentalPINPromptModifier: ViewModifier {
    @Binding var isPresented: Bool
    let message: String
    let onUnlock: () -> Void

    @State private var isUnlocked = false

    func body(content: Content) -> some View {
        content.taskPresentation(isPresented: $isPresented, onDismiss: {
            guard isUnlocked else { return }
            isUnlocked = false
            onUnlock()
        }) {
            ParentalPINGate(message: message) {
                isUnlocked = true
                isPresented = false
            } onCancel: {
                isPresented = false
            }
        }
    }
}

// MARK: - Forgotten PIN

private enum ParentalRecoveryError: LocalizedError {
    case refusedAccount

    var errorDescription: String? {
        String(localized: "parental.pin.recovery.refusedAccount")
    }
}

/// Resets a forgotten parental PIN once the user signs in again to an account already in the app.
struct ParentalPINRecoveryView: View {
    private enum Step: Hashable {
        case plex
        case jellyfin
        case newPIN
    }

    @Environment(SessionManager.self) private var sessionManager

    let onRecovered: () -> Void
    let onCancel: () -> Void

    @State private var path: [Step] = []

    var body: some View {
        NavigationStack(path: $path) {
            ProviderSelectionView { provider in
                path.append(provider == .plex ? .plex : .jellyfin)
            }
            .safeAreaInset(edge: .top) {
                Text("parental.pin.recovery.message")
                    .font(.bodyText)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
                    .padding()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.actions.cancel", action: onCancel)
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .plex:
                    SignInView(viewModel: SignInViewModel { token in
                        guard try await sessionManager.canRecoverParentalPIN(plexToken: token) else {
                            throw ParentalRecoveryError.refusedAccount
                        }
                        path.append(.newPIN)
                    })
                case .jellyfin:
                    JellyfinAuthenticationView(viewModel: JellyfinAuthenticationViewModel { _, connection in
                        guard sessionManager.canRecoverParentalPIN(jellyfin: connection) else {
                            throw ParentalRecoveryError.refusedAccount
                        }
                        path.append(.newPIN)
                    })
                case .newPIN:
                    ParentalPINDefinitionView(onDefined: onRecovered, onCancel: onCancel)
                        .navigationBarBackButtonHidden()
                }
            }
        }
    }
}

// MARK: - Settings lock

/// Hides the settings of a child profile until the parental PIN is entered. The unlock lasts as long as the settings
/// stay open.
struct ParentalSettingsLock<Content: View>: View {
    @Environment(SessionManager.self) private var sessionManager
    @ViewBuilder let content: () -> Content

    @State private var isUnlocked = false
    @State private var isPrompting = false

    var body: some View {
        if !sessionManager.isChildProfileActive || isUnlocked {
            content()
        } else {
            VStack(spacing: 24) {
                ContentUnavailableView {
                    Label("parental.settings.locked.title", systemImage: "lock.fill")
                } description: {
                    Text("parental.settings.locked.message")
                }
                Button("parental.settings.unlock") { isPrompting = true }
                    .actionButtonStyle(.primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .parentalPINPrompt(isPresented: $isPrompting) { isUnlocked = true }
        }
    }
}

extension View {
    /// Asks for the parental PIN before the picker leaves an active child profile.
    func parentalExitGate(_ viewModel: ProfileSwitcherViewModel) -> some View {
        taskPresentation(item: Binding(
            get: { viewModel.parentalExitChoice },
            set: { viewModel.parentalExitChoice = $0 },
        )) { _ in
            ParentalPINGate(
                message: String(localized: "parental.pin.exit.message"),
                onUnlock: viewModel.parentalExitUnlocked,
                onCancel: { viewModel.parentalExitChoice = nil },
            )
        }
    }
}
