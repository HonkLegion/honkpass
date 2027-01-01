import AppKit
import DesignKit
import Engine
import EngineLive
import SwiftUI
import VaultModel

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, appearance, vault, security, autofill, ssh
    var id: Self { self }

    var title: String {
        switch self {
        case .general: BWText["general"]
        case .appearance: BWText["appearance"]
        case .vault: BWText["vault"]
        case .security: BWText["security"]
        case .autofill: "AutoFill"
        case .ssh: "SSH"
        }
    }

    var badge: (symbol: String, tint: Color) {
        switch self {
        case .general: ("gearshape.fill", .gray)
        case .appearance: ("circle.lefthalf.filled", .indigo)
        case .vault: ("lock.fill", .theme(.vaultLogin))
        case .security: ("lock.shield.fill", .green)
        case .autofill: ("key.fill", .theme(.vaultIdentity))
        case .ssh: ("terminal.fill", .theme(.vaultKey))
        }
    }
}

struct SettingsView: View {
    let model: AppModel
    @Bindable var state: SettingsState
    @Bindable var preferences: AppPreferences
    let account: Account

    private enum CustomField { case hours, minutes }
    private enum HelpTopic { case websiteIcons, quickCopy }
    @State private var isCustomTimeout = false
    @State private var customHours = ""
    @State private var customMinutes = ""
    @FocusState private var focusedField: CustomField?
    @FocusState private var focusedSection: SettingsSection?
    @State private var openHelp: HelpTopic?
    @State private var isChangingTouchID = false
    @State private var isChangingDefaultSSHAgent = false
    @AppStorage(MacAppUpdater.betaUpdatesKey) private var betaUpdates = false
    @State private var updateMode: MacAppUpdater.Mode = .notify
    private var settings: EngineSettings { model.state.settings }

