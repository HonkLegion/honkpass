import AppKit
import DesignKit
import Engine
import SwiftUI
import VaultModel

/// The locked vault. Reference: docs/reference/lock-*.png (the master password form).
/// Source: libs/key-management-ui/src/lock/components: lock.component.html for the forms of
/// Touch ID and of the PIN, and master-password-lock for the master password form. The forms of
/// Touch ID and of the PIN have no reference picture yet.
struct LockScreen: View {
    /// `UnlockOption`: the ways to unlock. The reference starts with the first one that can
    /// open the vault, in this order.
    enum Option {
        case touchID, pin, masterPassword
    }

    let model: AppModel
    let toasts: ToastCenter
    let account: Account
    @State private var masterPassword = ""
    @State private var pin = ""
    @State private var showsAccounts = false
    @State private var showsSecret = false
    @State private var problem: String?
    /// The form the user is at. A way that stops working gives its place to the next one.
    @State private var chosen: Option
    /// The system is asking for Touch ID.
    @State private var isAskingForTouchID = false
    @FocusState private var isFieldFocused: Bool

    init(model: AppModel, toasts: ToastCenter, account: Account) {
        self.model = model
        self.toasts = toasts
        self.account = account
        _chosen = State(initialValue: model.state.biometrics.canUnlock ? .touchID
            : (model.state.pin.canUnlock ? .pin : .masterPassword))
    }

    /// The form that is shown: the chosen one while it can open the vault.
    private var option: Option {
        switch chosen {
        case .touchID where model.state.biometrics.canUnlock: .touchID
        case .touchID, .pin: model.state.pin.canUnlock ? .pin : .masterPassword
        case .masterPassword: .masterPassword
        }
    }

    private var showsPinForm: Bool { option == .pin }

    var body: some View {
        GeometryReader { geometry in
            BWScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 18)
                    Illustration(.brandMark).foregroundStyle(.theme(.vaultSymbol))
                        .frame(width: 56, height: 56)
                    Text(verbatim: BWText["unlock"] + " HonkPass")
                        .font(.system(size: 24, weight: .semibold)).padding(.top, 21)
                    Button { showsAccounts = true } label: {
                        HStack(spacing: 6) {
                            Text(account.email).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .bwMenu(isOpen: $showsAccounts) { AccountSwitcher.items(model: model, hasAccount: true) }
                    .padding(.top, 12).padding(.bottom, 26)
                    VStack(spacing: 11) {
                        if option == .touchID {
                            Button(action: unlockWithTouchID) { touchLabel }
                                .buttonStyle(.glassProminent)
                                .disabled(isAskingForTouchID || model.state.activity != nil)
                        } else {
                            secretForm
                        }
                        if option != .masterPassword || model.state.biometrics.canUnlock || model.state.pin.canUnlock {
                            HStack(spacing: 12) {
                                Rectangle().fill(.separator).frame(height: 1)
                                Text(BWText["or"]).font(.callout).foregroundStyle(.secondary).fixedSize()
                                Rectangle().fill(.separator).frame(height: 1)
                            }
                        }
                        if option != .touchID && model.state.biometrics.canUnlock {
                            Button { use(.touchID) } label: { touchLabel }
                        }
                        if !showsPinForm && model.state.pin.canUnlock {
                            Button { use(.pin) } label: {
                                Text(BWText["unlockWithPin"]).frame(maxWidth: .infinity, minHeight: 28)
                            }
                        }
                        if option != .masterPassword {
                            Button { use(.masterPassword) } label: {
                                Text(BWText["masterPass"]).frame(maxWidth: .infinity, minHeight: 28)
                            }
                        }
                    }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large)
                    .font(.system(size: 13.5, weight: .semibold))
                    Spacer(minLength: 30)
                    HStack(spacing: 24) {
                        Label(hostname, systemImage: "lock").foregroundStyle(.secondary)
                        Button(BWText["logOut"], action: logOut).buttonStyle(.link)
                    }
                    .font(.system(size: 12)).padding(.bottom, 24)
                }
                .frame(width: 362)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .environment(\.vaultInspector, true)
        .onChange(of: account.id) {
            showsAccounts = false
            use(model.state.pin.canUnlock ? .pin : .masterPassword)
            if model.state.biometrics.canUnlock { chosen = .touchID }
        }
        .onAppear { isFieldFocused = true }
        .task {
            // A keyboard with Touch ID may have come or gone since the engine last looked.
            await model.refreshBiometrics()
            askForTouchIDAtStart()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await model.refreshBiometrics()
                // A start may show the window before the app is the one in front.
                askForTouchIDAtStart()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if note.object is MainWindow { askForTouchIDAtStart() }
        }
        // The first lock screen after a start is over: a later lock does not ask by itself.
        .onDisappear { model.hasAskedForTouchIDAtStart = true }
    }

