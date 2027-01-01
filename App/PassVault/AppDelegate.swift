import AppKit
import DesignKit
import Engine
import EngineFakes
import EngineLive
import ServiceManagement
import VaultModel

/// The composition root. It creates the engine first and the clients after it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    private let launch: LaunchOptions
    private let model: AppModel
    /// The engine, for the clients that are no windows: the AutoFill extension asks it.
    private let engine: Engine
    private let flow: LogInFlow
    private let preferences: AppPreferences
    private let navigation = VaultNavigation()
    private var appUpdater: MacAppUpdater?
    private var mainWindow: MainWindowController?
    private var settingsWindow: SettingsWindowController?
    private var pendingCodeSetup: ItemDraft?
    private var codeSetupExpiry: Task<Void, Never>?
    private var statusItem: StatusItemController?
    private var quickAccess: QuickAccessPanelController?
    private var itemWindows: [QuickItemWindow] = []
    private var sshApprovalWindow: SSHApprovalWindowController?
    /// The app's side of the system's AutoFill. A test or picture run has none: it must not
    /// take the place of the app the user runs.
    private var autoFill: AutoFillController?
    /// The field the fake backend fills in place of a field of another app, for the smoke test.
    private var fakeActiveField: FakeActiveField?
    /// The SSH agent of a test or picture run: it has no socket, and the run asks through it
    /// what an SSH client would ask.
    private var fakeSSHAgent: FakeSSHAgent?
    /// The Keychain behind Touch ID of a test or picture run: it is none, so the run asks for
    /// no finger and leaves no key in the Keychain of the user.
    private var fakeBiometrics: FakeBiometricKeys?
    /// The server of the fake backend, which a test or a picture can hold half way through an upload.
    private var fakeServer: FakeServer?
    /// The shortcut of quick access. nil in test and picture runs, and when the system refuses it.
    private var quickAccessHotKey: GlobalHotKey?
    /// The shortcut that fills without the panel. nil while it is off, and as above.
    private var fillHotKey: GlobalHotKey?
    private var activityMonitor: Any?
    private var lastActivityNote = Date.distantPast

    override init() {
        let launch = LaunchOptions(arguments: CommandLine.arguments)
        self.launch = launch
        let isDevelopmentRun = launch.isDevelopmentRun
        flow = LogInFlow(defaults: isDevelopmentRun ? nil : .standard)
        let preferences = AppPreferences(defaults: isDevelopmentRun ? nil : .standard)
        preferences.isAppearanceFixed = launch.appearance != nil
        // The pictures of the reference were taken with the quick copy buttons on.
        if isDevelopmentRun { preferences.showsQuickCopyActions = true }
        if launch.startsInMenuBar { preferences.startsInMenuBar = true }
        self.preferences = preferences
        if !isDevelopmentRun {
            preferences.defaultSSHAgent = DefaultSSHAgent(path: UnixSSHAgentSocket.defaultPath) { [weak preferences] status in
                Task { @MainActor in preferences?.defaultSSHAgentStatus = status }
            }
        }
        // The engine exists from the start of the process, before and without any window.
        let ports: EnginePorts
        var notices: [EngineNotice] = []
        var fakeAccount: FakeAccount = launch.fakeAccountHasTwoStep ? .demoWithTwoStep : .demo
        #if DEBUG
        if launch.usesFakeBackend, launch.scene == "vault-performance" {
            fakeAccount = VaultPerformanceProbe.account
        }
        if launch.usesFakeBackend, launch.scene == "vault-empty" {
            fakeAccount.contents = .empty
        }
        if launch.usesFakeBackend, launch.scene == "vault-navigation" {
            fakeAccount.contents = NavigationSamples.vault
        }
        if launch.usesFakeBackend, let scene = launch.scene,
           ["quick-access-compact", "quick-access-single-vault"].contains(scene) {
            let multiple = launch.scene == "quick-access-compact"
            fakeAccount.contents = VaultContents(items: [
                VaultItemSummary(id: "quick-personal", type: .login, name: "Example Shop", subtitle: "alex@example.test",
                                 fields: [.username, .password, .verificationCode, .website], websites: [.init(address: "https://shop.example.test")]),
                VaultItemSummary(id: "quick-work", type: .login, name: "Example Shop · práce", subtitle: "alex.work@example.test",
                                 fields: [.username, .password, .website], websites: [.init(address: "https://shop.example.test")],
                                 organizationID: multiple ? "quick-work-vault" : nil),
                VaultItemSummary(id: "quick-admin", type: .login, name: "Example Shop · admin", subtitle: "admin@example.test",
                                 fields: [.username, .password, .verificationCode, .website], websites: [.init(address: "https://shop.example.test")]),
            ], folders: [], organizations: multiple ? [VaultOrganization(id: "quick-work-vault", name: "Práce")] : [])
        }
        #endif
        if launch.usesFakeBackend {
            let fake = EnginePorts.fake(fakeAccount)
            var fakePorts = fake.ports
            if launch.scene == "auth-feedback" {
                fakePorts.crypto = FakeCrypto(authenticationDelay: .seconds(5))
            } else if launch.scene == "vault-opening" {
                fakePorts.crypto = FakeCrypto(authenticationDelay: .milliseconds(350))
            }
            // The check of filling writes into its fixture app through the real port.
            if launch.runsFillCheck { fakePorts.activeField = MacActiveField() }
            ports = fakePorts
            fakeActiveField = fake.handles.activeField
            fakeSSHAgent = fake.handles.sshAgent
            fakeBiometrics = fake.handles.biometrics
            fakeServer = fake.handles.server
        } else {
            // Test and picture runs keep the account in memory, so they never touch the user's session.
            var store: any AccountStorePort = InMemoryAccountStore()
            if !isDevelopmentRun {
                do {
                    store = try FileAccountStore.applicationStore()
                } catch {
                    // Without its folder the app still works, but forgets the log-in at its end.
                    notices.append(.storeUnavailable)
                }
            }
            // A test or picture run asks no outside service.
            let leaks: any PasswordLeaksPort = isDevelopmentRun ? FakePasswordLeaks() : PwnedPasswords()
            // A test or picture run looks at no field of another app and writes into none.
            let activeField: any ActiveFieldPort = isDevelopmentRun ? NoActiveField() : MacActiveField()
            // And it leaves no entry in the store of the system's AutoFill.
            let identities: any CredentialIdentitiesPort = isDevelopmentRun ? NoCredentialIdentities() : SystemCredentialIdentities()
            // And it makes no socket in the home folder of the user.
            let withoutSocket = FakeSSHAgent()
            if isDevelopmentRun { fakeSSHAgent = withoutSocket }
            let sshAgent: any SSHAgentPort = isDevelopmentRun
                ? withoutSocket : UnixSSHAgentSocket(defaultAgent: preferences.defaultSSHAgent)
            // And it asks for no finger and keeps no key in the Keychain of the user.
            let withoutKeychain = FakeBiometricKeys()
            if isDevelopmentRun { fakeBiometrics = withoutKeychain }
            let biometrics: any BiometricKeysPort = isDevelopmentRun ? withoutKeychain : KeychainBiometricKeys()
            // The signature of an app the user chose is read in every run: it changes nothing.
            ports = EnginePorts(server: VaultwardenServer(), crypto: BitwardenCrypto(), store: store,
                                systemEvents: MacSystemEvents(), clipboard: MacClipboard(), leaks: leaks,
                                activeField: activeField, identities: identities, sshAgent: sshAgent,
                                appSignatures: MacAppSignatures(), biometrics: biometrics,
                                avatars: isDevelopmentRun ? NoAccountAvatars() : Gravatar())
        }
        #if DEBUG
        // The scene "notices" shows what the window says about each of them.
        if launch.scene == "notices" { notices = [.sessionExpired, .storedAccountUnreadable, .storedSettingsUnreadable] }
        if launch.scene == "security-notices" { notices = [.serverRequiresHTTPS, .storedSettingsUnreadable] }
        #endif
        let engine: Engine
        #if DEBUG
        if launch.usesFakeBackend, launch.scene?.hasPrefix("ssh-approval") == true {
            engine = Engine(ports: ports, clock: SSHApprovalPreviewClock(), notices: notices)
        } else { engine = Engine(ports: ports, notices: notices) }
        #else
        engine = Engine(ports: ports, notices: notices)
        #endif
        self.engine = engine
        model = AppModel(engine: engine, prefill: launch.usesFakeBackend ? fakeAccount : nil)
        if !isDevelopmentRun { autoFill = AutoFillController(engine: engine) }
        BWText.configure { settings in
            // The command line wins over the chosen language; without both, the system language stays.
            if let language = launch.language ?? preferences.language, BWText.supportedLanguages.contains(language) {
                settings.language = language
            }
            if let productName = launch.productName { settings.productName = productName }
        }
        super.init()
        model.onVaultOpened = { [weak self] in self?.presentCodeSetup() }
        if let server = launch.server { flow.serverURL = server }
        model.onVaultClosed = { [navigation] in navigation.closeItemViews() }
        navigation.sideNavigation = SideNavigationSize(saved: preferences.sideNavigationWidth.map { CGFloat($0) })
        navigation.onSideNavigationWidthChosen = { [preferences] width in preferences.sideNavigationWidth = Double(width) }
        if let defaultAgent = preferences.defaultSSHAgent {
            Task { [model] in
                await defaultAgent.prepareForLaunch()
                model.start()
            }
        } else {
            model.start()
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if preferences.shouldStartInMenuBar { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if preferences.defaultSSHAgent != nil {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshDefaultSSHAgent(_:)),
                                                               name: NSWorkspace.didWakeNotification, object: nil)
        }
        if let appearance = launch.appearance {
            NSApp.appearance = NSAppearance(named: appearance)
        } else {
            preferences.applyTheme()
        }
        let mainWindow = MainWindowController(model: model, flow: flow, navigation: navigation, preferences: preferences,
                                              size: launch.windowSize, remembersFrame: !launch.isDevelopmentRun)
        let settingsWindow = SettingsWindowController(model: model, preferences: preferences, remembersFrame: !launch.isDevelopmentRun)
        self.settingsWindow = settingsWindow
        navigation.afterCopy = { [preferences, weak mainWindow] in
            if preferences.minimizesOnCopy { mainWindow?.window.miniaturize(nil) }
        }
        // Quick access shows an item in the main window: all items, no search, the item open.
        let quickAccess = QuickAccessPanelController(model: model, showMainWindow: { [weak self] in
            self?.showMainWindow(nil)
        }, openItem: { [weak self, navigation] id in
            navigation.leaveForm {
                navigation.itemForm = nil
                navigation.sendForm = nil
                navigation.page = .vault
                navigation.clearFilters()
                navigation.search = ""
                navigation.openItemID = id
            }
            self?.showMainWindow(nil)
        }, openItemWindow: { [weak self] id in
            guard let self, model.state.session.isUnlocked else { return }
            let window = QuickItemWindow(model: model, itemID: id)
            window.sharingType = preferences.allowsScreenshots ? .readOnly : .none
            window.didClose = { [weak self] closed in self?.itemWindows.removeAll { $0 === closed } }
            itemWindows.append(window)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }, inMainWindow: { [weak self, model, navigation] action in
            action(ItemActions(model: model, navigation: navigation))
            self?.showMainWindow(nil)
        })
        self.quickAccess = quickAccess
        // A lock or a logout also ends what the panel had open.
        model.onVaultClosed = { [weak self, navigation, weak quickAccess] in
            if let window = self?.settingsWindow?.window, window.contentViewController != nil { window.close() }
            navigation.closeItemViews()
            quickAccess?.navigation.closeItemViews()
            quickAccess?.state.reset()
            for window in self?.itemWindows ?? [] { window.close() }
        }
        let sshApprovalWindow = SSHApprovalWindowController(model: model, preferences: preferences)
        self.sshApprovalWindow = sshApprovalWindow
        model.onSSHStateChanged = { [weak sshApprovalWindow] in sshApprovalWindow?.update() }
        sshApprovalWindow.update()
        let statusItem = StatusItemController(opensWindowOnLeftClick: { [preferences] in preferences.opensWindowOnLeftClick },
                                              handleWindow: { [weak self, weak quickAccess] action in
                                                  quickAccess?.close()
                                                  self?.handleStatusWindow(action)
                                              },
                                              showQuickAccess: { [weak quickAccess] in quickAccess?.show() },
                                              autofill: { [weak quickAccess] in quickAccess?.fillFromShortcut() },
                                              lockVault: { [weak self] in self?.lockVault(nil) },
                                              openSettings: { [weak self, weak quickAccess] in
                                                  quickAccess?.close()
                                                  self?.openSettings(nil)
                                              },
                                              isUnlocked: { [weak model] in model?.state.session.isUnlocked == true })
        // A test or picture run takes no key combination from the other apps of the user.
        if !launch.usesFakeBackend, !launch.runsSmokeTest, launch.scene == nil {
            preferences.onQuickAccessShortcutChanged = { [weak self] in self?.takeQuickAccessShortcut() }
            preferences.canTakeShortcut = { [weak self] shortcut in self?.canTake(shortcut) ?? false }
            takeQuickAccessShortcut()
            preferences.onFillShortcutChanged = { [weak self] in self?.takeFillShortcut() }
            takeFillShortcut()
        }
        // The windows can be kept out of screenshots and remote sessions.
        preferences.onAllowsScreenshotsChanged = { [weak self] in self?.applyScreenshotSetting() }
        if !launch.usesFakeBackend, !launch.runsSmokeTest, launch.scene == nil {
            // "Open at login": the system keeps the app among the items it opens.
            preferences.isOpenAtLoginOn = SMAppService.mainApp.status == .enabled
            preferences.setOpenAtLogin = { [weak self] isOn in
                do {
                    if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    self?.navigation.toasts.show(.error, message: BWText["errorOccurred"])
                }
                self?.preferences.isOpenAtLoginOn = SMAppService.mainApp.status == .enabled
            }
        }
        if let autoFill {
            // The switch of the settings: the system's AutoFill takes its logins from PassVault.
            refreshAutoFillStatus()
            preferences.setAutoFillOn = { [weak self] isOn in
                Task {
                    await autoFill.setOn(isOn)
                    self?.refreshAutoFillStatus()
                }
            }
            preferences.openAutoFillSettings = { autoFill.openSystemSettings() }
            Task { await autoFill.start() }
        }
        self.mainWindow = mainWindow
        let opensCodeSetup = pendingCodeSetup != nil
        presentCodeSetup()
        applyScreenshotSetting()
        self.statusItem = statusItem
        // "Keep running in the background": the menu bar item is there only with it, and
        // without it closing the window quits the app, as in the reference.
        statusItem.isShown = preferences.runsInBackground
        preferences.onRunsInBackgroundChanged = { [weak self] in
            guard let self else { return }
            self.statusItem?.isShown = self.preferences.runsInBackground
        }
        for window in [mainWindow.window, settingsWindow.window] {
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                                   queue: .main) { [weak self] _ in
                // A close and a reopen can occur in the same event loop turn.
                DispatchQueue.main.async { [weak self] in
                    self?.updateActivationAfterHidingWindow()
                }
            }
        }
        #if !DEBUG
        if !launch.isDevelopmentRun {
            appUpdater = MacAppUpdater(prepare: { [weak self] in
                guard let self else { return false }
                let navigations = [self.navigation, self.quickAccess?.navigation].compactMap { $0 }
                guard !navigations.contains(where: {
                    $0.itemForm != nil || $0.sendForm != nil || $0.isImporting || $0.isExporting
                }) else {
                    self.showUpdateBlocked()
                    return false
                }
                do {
                    try await self.engine.prepareForAppUpdate()
                    await self.engine.clearPendingClipboard()
                    return true
                } catch {
                    self.showUpdateBlocked()
                    return false
                }
            }, recover: { [engine] in
                await engine.resumeAfterAppUpdate()
            })
            preferences.updater = appUpdater
        }
        #endif
        NSApp.mainMenu = MainMenu.build(delegate: self)
        mainWindow.window.level = preferences.isAlwaysOnTop ? .floating : .normal
        installActivityMonitor()
        if !preferences.shouldStartInMenuBar || opensCodeSetup || !statusItem.isInstalled
            || !statusItem.isShown || NSApp.activationPolicy() != .accessory {
            mainWindow.show()
        }

        #if DEBUG
        if launch.runsFillCheck {
            FillCheck(model: model).run()
        } else if launch.runsSmokeTest {
            SmokeTest(model: model, navigation: navigation, mainWindow: mainWindow, settingsWindow: settingsWindow,
                      statusItem: statusItem,
                      quickAccess: quickAccess, autoFill: EngineAnswers(engine: engine), preferences: preferences,
                      fakeActiveField: fakeActiveField, fakeSSHAgent: fakeSSHAgent, fakeBiometrics: fakeBiometrics, fakeServer: fakeServer,
                      sshApprovalWindow: sshApprovalWindow).run()
        } else if let scene = launch.scene {
            SceneDriver(model: model, flow: flow, navigation: navigation, mainWindow: mainWindow,
                        settingsWindow: settingsWindow, quickAccess: quickAccess,
                        autoFill: EngineAnswers(engine: engine), fakeSSHAgent: fakeSSHAgent, preferences: preferences,
                        fakeBiometrics: fakeBiometrics, fakeServer: fakeServer, fakeActiveField: fakeActiveField,
                        sshApprovalWindow: sshApprovalWindow)
                .open(scene)
        }
        #endif
    }

    /// Takes the shortcut of quick access from the system, after it gave back the one it had.
    /// While a new one is typed in the settings none is taken. When another app has the
    /// shortcut, the settings say so.
    private func takeQuickAccessShortcut() {
        quickAccessHotKey?.release()
        quickAccessHotKey = nil
        guard preferences.isQuickAccessShortcutOn else {
            preferences.isQuickAccessShortcutAvailable = true
            return
        }
        guard !preferences.isRecordingShortcut else { return }
        quickAccessHotKey = GlobalHotKey(preferences.quickAccessShortcut) { [weak self] in self?.quickAccess?.toggle() }
        preferences.isQuickAccessShortcutAvailable = quickAccessHotKey != nil
    }

    /// A window that may not be captured is left out of screenshots and remote sessions.
    private func applyScreenshotSetting() {
        let sharing: NSWindow.SharingType = preferences.allowsScreenshots ? .readOnly : .none
        mainWindow?.window.sharingType = sharing
        settingsWindow?.window.sharingType = sharing
        quickAccess?.window.sharingType = sharing
        for window in itemWindows { window.sharingType = sharing }
        sshApprovalWindow?.window?.sharingType = sharing
    }

    /// The same for the shortcut that fills, which is taken only while the user has it on.
    private func takeFillShortcut() {
        fillHotKey?.release()
        fillHotKey = nil
        guard preferences.isFillShortcutOn else {
            preferences.isFillShortcutAvailable = true
            return
        }
        guard !preferences.isRecordingShortcut else { return }
        fillHotKey = GlobalHotKey(preferences.fillShortcut) { [weak self] in self?.quickAccess?.fillFromShortcut() }
        preferences.isFillShortcutAvailable = fillHotKey != nil
    }

    /// Whether the system gives PassVault this shortcut: it is taken and given back at once.
    /// The one in use is given back first; it is taken again when the dialog closes.
    private func canTake(_ shortcut: BWKeyShortcut) -> Bool {
        quickAccessHotKey?.release()
        quickAccessHotKey = nil
        guard let probe = GlobalHotKey(shortcut, action: {}) else { return false }
        probe.release()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            if let appUpdater, !(await appUpdater.prepareForTermination()) {
                sender.reply(toApplicationShouldTerminate: false)
                return
            }
            await preferences.defaultSSHAgent?.prepareForQuit()
            await engine.clearPendingClipboard()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// The window handles the user's background-mode preference when it closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshDefaultSSHAgent(notification)
        // The user may come back from the settings of the system, where the agent is allowed.
        autoFill?.startIfNeeded()
        refreshAutoFillStatus()
        if preferences.setOpenAtLogin != nil { preferences.isOpenAtLoginOn = SMAppService.mainApp.status == .enabled }
    }

    @objc private func refreshDefaultSSHAgent(_ notification: Notification) {
        guard let agent = preferences.defaultSSHAgent, preferences.defaultSSHAgentStatus.isEnforced else { return }
        Task { await agent.refreshIfEnforced() }
    }

    private func refreshAutoFillStatus() {
        guard let autoFill else { return }
        Task { preferences.isAutoFillOn = await autoFill.isOn }
    }

    private func handleStatusWindow(_ action: StatusItemController.WindowAction) {
        guard let mainWindow else { return }
        // Only the explicit Show command needs to wait for native menu tracking to finish.
        if action == .show {
            DispatchQueue.main.async { mainWindow.showFromStatusMenu() }
            return
        }
        let window = mainWindow.window
        if preferences.runsInBackground, !NSApp.isHidden, window.isVisible, window.isOnActiveSpace,
           !window.isMiniaturized, window.attachedSheet == nil {
            // Hiding must bypass the close/discard flow for an unfinished edit.
            window.orderOut(nil)
            updateActivationAfterHidingWindow()
        } else {
            mainWindow.showFromStatusMenu()
        }
    }

    private func updateActivationAfterHidingWindow() {
        guard let main = mainWindow?.window, let settings = settingsWindow?.window,
              !main.isVisible, !main.isMiniaturized, !settings.isVisible, !settings.isMiniaturized else { return }
        if preferences.runsInBackground {
            NSApp.setActivationPolicy(.accessory)
        } else if navigation.itemForm?.isDirty == true || navigation.sendForm?.isDirty == true {
            // Background mode can be disabled in Settings while an editor is hidden.
            mainWindow?.show()
        } else {
            NSApp.terminate(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        mainWindow?.show()
        return false
    }

    // MARK: Menu actions

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.count == 1, let url = urls.first, url.absoluteString.utf8.count <= 4096,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "otpauth", parts.host?.lowercased() == "totp",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let query = parts.queryItems else { return }
        let secrets = query.filter { $0.name == "secret" }
        guard secrets.count == 1, let secret = secrets[0].value,
              secret.range(of: #"^[A-Za-z2-7]+=*\z"#, options: .regularExpression) != nil else { return }
        let label = parts.path.dropFirst().split(separator: ":", maxSplits: 1).map(String.init)
        guard let first = label.first else { return }
        let issuer = query.first { $0.name == "issuer" }?.value
        var draft = ItemDraft(new: .login)
        draft.name = issuer.flatMap { $0.isEmpty ? nil : $0 } ?? first
        draft.content = .login(.init(username: label.last ?? "", verificationKey: url.absoluteString))
        pendingCodeSetup = draft
        codeSetupExpiry?.cancel()
        codeSetupExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(300)) } catch { return }
            self?.pendingCodeSetup = nil
        }
        mainWindow?.show()
        presentCodeSetup()
    }

    private func presentCodeSetup() {
        guard mainWindow != nil, model.state.session.isUnlocked, let draft = pendingCodeSetup else { return }
        pendingCodeSetup = nil
        codeSetupExpiry?.cancel()
        codeSetupExpiry = nil
        navigation.leaveForm { [navigation] in
            navigation.closeItemViews()
            navigation.page = .vault
            navigation.clearFilters()
            let form = ItemForm(mode: .new, draft: ItemDraft(new: .login))
            form.draft.name = draft.name
            if case .login(let incoming) = draft.content, case .login(var login) = form.draft.content {
                login.username = incoming.username
                login.verificationKey = incoming.verificationKey
                form.draft.content = .login(login)
            }
            navigation.itemForm = form
        }
    }

    @objc func showMainWindow(_ sender: Any?) {
        mainWindow?.show()
    }

    /// The settings belong to an unlocked account, as in the reference.
    @objc func openSettings(_ sender: Any?) {
        guard model.state.session.isUnlocked else { return }
        settingsWindow?.show()
    }

    @objc func lockVault(_ sender: Any?) {
        Task { await model.lock() }
    }

    /// The reference asks first: "log out", "are you sure you want to log out?".
    @objc func logOut(_ sender: Any?) {
        guard model.state.session.account != nil,
              confirm(title: BWText["logOut"], text: BWText["logOutConfirmation"], accept: BWText["logOut"], decline: BWText["cancel"])
        else { return }
        Task {
            do { try await model.logOut() } catch {
                navigation.toasts.show(.error, title: BWText["logOut"], message: BWText["unexpectedError"])
            }
        }
    }

    /// "Sync now": the toast says how it went, as in the reference.
    @objc func syncVault(_ sender: Any?) {
        Task {
            do {
                try await model.sync()
                navigation.toasts.show(.success, message: BWText["syncingComplete"])
            } catch {
                navigation.toasts.show(.error, message: BWText["syncingFailed"])
            }
        }
    }

    @objc func copyUsername(_ sender: Any?) {
        copyFromOpenItem(.username, labelKey: "username")
    }

    @objc func copyPassword(_ sender: Any?) {
        copyFromOpenItem(.password, labelKey: "password")
    }

    @objc func copyVerificationCode(_ sender: Any?) {
        copyFromOpenItem(.verificationCode, labelKey: "verificationCodeTotp")
    }

    /// `copyValue` of vault.component.ts: a field of the item whose panel is open. Nothing happens
    /// without an open item or without that field. The password and the verification code of an
    /// item that asks for the master password wait for it; the toast is of the kind "info".
    private func copyFromOpenItem(_ field: ItemField, labelKey: String) {
        let navigation = (NSApp.keyWindow as? QuickItemWindow)?.itemNavigation ?? self.navigation
        guard let id = navigation.openItemID, let item = model.state.vault.items.first(where: { $0.id == id }),
              item.fields.contains(field) else { return }
        let copy = { @MainActor [model, navigation] in
            _ = Task {
                guard (try? await model.copy(field, of: id)) != nil else { return }
                navigation.toasts.show(.info, message: BWText["valueCopied", BWText[labelKey]])
                navigation.afterCopy?()
            }
        }
        if field == .username {
            copy()
        } else {
            navigation.perform(on: item, copy)
        }
    }

    @objc func newLogin(_ sender: Any?) { openNewItem(.login) }
    @objc func newCard(_ sender: Any?) { openNewItem(.card) }
    @objc func newIdentity(_ sender: Any?) { openNewItem(.identity) }
    @objc func newNote(_ sender: Any?) { openNewItem(.secureNote) }
    @objc func newSSHKey(_ sender: Any?) { openNewItem(.sshKey) }

    @objc func openGenerator(_ sender: Any?) {
        guard model.state.session.isUnlocked else { return }
        mainWindow?.show()
        navigation.openGenerator(model)
    }

    /// The empty form of a new item in the main window.
    private func openNewItem(_ type: ItemType) {
        guard model.state.session.isUnlocked else { return }
        mainWindow?.show()
        ItemActions(model: model, navigation: navigation).add(type)
    }

    @objc func openGeneratorHistory(_ sender: Any?) {
        guard model.state.session.isUnlocked else { return }
        mainWindow?.show()
        navigation.showsGeneratorHistory = true
    }

    @objc func newFolder(_ sender: Any?) {
        guard model.state.session.isUnlocked else { return }
        mainWindow?.show()
        navigation.folderDialog = .add
    }

    @objc func searchVault(_ sender: Any?) {
        mainWindow?.show()
        navigation.searchFocusRequest += 1
    }

    /// "Hide to menu bar": the window goes, the app and its engine stay.
    @objc func hideToMenuBar(_ sender: Any?) {
        mainWindow?.close()
    }

    @objc func toggleAlwaysOnTop(_ sender: Any?) {
        preferences.isAlwaysOnTop.toggle()
        mainWindow?.window.level = preferences.isAlwaysOnTop ? .floating : .normal
        settingsWindow?.window.level = preferences.isAlwaysOnTop ? .floating : .normal
    }

    /// The reference sends the user to the web app for both, after a question.
    @objc func changeMasterPassword(_ sender: Any?) {
        if confirm(title: BWText["continueToWebApp"], text: BWText["changeMasterPasswordOnWebConfirmation"],
                   accept: BWText["continue"], decline: BWText["cancel"]) {
            openWebVault(sender)
        }
    }

    /// "Import" and "export" of the file menu: their dialogs in the main window.
    @objc func importVault(_ sender: Any?) {
        mainWindow?.show()
        navigation.isImporting = true
    }

    @objc func exportVault(_ sender: Any?) {
        mainWindow?.show()
        navigation.isExporting = true
    }

    /// "Fingerprint phrase" of the account menu: the dialog with the five words.
    @objc func showFingerprintPhrase(_ sender: Any?) {
        Task {
            guard let words = try? await model.fingerprintPhrase() else { return }
            mainWindow?.show()
            navigation.fingerprintPhrase = words
        }
    }

    @objc func openTwoStepLogin(_ sender: Any?) {
        if confirm(title: BWText["twoStepLogin"], text: BWText["twoStepLoginConfirmation"],
                   accept: BWText["yes"], decline: BWText["no"]) {
            openWebVault(sender)
        }
    }

    /// The web vault of the account's server, or of the server chosen for the log-in.
    @objc func openWebVault(_ sender: Any?) {
        guard let url = webVaultURL else { return }
        NSWorkspace.shared.open(url)
    }

    private var webVaultURL: URL? {
        guard let url = model.state.session.account?.serverURL ?? flow.serverURL,
              VaultServerURL.accepts(url) else { return nil }
        return url
    }

    private func confirm(title: String, text: String, accept: String, decline: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: accept)
        alert.addButton(withTitle: decline)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showUpdateBlocked() {
        let alert = NSAlert()
        alert.messageText = BWText["checkForUpdates"]
        alert.informativeText = BWText["honkpassUpdateFinishWork"]
        alert.addButton(withTitle: BWText["ok"])
        alert.runModal()
    }

    /// An item is enabled by the state of the engine, as the reference enables it by "locked",
    /// "lockable" and "authenticated". An item without an action never gets here and stays disabled.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let isUnlocked = model.state.session.isUnlocked
        switch menuItem.action {
        case #selector(openSettings(_:)), #selector(lockVault(_:)), #selector(syncVault(_:)), #selector(searchVault(_:)),
             #selector(copyUsername(_:)), #selector(copyPassword(_:)), #selector(copyVerificationCode(_:)),
             #selector(changeMasterPassword(_:)), #selector(openTwoStepLogin(_:)), #selector(showFingerprintPhrase(_:)),
             #selector(importVault(_:)), #selector(exportVault(_:)),
             #selector(newLogin(_:)), #selector(newCard(_:)), #selector(newIdentity(_:)), #selector(newNote(_:)),
             #selector(newFolder(_:)), #selector(newSSHKey(_:)), #selector(openGenerator(_:)),
             #selector(openGeneratorHistory(_:)):
            return isUnlocked
        case #selector(logOut(_:)):
            return model.state.session.account != nil
        case #selector(openWebVault(_:)):
            return webVaultURL != nil
        case #selector(hideToMenuBar(_:)):
            return mainWindow?.isVisible == true
        case #selector(toggleAlwaysOnTop(_:)):
            menuItem.state = preferences.isAlwaysOnTop ? .on : .off
            return true
        default:
            return true
        }
    }

    /// "Lock vault" and "log out" list the account by its email, as the reference lists every account.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.identifier == MainMenu.lockMenuIdentifier || menu.identifier == MainMenu.logOutMenuIdentifier else { return }
        menu.removeAllItems()
        guard let account = model.state.session.account else { return }
        let action = menu.identifier == MainMenu.lockMenuIdentifier ? #selector(lockVault(_:)) : #selector(logOut(_:))
        menu.addItem(NSMenuItem(title: account.email, action: action, keyEquivalent: ""))
    }

    // MARK: User activity

    /// Keyboard and mouse use inside PassVault restarts the inactivity timeout, at most once a second.
    private func installActivityMonitor() {
        activityMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, Date().timeIntervalSince(self.lastActivityNote) > 1 else { return }
                self.lastActivityNote = Date()
                Task { await self.model.noteUserActivity() }
            }
            return event
        }
    }
}
