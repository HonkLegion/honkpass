import DesignKit
import SwiftUI
import VaultModel

/// The system owns the window. The credential picker and the unlock and passkey flows share one request.
public struct ProviderView: View {
    @Bindable private var model: ProviderModel
    private let sizeChanged: (CGSize) -> Void
    @State private var showsPin = false
    @FocusState private var isPinFocused: Bool
    @FocusState private var isPasskeyListFocused: Bool

    public init(model: ProviderModel, sizeChanged: @escaping (CGSize) -> Void = { _ in }) {
        self.model = model
        self.sizeChanged = sizeChanged
    }

    public var body: some View {
        AutoFillPanel {
            VStack(spacing: 0) {
                if model.screen != .list {
                    ProviderHeader(title: BWText[titleKey], close: dismiss)
                }
                Group {
                    if model.overwriting != nil {
                        overwriteConfirmation
                    } else {
                        content
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onKeyPress(.downArrow) { movePasskeySelection(1) }
        .onKeyPress(.upArrow) { movePasskeySelection(-1) }
        .onKeyPress(.return) {
            if model.screen == .list { model.chooseSelected(); return .handled }
            return key(model.chooseSelected)
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        .onExitCommand(perform: dismiss)
        .onAppear(perform: model.start)
        .onChange(of: preferredSize, initial: true) { _, size in sizeChanged(size) }
    }

    private var preferredSize: CGSize {
        switch model.screen {
        case .list where !model.isSearching && !model.showsOtherAccounts &&
            model.sections.reduce(0, { $0 + $1.logins.count }) <= 2:
            Metric.compactLoginPickerSize
        case .passkeys where model.passkeys.count <= 3,
             .passkeyTargets where model.overwriting != nil || (1...2).contains(model.targets.count):
            Metric.compactLoginPickerSize
        default:
            Metric.credentialWindowSize
        }
    }

    private func dismiss() {
        if model.overwriting != nil { model.answerOverwrite(false) }
        else if model.screen == .list, !model.search.isEmpty { model.search = "" }
        else { model.cancel() }
    }

    private func movePasskeySelection(_ step: Int) -> KeyPress.Result {
        key {
            model.move(step)
            isPasskeyListFocused = true
        }
    }

    /// A key of a list. The other screens keep their keys, and so does an open question.
    private func key(_ action: () -> Void) -> KeyPress.Result {
        guard model.overwriting == nil else { return .ignored }
        switch model.screen {
        case .passkeys, .passkeyTargets:
            action()
            return .handled
        default:
            return .ignored
        }
    }

    /// The titles of the reference's windows for passkeys; the list of logins is PassVault's own.
    private var titleKey: String {
        switch model.request {
        case .chooseLogin, .login: "autofillNoun"
        case .choosePasskey, .passkey: "passkeyLogin2"
        case .newPasskey: "savePasskey"
        }
    }

    @ViewBuilder private var content: some View {
        switch model.screen {
        case .loading:
            // The reference draws nothing until its list is there.
            Color.clear
        case .unavailable:
            StatusLockup(illustration: .brandMark, title: BWText["honkpassAutoFillUnavailable"],
                         description: BWText["honkpassAutoFillUnavailableDescription"]) {
                primaryButton("honkpassOpenMainWindow", action: model.openApp)
            }
        case .loggedOut:
            StatusLockup(illustration: .brandMark, title: BWText["loggedOut"],
                         description: model.problem == .tooManyWrongPins ? BWText["tooManyInvalidPinEntryAttemptsLoggingOut"]
                             : BWText["loginPageEmailEntryScreenTitle"]) {
                primaryButton("logIn", action: model.openApp)
            }
        case .locked(let account, withPin: true, let withTouchID):
            pinForm(account: account, withTouchID: withTouchID)
        case .locked(let account, withPin: false, withTouchID: true):
            // Touch ID opens the vault from here; the other ways are in the app.
            StatusLockup(illustration: .brandMark, title: BWText["yourVaultIsLockedV2"], description: touchIDProblem ?? account ?? "") {
                VStack(spacing: Metric.space(2)) {
                    primaryButton("unlockWithTouchId", action: model.unlockWithTouchID)
                        .disabled(model.isBusy)
                    Button(BWText["unlock"], action: model.openApp)
                        .buttonStyle(.glass).controlSize(.large).buttonBorderShape(.capsule)
                }
            }
        case .locked(let account, withPin: false, withTouchID: false):
            // Without a PIN the app unlocks: the button brings it to the front.
            StatusLockup(illustration: .brandMark, title: BWText["yourVaultIsLockedV2"], description: touchIDProblem ?? account ?? "") {
                primaryButton("unlock", action: model.openApp)
            }
        case .list:
            list
        case .passkeys:
            passkeyList
        case .noPasskeys:
            StatusLockup(illustration: .noResults, title: BWText["noPasskeysFoundForThisApplication"], description: "") {
                primaryButton("close", action: model.closeNotice)
            }
        case .passkeyTargets:
            targetList
        case .passkeyExists:
            // fido2-excluded-ciphers.component.html
            StatusLockup(illustration: .noResults, title: BWText["passkeyAlreadyExists"],
                         description: BWText["applicationDoesNotSupportDuplicates"]) {
                primaryButton("close", action: model.closeNotice)
            }
        }
    }

    // MARK: Passkeys

    private var passkeyList: some View {
        passkeyRows(prompt: "chooseCipherForPasskeyAuth") {
            ForEach(model.passkeys) { passkey in
                AutoFillAccountRow(passkey.name, username: passkey.username, isSelected: passkey.id == model.selectedRowID,
                                   isProtected: passkey.asksForMasterPassword, icon: .key, actionLabel: BWText["select"]) {
                    model.choose(passkey)
                }
                .id(passkey.id)
            }
        }
    }

    /// fido2-create.component.html: the logins of the website, each with the badge "save", and
    /// the row "save as new login" after them. Without a login of the website the window says
    /// so and has the one button that saves the passkey as a new login.
    @ViewBuilder private var targetList: some View {
        if model.targets.isEmpty {
            StatusLockup(illustration: .brandMark, title: BWText["noMatchingLoginsForSite"], description: registrationContext) {
                primaryButton("savePasskeyNewLogin") { model.save(into: nil) }
            }
        } else {
            targetRows
        }
    }

    private var registrationContext: String {
        guard case .newPasskey(let request) = model.request else { return "" }
        return [request.rpID, request.userName].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private var targetRows: some View {
        passkeyRows(prompt: "chooseCipherForPasskeySave") {
            ForEach(model.targets) { login in
                AutoFillAccountRow(login.name, username: login.username, isSelected: login.itemID == model.selectedRowID,
                                   isProtected: login.asksForMasterPassword, icon: .key, actionLabel: BWText["save"]) {
                    model.save(into: login)
                }
                .id(login.itemID)
            }
            Divider().padding(.vertical, 7)
            AutoFillAccountRow(BWText["saveNewPasskey"], username: "", isSelected: model.selectedRowID == ProviderModel.newLoginRow,
                               isProtected: false, icon: .add, actionLabel: BWText["save"]) {
                model.save(into: nil)
            }
            .id(ProviderModel.newLoginRow)
        }
    }

    private func passkeyRows<Rows: View>(prompt: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(spacing: 0) {
            sectionLabel(prompt)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 5)
                .overlay(alignment: .bottom) { Divider() }
                .padding(.horizontal, Metric.quickAccessInset)
            BWScrollView(scrollTarget: model.selectedRowID.map { BWScrollTarget(id: $0) }) {
                LazyVStack(alignment: .leading, spacing: 0, content: rows)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .focusable()
            .focusEffectDisabled()
            .focused($isPasskeyListFocused)
            .onAppear { isPasskeyListFocused = true }

            AutoFillFooter(BWText["hpChooseAccount"])
        }
    }

    private var overwriteConfirmation: some View {
        VStack(spacing: Metric.space(4)) {
            IconView(.exclamationTriangleFill, size: 30)
                .foregroundStyle(.theme(.warningSymbol))
                .accessibilityHidden(true)
            Text(BWText["overwritePasskey"])
                .font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(BWText["alreadyContainsPasskey"])
                .textStyle(.base)
            HStack(spacing: Metric.space(3)) {
                Button(BWText["cancel"]) { model.answerOverwrite(false) }
                    .buttonStyle(.glass).controlSize(.large).buttonBorderShape(.capsule)
                primaryButton("overwritePasskey2") { model.answerOverwrite(true) }
            }
            .padding(.top, Metric.space(2))
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.theme(.textMain))
        .padding(.horizontal, Metric.quickAccessInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: The locked vault

    /// The PIN form of the lock screen (libs/key-management-ui/src/lock/components/lock.component.html):
    /// the field "PIN" and the button "unlock" under the title and the account.
    private func pinForm(account: String?, withTouchID: Bool) -> some View {
        VStack(spacing: 0) {
            VaultBadge("lock.fill", tint: .theme(.vaultLogin), size: 38)
                .padding(.bottom, 12)
            Text(BWText["yourVaultIsLockedV2"])
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.theme(.fgHeading))
            Text(account ?? "")
                .textStyle(.sm)
                .foregroundStyle(.secondary)
                .padding(.top, Metric.space(1))
                .padding(.bottom, Metric.space(5))
            // input type="password" class="tw-font-mono" required
            BWFormField(BWText["pin"], isRequired: true, isFocused: isPinFocused, error: pinProblem) {
                BWTextInput(text: $model.pin, isSecure: !showsPin, isMonospaced: true)
                    .focused($isPinFocused)
                    .onSubmit(model.submitPin)
            } suffix: {
                BWIconButton(showsPin ? .eyeSlash : .eye, label: BWText["toggleVisibility"], size: .small) {
                    showsPin.toggle()
                    isPinFocused = true
                }
            }
            primaryButton("unlock", action: model.submitPin)
                .disabled(model.isBusy)
            if withTouchID {
                // The form of the PIN on the lock screen: "or", then the button of Touch ID.
                Text(BWText["or"]).textStyle(.body).padding(.vertical, Metric.space(3))
                Button(BWText["unlockWithTouchId"], action: model.unlockWithTouchID)
                    .buttonStyle(.glass).controlSize(.large).buttonBorderShape(.capsule)
                    .disabled(model.isBusy)
            }
            if let touchIDProblem {
                Text(touchIDProblem).textStyle(.sm).foregroundStyle(.theme(.fgDanger)).padding(.top, Metric.space(3))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 22 * Metric.rem)
        .padding(Metric.space(4))
        .onAppear { isPinFocused = true }
    }

    private func primaryButton(_ key: String, action: @escaping () -> Void) -> some View {
        Button(BWText[key], action: action)
            .buttonStyle(.glassProminent).controlSize(.large).buttonBorderShape(.capsule)
    }

    /// Touch ID did not open the vault: the text of the toast of the lock screen.
    private var touchIDProblem: String? {
        model.problem == .touchIDFailed ? BWText["couldNotCompleteBiometrics"] : nil
    }

    private var pinProblem: String? {
        switch model.problem {
        case .pinRequired: BWText["pinRequired"]
        case .wrongPin: BWText["invalidPin"]
        default: nil
        }
    }

    // MARK: The list

    private var list: some View {
        let sections = model.sections
        let selected = model.selectedRowID
        return AutoFillPicker(host: model.loginHost, search: $model.search, move: model.move, fill: model.chooseSelected, cancel: model.cancel) {
            ScrollViewReader { reader in
                BWScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id(LoginScrollAnchor.top)
                        if let first = sections.first, first.kind != .allItems {
                            if first.kind == .searchResults { sectionLabel("searchResults") }
                            else if model.loginHost == nil { sectionLabel("autofillSuggestions") }
                            accountRows(first.logins, selected: selected)
                        }
                        if sections.isEmpty {
                            let empty = model.isSearching ? "noItemsMatchSearch" : (model.offersOtherAccounts ? "noMatchingLoginsForSite" : "noItemsInList")
                            sectionLabel(empty)
                        }
                        if model.offersOtherAccounts {
                            Divider().padding(.horizontal, 6).padding(.vertical, 7)
                            AutoFillOtherAccounts(isExpanded: model.showsOtherAccounts, toggle: model.toggleOtherAccounts)
                        }
                        if let other = sections.last, other.kind == .allItems {
                            accountRows(other.logins, selected: selected)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .onChange(of: selected) { _, id in
                    if let id { reader.scrollTo(id) }
                }
                .onChange(of: model.search) { reader.scrollTo(LoginScrollAnchor.top, anchor: .top) }
            }
        }
    }

    private enum LoginScrollAnchor: Hashable { case top }

    private func sectionLabel(_ key: String) -> some View {
        Text(BWText[key])
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .accessibilityAddTraits(.isHeader)
    }

    private func accountRows(_ logins: [AutoFillLogin], selected: String?) -> some View {
        ForEach(logins) { login in
            AutoFillAccountRow(login.name, username: login.username, isSelected: login.itemID == selected,
                               isProtected: login.asksForMasterPassword) { model.choose(login) }
                .id(login.itemID)
        }
    }
}

/// One title and Close action, aligned with the editor's header.
public struct ProviderHeader: View {
    private let title: String
    private let close: () -> Void

    public init(title: String, close: @escaping () -> Void) {
        self.title = title
        self.close = close
    }

    public var body: some View {
        HStack(spacing: Metric.space(2)) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.theme(.textMain))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
            AutoFillCloseButton(action: close)
        }
        .padding(.vertical, Metric.space(2))
        .padding(.horizontal, Metric.quickAccessInset)
        .frame(minHeight: Metric.autoFillHeaderHeight)
    }
}

/// What the extension shows when the user has turned it on in the settings of the system: the
/// message of the reference's extension ("autofillConfigurationMessage").
public struct ProviderConfigurationView: View {
    public init() {}

    public var body: some View {
        AutoFillPanel {
            VStack(spacing: 0) {
                VaultBadge("key.fill", tint: .theme(.vaultLogin), size: 42)
                Text(BWText["autofillConfigurationMessage"])
                    .font(.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .padding(Metric.quickAccessInset)
            }
        }
    }
}