    private var touchLabel: some View {
        Label(BWText["unlockWithTouchId"], systemImage: "touchid")
            .frame(maxWidth: .infinity, minHeight: 31)
    }

    private func submitSecret() {
        if showsPinForm { unlockWithPin() } else { unlockWithMasterPassword() }
    }

    private var secretForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsPinForm {
                BWFormField(BWText["pin"], isRequired: true, isFocused: isFieldFocused) {
                    BWTextInput(text: $pin, isSecure: !showsSecret, isMonospaced: true)
                        .focused($isFieldFocused)
                        .onSubmit(unlockWithPin)
                } suffix: { visibilityButton }
            } else {
                BWFormField(BWText["masterPass"], isRequired: true, isFocused: isFieldFocused, error: problem) {
                    BWTextInput(text: $masterPassword, isSecure: !showsSecret, isMonospaced: true)
                        .focused($isFieldFocused)
                        .onSubmit(unlockWithMasterPassword)
                } suffix: { visibilityButton }
            }
            Button(action: submitSecret) {
                Text(BWText["unlock"]).frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.glassProminent)
            .disabled(model.state.activity != nil)
        }
    }

    private var visibilityButton: some View {
        BWIconButton(showsSecret ? .eyeSlash : .eye, label: BWText["toggleVisibility"], size: .small) {
            showsSecret.toggle()
            isFieldFocused = true
        }
    }

    private var hostname: String {
        let host = account.serverURL.host(percentEncoded: false) ?? ""
        return account.serverURL.port.map { "\(host):\($0)" } ?? host
    }

    /// `swapUnlockOption`: the other form, empty. The form of Touch ID asks at once.
    private func use(_ option: Option) {
        chosen = option
        masterPassword = ""
        pin = ""
        problem = nil
        showsSecret = false
        isFieldFocused = true
        if option == .touchID { unlockWithTouchID() }
    }

    /// `desktopAutoPromptBiometrics`: with "ask for Touch ID on app start" the question of the
    /// system comes by itself, once after a start, and only for a window the user looks at.
    private func askForTouchIDAtStart() {
        guard !model.hasAskedForTouchIDAtStart, model.state.settings.asksForBiometricsOnStart, option == .touchID,
              NSApp.isActive, NSApp.keyWindow is MainWindow else { return }
        model.hasAskedForTouchIDAtStart = true
        unlockWithTouchID()
    }

    /// `unlockViaBiometrics`: the system asks for a finger, or for the password of the Mac.
    /// A question the user closes says nothing more; another failure is told in a toast.
    private func unlockWithTouchID() {
        guard !isAskingForTouchID else { return }
        isAskingForTouchID = true
        // The question was asked: the start does not ask a second time.
        model.hasAskedForTouchIDAtStart = true
        Task {
            defer { isAskingForTouchID = false }
            do {
                // "touchIdConsentMessage": the question says "PassVault is trying to unlock your vault".
                try await model.unlockWithBiometrics(reason: BWText["touchIdConsentMessage"])
            } catch EngineError.biometrics(.cancelled), EngineError.cancelled, EngineError.invalidState, EngineError.busy {
                // The user closed the question, or the vault was opened another way meanwhile.
            } catch {
                toasts.show(.error, title: BWText["biometricsFailedTitle"], message: BWText["couldNotCompleteBiometrics"])
            }
        }
    }

    /// `submit` of master-password-lock.component.ts: a missing password marks the field and
    /// says so in a toast; a wrong one, like every other failure, is the toast "invalid master
    /// password". What was typed stays.
    private func unlockWithMasterPassword() {
        problem = nil
        guard !masterPassword.isEmpty else {
            problem = BWText["inputRequired"]
            toasts.show(.error, title: BWText["errorOccurred"], message: BWText["masterPasswordRequired"])
            return
        }
        Task {
            do {
                try await model.unlock(masterPassword: masterPassword)
            } catch {
                toasts.show(.error, title: BWText["errorOccurred"], message: BWText["invalidMasterPassword"])
            }
        }
    }

    /// The reference answers a missing or wrong PIN with a toast and keeps what was typed. After
    /// too many wrong PINs the engine has logged the account out.
    private func unlockWithPin() {
        guard !pin.trimmingCharacters(in: .whitespaces).isEmpty else {
            toasts.show(.error, title: BWText["errorOccurred"], message: BWText["pinRequired"])
            return
        }
        Task {
            do {
                try await model.unlock(pin: pin)
            } catch EngineError.wrongPin {
                toasts.show(.error, title: BWText["errorOccurred"], message: BWText["invalidPin"])
            } catch EngineError.tooManyPinAttempts {
                toasts.show(.error, message: BWText["tooManyInvalidPinEntryAttemptsLoggingOut"])
            } catch EngineError.invalidState {
                // The PIN stopped working meanwhile; the form of the master password is shown.
                chosen = .masterPassword
            } catch {
                toasts.show(.error, title: BWText["errorOccurred"], message: BWText["unexpectedError"])
            }
        }
    }

    /// The reference asks first: a dialog "log out" with "are you sure you want to log out?".
    private func logOut() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = BWText["logOut"]
        alert.informativeText = BWText["logOutConfirmation"]
        alert.addButton(withTitle: BWText["logOut"])
        alert.addButton(withTitle: BWText["cancel"])
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do { try await model.logOut() } catch {
                toasts.show(.error, title: BWText["logOut"], message: BWText["unexpectedError"])
            }
        }
    }
}