    private var hasPrompt: Bool { state.isSettingPin || state.editedShortcut != nil || state.asksWhetherWindowIsVisible }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                Text(state.section.title)
                    .font(.system(size: 21, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                    .background { WindowDragRegion() }
                BWScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch state.section {
                        case .general: general
                        case .appearance: appearance
                        case .vault: vault
                        case .security: security
                        case .autofill: autoFill
                        case .ssh: ssh
                        }
                    }
                    .frame(maxWidth: 680)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 25)
                    .frame(maxWidth: .infinity)
                }
                .id(state.section)
            }
        }
        .background {
            LinearGradient(colors: [Color.accentColor.opacity(0.11), .clear],
                           startPoint: .leading, endPoint: UnitPoint(x: 0.44, y: 0.5))
                .background(.theme(.vaultDetail))
        }
        .onAppear {
            showCurrentTimeout()
            if state.startsWithHelp { openHelp = .websiteIcons }
        }
        .onChange(of: state.section) { openHelp = nil }
        .bwDropdownHost(vaultStyle: true)
        .disabled(hasPrompt)
        .accessibilityHidden(hasPrompt)
        .overlay {
            if state.isSettingPin {
                SetPinDialog(model: model, toasts: state.toasts) { state.isSettingPin = false }
            } else if let which = state.editedShortcut {
                ShortcutDialog(preferences: preferences, which: which) { state.editedShortcut = nil }
            }
        }
        .overlay {
            if state.asksWhetherWindowIsVisible {
                BWDialog(title: BWText["confirmWindowStillVisibleTitle"], symbol: "macwindow", onClose: restoreCapture) {
                    Text(BWText["confirmWindowStillVisibleContent"])
                        .fixedSize(horizontal: false, vertical: true)
                } footer: {
                    BWButton(BWText["ok"], kind: .primary, isBlock: false) { state.asksWhetherWindowIsVisible = false }
                }
                .task {
                    try? await Task.sleep(for: .seconds(10))
                    guard !Task.isCancelled, state.asksWhetherWindowIsVisible else { return }
                    restoreCapture()
                }
            }
        }
        .overlay(alignment: .topTrailing) { ToastStack(center: state.toasts) }
    }

    private func restoreCapture() {
        state.asksWhetherWindowIsVisible = false
        preferences.allowsScreenshots = true
    }

    private var sidebar: some View {
        SettingsSidebar {
            VStack(alignment: .leading, spacing: 0) {
                WindowDragRegion().frame(height: 52)
                Text(BWText["settings"])
                    .font(.system(size: 19, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 9).padding(.bottom, 16)
                    .background { WindowDragRegion() }
                BWScrollView {
                    VStack(spacing: 3) {
                        ForEach(SettingsSection.allCases) { section in
                            if section == .autofill { Divider().padding(.vertical, 7).padding(.horizontal, 8) }
                            SettingsSidebarLink(section.title, icon: section.badge.symbol, tint: section.badge.tint,
                                                selected: state.section == section) {
                                state.section = section
                            }
                            .focused($focusedSection, equals: section)
                        }
                    }
                }
                .onMoveCommand { direction in
                    let sections = SettingsSection.allCases
                    guard let index = sections.firstIndex(of: focusedSection ?? state.section) else { return }
                    if direction == .up && index > 0 { state.section = sections[index - 1] }
                    if direction == .down && index + 1 < sections.count { state.section = sections[index + 1] }
                    focusedSection = state.section
                }
                Divider()
                HStack(spacing: 8) {
                    AccountAvatar(model: model, account: account) { image in
                        BWAvatar(text: model.state.accountName ?? account.email, id: account.id, image: image)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.email).font(.system(size: 12, weight: .medium))
                        Text(account.serverURL.host ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).truncationMode(.middle)
                }
                .padding(.horizontal, 6).padding(.vertical, 18)
                .help(account.email)
            }
        }
    }

    // MARK: Security

    @ViewBuilder private var security: some View {
        SettingsGroup(BWText["sessionTimeoutHeader"]) {
            BWSelect(BWText["vaultTimeout1"], selection: timeoutChoice, options: TimeoutChoice.options,
                     startsOpen: state.startsWithTimeoutList)
            if isCustomTimeout { customTimeout }
            BWSelect(BWText["sessionTimeoutSettingsAction"], selection: timeoutAction,
                     options: [.init(TimeoutAction.logOut, BWText["logOut"]), .init(TimeoutAction.lock, BWText["lock"])])
        }
        SettingsGroup(BWText["unlockMethods"]) {
            SettingsToggle(BWText["unlockWithPin"], isOn: Binding(get: { model.state.pin.isSet || state.isSettingPin }, set: setPinWanted))
            if model.state.biometrics.isAvailable {
                SettingsToggle(BWText["unlockWithTouchId"],
                               isOn: Binding(get: { model.state.biometrics.isEnabled }, set: setTouchIDWanted))
                    .disabled(isChangingTouchID)
                if isChangingTouchID {
                    HStack { ProgressView().controlSize(.small); Text(BWText["loading"]) }
                }
                if model.state.biometrics.isEnabled {
                    SettingsToggle(BWText["autoPromptTouchId"], isOn: Binding(get: { settings.asksForBiometricsOnStart },
                                   set: { asks in change { $0.asksForBiometricsOnStart = asks } }))
                }
            }
        }
        .task { await model.refreshBiometrics() }
        SettingsGroup {
            SettingsToggle(BWText["allowScreenshots"], isOn: Binding(get: { preferences.allowsScreenshots }, set: { allows in
                preferences.allowsScreenshots = allows
                if !allows { state.asksWhetherWindowIsVisible = true }
            }), hint: BWText["allowScreenshotsDesc"])
        }
    }

    private func setPinWanted(_ isWanted: Bool) {
        if isWanted {
            state.isSettingPin = true
        } else {
            Task {
                do {
                    try await model.removePin()
                } catch {
                    state.toasts.show(.error, title: BWText["errorOccurred"], message: BWText["unexpectedError"])
                }
            }
        }
    }

    /// Sends a changed copy of the settings to the engine. The controls show what the engine
    /// publishes, so a change that could not be saved is not shown as made.
    private func change(_ change: (inout EngineSettings) -> Void) {
        var changed = settings
        change(&changed)
        Task {
            do {
                try await model.setSettings(changed)
            } catch {
                state.toasts.show(.error, title: BWText["errorOccurred"], message: BWText["unexpectedError"])
            }
        }
    }

    /// `updateBiometric`: ticked, the key of the vault goes to the Keychain behind Touch ID;
    /// unticked, it is removed. What could not be done is said, and the box shows what holds.
    private func setTouchIDWanted(_ isWanted: Bool) {
        guard !isChangingTouchID else { return }
        isChangingTouchID = true
        Task {
            defer { isChangingTouchID = false }
            do {
                try await model.setBiometricUnlock(isWanted)
            } catch EngineError.invalidState, EngineError.cancelled {
                // The vault has locked meanwhile.
            } catch EngineError.biometrics(.unavailable) {
                state.toasts.show(.error, title: BWText["errorEnableBiometricTitle"], message: BWText["biometricsNotAvailableDesc"])
            } catch {
                state.toasts.show(.error, title: BWText["errorEnableBiometricTitle"], message: BWText["unexpectedError"])
            }
        }
    }

    private var customTimeout: some View {
        HStack(spacing: 16) {
            LabeledContent(BWText["hours"]) {
                TextField(BWText["hours"], text: $customHours).labelsHidden().focused($focusedField, equals: .hours)
            }
            LabeledContent(BWText["minutes"]) {
                TextField(BWText["minutes"], text: $customMinutes).labelsHidden().focused($focusedField, equals: .minutes)
            }
        }
        .textFieldStyle(.roundedBorder)
        .onChange(of: customHours) { applyCustomTimeout() }
        .onChange(of: customMinutes) { applyCustomTimeout() }
    }

    /// The options of the timeout select, in the order of the reference
    /// (session-timeout-settings-component.service.ts, filtered for desktop).
    private enum TimeoutChoice: Hashable {
        case minutes(Int)
        case onIdle, onSleep, onLocked, onRestart, custom

        static let presets: [(minutes: Int, key: String)] = [
            (1, "oneMinute"), (5, "fiveMinutes"), (15, "fifteenMinutes"), (30, "thirtyMinutes"), (60, "oneHour"), (240, "fourHours"),
        ]

        static var options: [BWSelect<TimeoutChoice>.Option] {
            presets.map { .init(.minutes($0.minutes), BWText[$0.key]) } + [
                .init(.onIdle, BWText["onIdle"]), .init(.onSleep, BWText["onSleep"]), .init(.onLocked, BWText["onLocked"]),
                .init(.onRestart, BWText["sessionTimeoutOnRestart"]), .init(.custom, BWText["custom"]),
            ]
        }

        init(_ timeout: VaultTimeout) {
            switch timeout {
            case .afterInactivity(let minutes): self = Self.presets.contains { $0.minutes == minutes } ? .minutes(minutes) : .custom
            case .onSystemIdle: self = .onIdle
            case .onSleep: self = .onSleep
            case .onSystemLock: self = .onLocked
            // PassVault never keeps the vault open over a restart, so "never" is "on restart" here.
            case .onRestart, .never: self = .onRestart
            }
        }
    }

    private var timeoutChoice: Binding<TimeoutChoice> {
        Binding {
            isCustomTimeout ? .custom : TimeoutChoice(settings.lockPolicy.timeout)
        } set: { choice in
            switch choice {
            case .custom:
                // The fields start with the current time, or with eight hours after a timeout without one.
                let current: Int = if case .afterInactivity(let minutes) = settings.lockPolicy.timeout { minutes } else { 8 * 60 }
                isCustomTimeout = true
                customHours = String(current / 60)
                customMinutes = String(current % 60)
                change { $0.lockPolicy.timeout = .afterInactivity(minutes: current) }
            case .minutes(let minutes): setTimeout(.afterInactivity(minutes: minutes))
            case .onIdle: setTimeout(.onSystemIdle)
            case .onSleep: setTimeout(.onSleep)
            case .onLocked: setTimeout(.onSystemLock)
            case .onRestart: setTimeout(.onRestart)
            }
        }
    }

    private func setTimeout(_ timeout: VaultTimeout) {
        isCustomTimeout = false
        change { $0.lockPolicy.timeout = timeout }
    }

    private func showCurrentTimeout() {
        guard case .afterInactivity(let minutes) = settings.lockPolicy.timeout, TimeoutChoice(settings.lockPolicy.timeout) == .custom else { return }
        isCustomTimeout = true
        customHours = String(minutes / 60)
        customMinutes = String(minutes % 60)
    }

    /// The custom time is taken while it is valid: whole hours, minutes up to 59, and not zero in all.
    private func applyCustomTimeout() {
        guard isCustomTimeout, let hours = Int(customHours), let minutes = Int(customMinutes),
              hours >= 0, (0...59).contains(minutes), hours <= 24 * 365, hours * 60 + minutes > 0 else { return }
        change { $0.lockPolicy.timeout = .afterInactivity(minutes: hours * 60 + minutes) }
    }

    /// "Log out" is confirmed first, as in the reference.
    private var timeoutAction: Binding<TimeoutAction> {
        Binding {
            settings.lockPolicy.action
        } set: { action in
            guard action != settings.lockPolicy.action else { return }
            if action == .logOut {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = BWText["vaultTimeoutLogOutConfirmationTitle"]
                alert.informativeText = BWText["vaultTimeoutLogOutConfirmation"]
                alert.addButton(withTitle: BWText["yes"])
                alert.addButton(withTitle: BWText["cancel"])
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            change { $0.lockPolicy.action = action }
        }
    }

    // MARK: General

    @ViewBuilder private var general: some View {
        SettingsGroup {
            SettingsToggle(BWText["openAtLogin"],
                           isOn: Binding(get: { preferences.isOpenAtLoginOn }, set: { preferences.setOpenAtLogin?($0) }))
                .disabled(preferences.setOpenAtLogin == nil)
            SettingsToggle(BWText["runInBackground"], isOn: $preferences.runsInBackground,
                           hint: BWText["runInBackgroundDescMac"])
            SettingsToggle(BWText["hpStartInMenuBar"], isOn: $preferences.startsInMenuBar)
                .disabled(!preferences.runsInBackground)
            SettingsToggle(BWText["hpMenuBarLeftClick"], isOn: $preferences.opensWindowOnLeftClick)
                .disabled(!preferences.runsInBackground)
        }
        SettingsGroup(BWText["honkpassQuickAccess"]) {
            shortcut(.quickAccess, title: BWText["honkpassOpenQuickAccess"], isOn: $preferences.isQuickAccessShortcutOn)
        }
        SettingsGroup {
            updatePreference
            SettingsToggle(BWText["hpBetaUpdates"], isOn: $betaUpdates)
                .disabled(preferences.updater?.mode == nil)
                .onChange(of: betaUpdates) { _, _ in preferences.updater?.resetUpdateSchedule() }
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            SettingsRow("\(BWText.settings.productName) \(version)") {
                Button(BWText["checkForUpdates"]) { preferences.updater?.checkForUpdates() }
                    .disabled(preferences.updater?.mode == nil)
            }
        }
    }

    private var updatePreference: some View {
        BWSelect(BWText["hpUpdateMode"], selection: Binding(get: { updateMode }, set: { mode in
            guard let updater = preferences.updater else { return }
            updater.setMode(mode)
            updateMode = updater.mode ?? .notify
        }), options: [.init(.manual, BWText["hpUpdateManual"]),
                      .init(.notify, BWText["hpUpdateNotify"]),
                      .init(.install, BWText["hpUpdateInstall"])])
        .onAppear { updateMode = preferences.updater?.mode ?? .notify }
        .disabled(preferences.updater?.mode == nil)
    }

    // MARK: Appearance

    @ViewBuilder private var appearance: some View {
        SettingsGroup(BWText["theme"]) {
            HStack(alignment: .top, spacing: 14) {
                theme(.system, title: BWText["systemDefault"], scheme: nil)
                theme(.light, title: BWText["light"], scheme: .light)
                theme(.dark, title: BWText["dark"], scheme: .dark)
            }
        }
        SettingsGroup {
            SettingsToggle(BWText["hpNewVaultLayout"], isOn: $preferences.usesNewVaultLayout,
                           hint: BWText["hpNewVaultLayoutHint"])
            SettingsToggle(BWText["hpShowFolderTree"], isOn: $preferences.showsFolderTree)
                .disabled(!preferences.usesNewVaultLayout)
                .padding(.leading, 16)
        }
        SettingsGroup {
            BWSelect(BWText["language"], selection: $preferences.language, options: Self.languages,
                     hint: BWText["languageDesc"], startsOpen: state.startsWithLanguageList)
        }
        SettingsGroup {
            SettingsToggle("Gravatar", isOn: Binding(get: { settings.usesGravatar }, set: { value in change { $0.usesGravatar = value } }),
                           hint: BWText["hpGravatarHint"])
            SettingsRow(BWText["showIconsChangePasswordUrls"]) {
                help(.websiteIcons, "permitCipherDetailsDescription", "https://bitwarden.com/help/website-icons/")
                Toggle(BWText["showIconsChangePasswordUrls"],
                       isOn: Binding(get: { settings.showsWebsiteIcons }, set: { value in change { $0.showsWebsiteIcons = value } }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
    }

    private func theme(_ theme: AppPreferences.Theme, title: String, scheme: ColorScheme?) -> some View {
        SettingsThemeChoice(title, scheme: scheme, selected: preferences.theme == theme) { preferences.theme = theme }
    }

    /// "default", then every language of the app as "code - name", in the order of the labels.
    private static var languages: [BWSelect<String?>.Option] {
        let named = BWText.languageNames
            .map { (code: $0.key, label: "\($0.key) - \($0.value)") }
            .sorted { $0.label.localizedCompare($1.label) == .orderedAscending }
        return [.init(nil, BWText["default"])] + named.map { .init(Optional($0.code), $0.label) }
    }

    // MARK: Vault

    @ViewBuilder private var vault: some View {
        SettingsGroup {
            BWSelect(BWText["hpVaultSyncInterval"], selection: Binding(get: { settings.syncInterval },
                     set: { interval in change { $0.syncInterval = interval } }), options: [
                .init(.disabled, BWText["never"]), .init(.fiveMinutes, BWText["fiveMinutes"]),
                .init(.fifteenMinutes, BWText["fifteenMinutes"]), .init(.thirtyMinutes, BWText["thirtyMinutes"]),
                .init(.oneHour, BWText["oneHour"]),
            ])
        }
        SettingsGroup {
            BWSelect(BWText["clearClipboard"], selection: clipboardClearing, options: [
                .init(ClipboardClearing.never, BWText["never"]),
                .init(.after(seconds: 10), BWText["tenSeconds"]),
                .init(.after(seconds: 20), BWText["twentySeconds"]),
                .init(.after(seconds: 30), BWText["thirtySeconds"]),
                .init(.after(seconds: 60), BWText["oneMinute"]),
                .init(.after(seconds: 120), BWText["twoMinutes"]),
                .init(.after(seconds: 300), BWText["fiveMinutes"]),
            ], hint: BWText["clearClipboardDesc"])
            SettingsToggle(BWText["minimizeOnCopyToClipboard"], isOn: $preferences.minimizesOnCopy,
                           hint: BWText["minimizeOnCopyToClipboardDesc"])
            SettingsRow(BWText["showQuickCopyActionsInVault"]) {
                help(.quickCopy, "showQuickCopyActionsDetailsDescription", "https://bitwarden.com/help/auto-fill-browser/#copy-credentials")
                Toggle(BWText["showQuickCopyActionsInVault"], isOn: $preferences.showsQuickCopyActions)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
    }

    private var clipboardClearing: Binding<ClipboardClearing> {
        Binding(get: { settings.clipboardClearing }, set: { clearing in change { $0.clipboardClearing = clearing } })
    }

    // MARK: Integrations

    @ViewBuilder private var autoFill: some View {
        SettingsGroup(BWText["autofillNoun"]) {
            SettingsToggle(BWText["overrideDefaultBrowserAutoFillSettings"],
                           isOn: Binding(get: { preferences.isAutoFillOn }, set: { preferences.setAutoFillOn?($0) }),
                           hint: BWText["usePasskeysDesc"])
                .disabled(preferences.setAutoFillOn == nil)
            BWLink(BWText["autofillSettings"], size: 13, weight: 500, lineHeight: 18, startIcon: .externalLink) {
                preferences.openAutoFillSettings?()
            }
            .disabled(preferences.openAutoFillSettings == nil)
        }
        SettingsGroup(BWText["autofillKeyboardShortcutSectionTitle"]) {
            shortcut(.fill, title: BWText["enableAutotypeGaShortcut"], isOn: $preferences.isFillShortcutOn,
                     hint: preferences.isFillShortcutOn ? BWText["important"] + " " + BWText["enableAutotypeShortcutDescription"] : nil)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised").foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(BWText["hpFillPermissionTitle"]).fontWeight(.medium)
                    Text(BWText["hpFillPermissionHint"]).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var ssh: some View {
        let status = preferences.defaultSSHAgentStatus
        let canSelect = settings.sshAgent.isEnabled && status.isListening
        SettingsGroup {
            SettingsToggle(BWText["enableSshAgent"],
                           isOn: Binding(get: { settings.sshAgent.isEnabled }, set: { isOn in change { $0.sshAgent.isEnabled = isOn } }),
                           hint: BWText["enableSshAgentDesc"])
            SettingsToggle(BWText["hpDefaultSSHAgent"],
                           isOn: Binding(get: { preferences.defaultSSHAgentStatus.isSelected }, set: { enabled in
                               changeDefaultSSHAgent { await $0.setAsDefault(enabled) }
                           }),
                           hint: BWText["hpDefaultSSHAgentHint"])
                .disabled(isChangingDefaultSSHAgent || (!status.isSelected && !canSelect))
            SettingsToggle(BWText["hpEnforceDefaultSSHAgent"],
                           isOn: Binding(get: { preferences.defaultSSHAgentStatus.isEnforced }, set: { enabled in
                               changeDefaultSSHAgent { await $0.setEnforced(enabled) }
                           }),
                           hint: BWText["hpEnforceDefaultSSHAgentHint"])
                .disabled(isChangingDefaultSSHAgent || (!status.isEnforced && (!status.isSelected || !canSelect)))
            if status.hasError {
                Label(BWText["unexpectedError"], systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.theme(.vaultDanger))
            }
            BWSelect(BWText["sshAgentPromptBehavior"],
                     selection: Binding(get: { settings.sshAgent.prompt }, set: { prompt in change { $0.sshAgent.prompt = prompt } }),
                     options: [.init(.always, BWText["sshAgentPromptBehaviorAlways"]),
                               .init(.never, BWText["sshAgentPromptBehaviorNever"]),
                               .init(.rememberUntilLock, BWText["sshAgentPromptBehaviorRememberUntilLock"])])
                .disabled(!settings.sshAgent.isEnabled)
        }
        .task { await preferences.defaultSSHAgent?.refresh() }
        OpenSSHSettings(model: model, toasts: state.toasts, editor: preferences.openSSHConfiguration)
    }

    private func changeDefaultSSHAgent(_ change: @escaping (DefaultSSHAgent) async -> Void) {
        guard let agent = preferences.defaultSSHAgent, !isChangingDefaultSSHAgent else { return }
        isChangingDefaultSSHAgent = true
        Task {
            defer { isChangingDefaultSSHAgent = false }
            await change(agent)
            preferences.defaultSSHAgentStatus = await agent.status
        }
    }

    private func shortcut(_ which: AppPreferences.Shortcut, title: String, isOn: Binding<Bool>, hint: String? = nil) -> some View {
        let shortcut = preferences.shortcut(which)
        return VStack(alignment: .leading, spacing: 6) {
            SettingsRow(title, hint: hint) {
                Button { state.editedShortcut = which } label: {
                    Text(shortcut.display).font(.system(size: 13, weight: .medium))
                        .frame(minWidth: 62, minHeight: 20)
                }
                .buttonStyle(.bordered)
                .help(BWText["editShortcut"])
                .accessibilityLabel(BWText["editShortcut"])
                .accessibilityValue(shortcut.display)
                Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if isOn.wrappedValue && !preferences.isAvailable(which) {
                Label(BWText["invalidShortcut"], systemImage: "exclamationmark.circle").foregroundStyle(.theme(.vaultDanger))
            }
        }
    }

    private func help(_ topic: HelpTopic, _ textKey: String, _ page: String) -> some View {
        Button { openHelp = topic } label: {
            Image(systemName: "questionmark.circle").font(.system(size: 15))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BWText["aboutThisSetting"])
        .help(BWText["aboutThisSetting"])
        .popover(isPresented: Binding(get: { openHelp == topic }, set: { if !$0 { openHelp = nil } })) {
            VStack(alignment: .leading, spacing: 10) {
                Text(BWText["aboutThisSetting"]).font(.headline)
                Text(BWText[textKey]).fixedSize(horizontal: false, vertical: true)
                if let url = URL(string: page) { Link(BWText["learnMore"], destination: url) }
            }
            .padding(18).frame(width: 320)
        }
    }
}