/// Both account footers use the engine's cached photo and fall back to initials.
struct AccountAvatar<Content: View>: View {
    let model: AppModel
    let account: Account
    @ViewBuilder let content: (NSImage?) -> Content
    @State private var photo: (account: Account, image: NSImage)?

    var body: some View {
        let enabled = model.state.settings.usesGravatar && model.state.session == .unlocked(account)
        let requested = enabled ? account : nil
        content(photo?.account == requested ? photo?.image : nil)
            .task(id: requested) {
                photo = nil
                guard let requested, let data = await model.accountAvatar(), !Task.isCancelled,
                      let image = NSImage(data: data) else { return }
                photo = (requested, image)
            }
    }
}

/// The account at the bottom of the side navigation: the avatar, in the open navigation with
/// the address and the server, in a border. It opens the menu of the accounts, which the
/// reference opens from the avatar of the header (PLAN.md, "Differences from the reference").
struct AccountNavButton: View {
    let model: AppModel
    let account: Account
    /// Set, it opens the menu. For a picture of it.
    var opensMenu = false
    @Binding var isMenuOpen: Bool

    var body: some View {
        AccountAvatar(model: model, account: account) { image in
            NavAccountButton(name: model.state.accountName, email: account.email, id: account.id, image: image) { isMenuOpen = true }
        }
        .bwMenu(isOpen: $isMenuOpen) { AccountSwitcher.items(model: model, hasAccount: true) }
        .onChange(of: opensMenu, initial: true) {
            if opensMenu { isMenuOpen = true }
        }
    }
}

@MainActor
enum AccountSwitcher {
    static func items(model: AppModel, hasAccount: Bool, onAdd: (@MainActor () -> Void)? = nil) -> [BWMenuItem] {
        let others = model.state.otherAccounts
        // One row for each account that waits: its address and its server. It is locked there.
        var items = others.map { other in
            BWMenuItem(other.email + " · " + (other.serverURL.host ?? other.serverURL.absoluteString), systemImage: "lock") {
                Task { try? await model.switchAccount(to: other.id) }
            }
        }
        guard hasAccount else { return items }
        // Separate waiting accounts from the action, without an empty leading group.
        if !items.isEmpty { items.append(.divider) }
        // "view.numberOfAccounts < 4": four accounts beside the active one are the limit.
        if others.count + 1 < Engine.accountLimit {
            items.append(BWMenuItem(BWText["addAccount"], systemImage: "person.badge.plus") {
                Task {
                    guard (try? await model.addAccount()) != nil else { return }
                    onAdd?()
                }
            })
        } else {
            items.append(BWMenuItem(BWText["accountSwitcherLimitReached"], isEnabled: false) {})
        }
        return items
    }
}
