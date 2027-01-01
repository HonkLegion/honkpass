import AppKit
import DesignKit
import Engine
import SwiftUI
import VaultModel

/// The vault keeps search and item actions accessible even when only the inspector fits.
struct VaultScreen: View {
    let model: AppModel
    @Bindable var navigation: VaultNavigation
    let preferences: AppPreferences
    let account: Account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    @State private var hoveredRowID: String?
    @FocusState private var focusedRowID: String?
    /// The list is higher than its area: its scrollbar takes room beside the table.
    @State private var listScrolls = false
    @State private var pointerInSidebar = false
    @State private var previewsSidebar = false
    @State private var previewFoldersOpen = false
    @State private var previewCollectionsOpen = false
    @State private var accountMenuOpen = false
    @State private var trackingScopeMenu = false
    /// Keep the column until its outgoing transition ends. A new presentation replaces the token.
    @State private var panelSpaceReservation: UUID?
    @State private var panelOpacity = 1.0
    @State private var presentedPanel: PanelContent?

    private enum PanelID: Equatable {
        case item(String), editor(ObjectIdentifier), send(ObjectIdentifier)
    }

    private enum PanelContent {
        case item(String), editor(ItemForm), send(SendForm)

        var id: PanelID {
            switch self {
            case .item(let id): .item(id)
            case .editor(let form): .editor(ObjectIdentifier(form))
            case .send(let form): .send(ObjectIdentifier(form))
            }
        }
    }

    private var activePanel: PanelContent? {
        if let form = navigation.sendForm { return .send(form) }
        if let form = navigation.itemForm { return .editor(form) }
        return navigation.openItemID.map(PanelContent.item)
    }

    var vault: VaultContents { model.state.vault }
    private var hasPanel: Bool {
        navigation.openItemID != nil || navigation.itemForm != nil || navigation.sendForm != nil
    }
    private var panelAnimation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.22) }
    private var panelTransition: AnyTransition {
        .asymmetric(insertion: panelSpaceReservation == nil ? .opacity : .move(edge: .trailing).combined(with: .opacity),
                    removal: .opacity)
    }
    @State private var showsResults = false
    @State private var resultID: String?

    @State private var details = DetailMatches()

    var body: some View {
        let key = DetailMatches.Key(navigation.page == .vault ? navigation.search : "", model: model)
        let results: VaultSearchResults = if navigation.page != .vault || showsDirectory {
            VaultSearchResults(rows: [])
        } else if preferences.usesNewVaultLayout && !navigation.searching {
            VaultSearchResults(rows: vault.items(in: navigation.filter, owner: navigation.owner,
                                                  sort: navigation.sort, filters: navigation.browsing.filters))
        } else {
            vault.searchResults(navigation.search, preferred: searchPreference, owner: navigation.owner,
                                openID: navigation.searchOriginID, filters: navigation.activeFilters,
                                sort: navigation.sort, detailScores: details.scores(for: key))
        }
        let rows = results.rows
        return GeometryReader { geometry in
            let room = geometry.size.width
            let preferred = navigation.page == .vault
                ? BWLayout.inspectorWidth(window: room, sidebar: navigation.sideNavigation.width)
                : BWLayout.drawerMaxWidth
            let wanted = hasPanel || panelSpaceReservation != nil ? preferred : 0
            let layout = BWLayout(window: room, size: navigation.sideNavigation, drawer: wanted)
            let panelWidth = layout.drawer
            let mainWidth = layout.main + panelWidth * (1 - panelOpacity)
            let compact = layout.main == 0
            VStack(spacing: 0) {
                if compact && navigation.page == .sends {
                    HStack {
                        Button {
                            navigation.leaveForm { navigation.sendForm = nil }
                        } label: { Label(BWText["send"], systemImage: "chevron.left") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.theme(.vaultSymbol))
                        Spacer()
                        VaultNewButton(model: model, navigation: navigation)
                    }
                    .padding(.leading, Metric.windowButtonsWidth + 40).padding(.trailing, 16)
                    .frame(height: Metric.windowStripHeight)
                    .background { WindowDragRegion() }
                } else if compact {
                    compactHeader(rows)
                        .opacity(panelOpacity)
                        .allowsHitTesting(hasPanel)
                        .transition(.identity)
                }
                columns(layout, results: results, mainWidth: mainWidth, panelWidth: compact ? room : panelWidth, compact: compact)
            }
            .background {
                if compact {
                    VaultWindowBackground()
                } else {
                    VaultSidebarBackdrop()
                }
            }
            .overlay(alignment: .topTrailing) {
                if compact && hasPanel && showsResults { resultsOverlay(results) }
            }
            // Animate intentional toggles, not the automatic fit after replacing a compact inspector.
            .animation(panelAnimation, value: navigation.sideNavigation.preference)
            .environment(\.bwWindowWidth, geometry.size.width)
            .onChange(of: activePanel?.id, initial: true) {
                if let activePanel {
                    presentedPanel = activePanel
                    panelSpaceReservation = UUID()
                    withAnimation(panelAnimation) { panelOpacity = 1 }
                } else {
                    dismissResults()
                    let reservation = panelSpaceReservation
                    let dismissal = compact && !reduceMotion ? Animation.easeIn(duration: 0.14) : panelAnimation
                    withAnimation(dismissal, completionCriteria: .removed) {
                        panelOpacity = 0
                    } completion: {
                        guard !hasPanel, panelSpaceReservation == reservation else { return }
                        panelSpaceReservation = nil
                        presentedPanel = nil
                    }
                }
            }
            // A navigation that the user opened where it has no column: it lies over the
            // content, on the backdrop of a dialog, and a click on the backdrop closes it.
            .overlay(alignment: .leading) {
                if layout.navigationOverlays {
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(.theme(.bgOverlay))
                            .contentShape(Rectangle())
                            .onTapGesture { navigation.sideNavigation.toggle() }
                        sideNavigation
                            .frame(width: min(navigation.sideNavigation.displayWidth, geometry.size.width))
                            .overlay(alignment: .trailing) { SideNavigationResizeHandle(size: $navigation.sideNavigation) }
                    }
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .animation(panelAnimation, value: layout.navigationOverlays)
            .overlay(alignment: .topLeading) {
                toggle
                    .padding(.leading, Metric.windowButtonsWidth)
                    .frame(height: Metric.windowStripHeight)
            }
            // The navigation is fitted again when the window, the panel or its own width changes.
            .onChange(of: [room, wanted, navigation.sideNavigation.width], initial: true) {
                navigation.sideNavigation.fit(window: room, drawer: wanted)
            }
            .onChange(of: !compact && mainWidth > 0) { wasVisible, isVisible in
                // During dismissal the computed width grows before the list replaces the compact header.
                if !wasVisible, isVisible, navigation.page == .vault { navigation.searchFocusRequest += 1 }
            }
            .onChange(of: compact) { showsResults = false }
        }
        .onChange(of: preferences.usesNewVaultLayout) {
            navigation.adaptFilters(toNewLayout: preferences.usesNewVaultLayout)
        }
        .task(id: key) { await details.update(key, model: model) }
    }

    private func columns(_ layout: BWLayout, results: VaultSearchResults, mainWidth: CGFloat, panelWidth: CGFloat, compact: Bool) -> some View {
        let rows = results.rows
        return HStack(spacing: 0) {
            if compact {
                EmptyView()
            } else if layout.navigationOverlays {
                // The place of the rail, under the navigation that lies over the content.
                Color.clear.frame(width: layout.navigation)
            } else {
                sidebarColumn(width: layout.navigation)
                    // Keep the entire rail, including its resize handle, below the window controls.
                    .padding(.top, navigation.isSideNavigationCollapsed
                             ? Metric.windowStripHeight - 8 : 0)
                    // The handle lies half over the main content.
                    .zIndex(1)
            }
            HStack(spacing: 0) {
                if mainWidth > 0 && !compact {
                    // Keep the search field mounted when switching pages so focus does
                    // not fall back to the sidebar resize handle.
                    GeometryReader { list in
                        VStack(spacing: 0) {
                            header(width: list.size.width, results: results)
                            if navigation.page == .sends {
                                SendList(model: model, navigation: navigation, width: list.size.width)
                            } else if showsDirectory {
                                folderDirectory
                            } else {
                                vaultList(rows, width: list.size.width)
                            }
                        }
                        .transaction { transaction in
                            if hasPanel || panelSpaceReservation != nil { transaction.animation = nil }
                        }
                    }
                    .frame(width: mainWidth)
                    .clipped()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                ZStack(alignment: .trailing) {
                    if let panel = activePanel ?? presentedPanel {
                        switch panel {
                        case .send(let form):
                            SendPanel(model: model, navigation: navigation, form: form)
                                .frame(width: panelWidth)
                                .id(ObjectIdentifier(form))
                        case .editor(let form):
                            ItemFormPanel(model: model, navigation: navigation, form: form)
                                .frame(width: panelWidth)
                                .id(ObjectIdentifier(form))
                                .transition(panelTransition)
                        case .item(let itemID):
                            ItemPanel(model: model, navigation: navigation, itemID: itemID, rows: rows, open: open)
                                .frame(width: panelWidth)
                                // Another item starts with everything hidden again.
                                .id(itemID)
                                .transition(panelTransition)
                        }
                    }
                }
                .animation(panelAnimation, value: navigation.itemForm != nil)
                .animation(panelAnimation, value: navigation.openItemID != nil)
                .frame(width: panelWidth)
                .frame(maxHeight: .infinity)
                .background {
                    if !compact { Color.theme(.vaultDetail) }
                }
                .overlay(alignment: .leading) {
                    if !compact {
                        Rectangle().fill(.separator)
                            .frame(width: 1 / displayScale)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .clipped()
                .offset(x: compact ? 0 : panelWidth * (1 - panelOpacity))
                .opacity(compact || navigation.page == .sends ? panelOpacity : 1)
                .allowsHitTesting(hasPanel)
            }
        }
    }

    // MARK: Side navigation

    /// Hover only changes the width of the glass, never the space reserved by BWLayout.
    private var previewAnimation: Animation? { reduceMotion ? nil : .smooth(duration: 0.24) }

    private func sidebarColumn(width: CGFloat) -> some View {
        let collapsed = navigation.isSideNavigationCollapsed
        let preview = collapsed && previewsSidebar
        let wantsPreview = collapsed && navigation.sideNavigation.preview == nil
            && (pointerInSidebar || (preview && (accountMenuOpen || trackingScopeMenu)))
        return sideNavigation
            .frame(width: preview ? navigation.sideNavigation.saved : width)
            .contentShape(Rectangle())
            .onHover { inside in pointerInSidebar = collapsed && inside }
            .overlay(alignment: .trailing) {
                if !preview { SideNavigationResizeHandle(size: $navigation.sideNavigation) }
            }
            .task(id: wantsPreview) {
                guard wantsPreview != previewsSidebar else { return }
                do {
                    try await Task.sleep(for: .milliseconds(wantsPreview ? 180 : 210))
                    try Task.checkCancellation()
                } catch { return }
                withAnimation(previewAnimation) {
                    previewsSidebar = wantsPreview
                }
            }
            .onChange(of: previewsSidebar) {
                if !previewsSidebar {
                    previewFoldersOpen = false
                    previewCollectionsOpen = false
                }
            }
            .onChange(of: collapsed) { resetPreview() }
            .onDisappear { resetPreview() }
            .frame(width: width, alignment: .leading)
    }

    private func resetPreview() {
        pointerInSidebar = false
        previewsSidebar = false
        trackingScopeMenu = false
    }

    private var toggle: some View {
        SidebarToggleButton(label: BWText["toggleSideNavigation"]) { navigation.sideNavigation.toggle() }
    }

    var ownerName: String {
        switch navigation.owner {
        case .all: BWText["allVaults"]
        case .user: BWText["myVault"]
        case .organization(let id): vault.organizations.first { $0.id == id }?.name ?? BWText["allVaults"]
        }
    }

    private var scope: some View {
        Menu {
            Picker(BWText["vault"], selection: Binding(get: { navigation.owner }, set: { select(owner: $0) })) {
                Text(BWText["allVaults"]).tag(VaultOwner.all)
                Text(BWText["myVault"]).tag(VaultOwner.user)
                ForEach(vault.organizations) { org in Text(org.name).tag(VaultOwner.organization(org.id)) }
            }
            .pickerStyle(.inline)
        } label: {
            if previewsSidebar {
                Text(ownerName).lineLimit(1).fontWeight(.semibold)
            } else {
                Label(ownerName, systemImage: "lock.square").lineLimit(1).fontWeight(.semibold)
            }
        }
        .menuStyle(.borderlessButton)
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            if previewsSidebar { trackingScopeMenu = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
            trackingScopeMenu = false
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
        .padding(.top, 1)
        .padding(.leading, previewsSidebar ? 0 : 12)
        .padding(.trailing, 12)
    }

    func groupTitle(_ key: String) -> some View {
        Group {
            if navigation.isSideNavigationCollapsed && !previewsSidebar {
                Divider().padding(.horizontal, 10)
            } else {
                Text(BWText[key]).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 19).padding(.top, 8)
            }
        }
        .frame(height: 30)
    }

    var onlyRail: Bool { navigation.isSideNavigationCollapsed && !previewsSidebar }

    private var sideNavigation: some View {
        let collapsed = onlyRail
        let counts = preferences.usesNewVaultLayout ? [:] : vault.sidebarCounts(owner: navigation.owner)
        let previewWidth = navigation.isSideNavigationCollapsed && previewsSidebar ? navigation.sideNavigation.saved : nil
        // Only the classic layout needs to reveal new rows when Send expands.
        let sendTarget = !preferences.usesNewVaultLayout && navigation.isSendListOpen && !navigation.isSideNavigationCollapsed
            ? BWScrollTarget(id: SendType.file) : nil
        return SideNavigation(isCollapsed: collapsed, previewWidth: previewWidth, scrollTarget: sendTarget) {
            if !navigation.isSideNavigationCollapsed {
                WindowDragRegion().frame(height: 47)
            }
            HStack(spacing: 0) {
                if navigation.isSideNavigationCollapsed {
                    NavItem(BWText["vault"], icon: .vault) { home() }
                        .environment(\.isSideNavigationCollapsed, true)
                        .frame(width: 43)
                }
                if !collapsed {
                    if preferences.usesNewVaultLayout { navigationTitle } else { scope }
                }
            }
            .frame(height: 37)
            .padding(.top, navigation.isSideNavigationCollapsed ? 10 : 0)
        } items: {
            if preferences.usesNewVaultLayout {
                vaultLinks
                groupTitle("send")
                sendFilters(depth: 0)
                groupTitle("tools")
            } else {
                filterItem("allItems", .grid, .allItems, counts)
                filterItem("favorites", .star, .favorites, counts)
                groupTitle("types")
                filterItem("typeLogin", .globe, .type(.login), counts)
                filterItem("cards", .creditCard, .type(.card), counts)
                filterItem("identities", .idCard, .type(.identity), counts)
                filterItem("notes", .stickyNote, .type(.secureNote), counts)
                filterItem("sshKeys", .key, .type(.sshKey), counts)
                locations
                Divider().padding(.horizontal, collapsed ? 10 : 18).padding(.vertical, 9)
                filterItem("archiveNoun", .archive, .archive)
                filterItem("trash", .trash, .trash)
                NavItem(BWText["send"], icon: .send,
                        isActive: navigation.page == .sends && (collapsed || !navigation.isSendListOpen),
                        chevron: navigation.isSendListOpen ? .open : .closed,
                        onToggle: { navigation.isSendListOpen.toggle() }) {
                    navigation.showSends(nil)
                }
                if navigation.isSendListOpen { sendFilters(depth: 1) }
            }
            NavItem(BWText["generator"], icon: .generator) {
                resetPreview()
                navigation.openGenerator(model)
            }
            if preferences.usesNewVaultLayout { managementLinks }
        } footer: {
            HStack(spacing: 2) {
                accountButton
                if !collapsed {
                    Button { Task { await model.lock() } } label: { Image(systemName: "lock").frame(width: 26, height: 28) }
                        .buttonStyle(.plain).help(BWText["lockVault"]).accessibilityLabel(BWText["lockVault"])
                }
            }
        }
    }

    @ViewBuilder private func sendFilters(depth: Int) -> some View {
        sendFilter("all", .send, nil, depth: depth)
        sendFilter("sendTypeText", .fileText, .text, depth: depth)
        sendFilter("sendTypeFile", .file, .file, depth: depth)
            .id(SendType.file)
    }

    private func sendFilter(_ key: String, _ icon: BWIcon, _ type: SendType?, depth: Int) -> some View {
        let title = onlyRail ? BWText["send"] + " · " + BWText[key] : BWText[key]
        return NavItem(title, icon: icon, depth: depth,
                       isActive: navigation.page == .sends && navigation.sendFilter == type) {
            navigation.showSends(type)
        }
    }

    /// A hover starts with closed groups so that the shortcut under the pointer stays in place.
    /// Opening a group here leaves the pinned sidebar's disclosure state intact.
    private func toggleLocation(_ pinned: Binding<Bool>, preview: Binding<Bool>) {
        if !navigation.isSideNavigationCollapsed {
            pinned.wrappedValue.toggle()
        } else if pointerInSidebar {
            withAnimation(previewAnimation) { previewsSidebar = true }
            preview.wrappedValue.toggle()
        } else {
            // Keyboard activation needs a panel that remains open without a pointer.
            navigation.sideNavigation.toggle()
            pinned.wrappedValue = true
        }
    }

    @ViewBuilder private var locations: some View {
        let rail = navigation.isSideNavigationCollapsed
        let foldersOpen = rail ? previewFoldersOpen : navigation.isFolderListOpen
        let collectionsOpen = rail ? previewCollectionsOpen : navigation.isCollectionListOpen
        let toggleFolders = { toggleLocation($navigation.isFolderListOpen, preview: $previewFoldersOpen) }
        let toggleCollections = { toggleLocation($navigation.isCollectionListOpen, preview: $previewCollectionsOpen) }
        groupTitle("location")
        NavItem(BWText["folders"], icon: .folder, isActive: !foldersOpen && navigation.page == .vault && selectedFolder,
                chevron: foldersOpen ? .open : .closed, onToggle: toggleFolders, action: toggleFolders)
        if foldersOpen {
            // app-folder-filter: a folder with folders under it is a group that its arrow
            // opens; a click on its name shows its own items.
            ForEach(visibleFolders, id: \.node.id) { row in
                let isOpen = navigation.openFolderIDs.contains(row.node.id)
                NavItem(row.node.name, icon: .folder, depth: row.depth, isActive: navigation.filter == .folder(row.node.id),
                        chevron: row.node.children.isEmpty ? nil : (isOpen ? .open : .closed),
                        onToggle: {
                            if isOpen { navigation.openFolderIDs.remove(row.node.id) } else { navigation.openFolderIDs.insert(row.node.id) }
                        }) {
                    select(.folder(row.node.id))
                } trailing: {
                    NavIconButton(.pencil, label: BWText["editFolder"]) { navigation.folderDialog = .edit(row.node.folder) }
                }
            }
            NavItem(BWText["noneFolder"], icon: .folder, depth: 1, isActive: navigation.filter == .folder(nil)) {
                select(.folder(nil))
            }
        }
        // collection-filter: the collections of the organizations, when the account has any.
        if !vault.collections.isEmpty {
            NavItem(BWText["collections"], icon: .collectionShared,
                    isActive: !collectionsOpen && navigation.page == .vault && selectedCollection,
                    chevron: collectionsOpen ? .open : .closed, onToggle: toggleCollections, action: toggleCollections)
            if collectionsOpen {
                ForEach(vault.collections.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { collection in
                    NavItem(collection.name, icon: .collectionShared, depth: 1,
                            isActive: navigation.filter == .collection(collection.id)) {
                        select(.collection(collection.id))
                    }
                }
            }
        }
    }

    var selectedFolder: Bool {
        if case .folder = navigation.filter { return true }
        return false
    }

    var selectedCollection: Bool {
        if case .collection = navigation.filter { return true }
        return false
    }

    /// The folders of the tree that show now, each with its depth in the side navigation.
    var visibleFolders: [(node: FolderNode, depth: Int)] {
        func rows(_ nodes: [FolderNode], depth: Int) -> [(node: FolderNode, depth: Int)] {
            nodes.flatMap { node in
                [(node, depth)] + (navigation.openFolderIDs.contains(node.id) ? rows(node.children, depth: depth + 1) : [])
            }
        }
        return rows(vault.folderTree, depth: 1)
    }

    private func filterItem(_ key: String, _ icon: BWIcon, _ filter: VaultFilter,
                            _ counts: [VaultFilter: Int]? = nil) -> some View {
        NavItem(BWText[key], icon: icon, isActive: navigation.page == .vault && navigation.filter == filter) {
            select(filter)
        } trailing: {
            if let counts {
                Text(counts[filter, default: 0].formatted()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    private func home() {
        navigation.leaveForm {
            navigation.itemForm = nil
            navigation.sendForm = nil
            navigation.openItemID = nil
            navigation.page = .vault
            navigation.clearFilters()
            navigation.search = ""
            navigation.checkedItemIDs = []
        }
    }

    private func select(_ filter: VaultFilter) {
        navigation.showVault(filter)
    }

    /// organization-filter: another owner keeps the type and leaves the folder and the
    /// collection (`selectedOrganizationNode` of routed-vault-filter-bridge.model.ts), and
    /// the vault shows.
    private func select(owner: VaultOwner) {
        switch navigation.filter {
        case .folder, .collection: navigation.showVault(.allItems, owner: owner)
        case .allItems, .favorites, .type, .archive, .trash: navigation.showVault(navigation.filter, owner: owner)
        }
    }

    // MARK: Main area

    private func vaultList(_ rows: [VaultItemSummary], width: CGFloat) -> some View {
        let checkedItems = navigation.checkedItemIDs.isEmpty ? [] : rows.filter { navigation.checkedItemIDs.contains($0.id) }
        let tableWidth = width - 20 - (listScrolls ? BWScrollbar.width : 0)
        let showsOwner = tableWidth >= 650
        return BWScrollView(scrollTarget: navigation.openItemID.map { BWScrollTarget(id: $0) }, onScroll: { listScrolls = $0.isScrollable }) {
            // Leave room to scroll the last row clear of the floating actions.
            if preferences.usesNewVaultLayout && selectedFolder && !navigation.searching { subfolders }
            table(items: rows, showsOwner: showsOwner, width: tableWidth)
                .padding(.horizontal, 10)
                .padding(.bottom, Metric.space(4) + (checkedItems.isEmpty ? 0 : 60))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if !checkedItems.isEmpty {
                BWBulkActionsBar(count: checkedItems.count, onClear: { navigation.checkedItemIDs = [] }, actions: bulkActions(checkedItems))
            }
        }
    }

    /// `visibleActions` of vault-batch-action.component.ts with the rules of vault-batch-bar.service.ts
    /// for a personal vault: "add to folder" and the archive outside the trash, "restore" in it.
    private func bulkActions(_ chosen: [VaultItemSummary]) -> [BWMenuItem] {
        let actions = ItemActions(model: model, navigation: navigation)
        let inTrash = chosen.allSatisfy(\.isInTrash)
        if !inTrash && chosen.contains(where: \.isInTrash) { return [] }
        // An item that cannot be decrypted can only be deleted.
        let canChange = !chosen.contains(where: \.isUndecryptable)
        var bar: [BWMenuItem] = []
        if !inTrash, canChange {
            bar.append(.init(BWText["addToFolder"], systemImage: "folder") { actions.bulkMoveToFolder(chosen) })
            if !chosen.contains(where: \.isArchived) {
                bar.append(.init(BWText["archiveVerb"], systemImage: "archivebox") { actions.bulkArchive(chosen) })
            } else if chosen.allSatisfy(\.isArchived) {
                bar.append(.init(BWText["unArchive"], systemImage: "tray.and.arrow.up") { actions.bulkUnarchive(chosen) })
            }
        }
        if inTrash, canChange {
            bar.append(.init(BWText["restore"], systemImage: "arrow.uturn.backward") { actions.bulkRestore(chosen) })
        }
        bar.append(.init(BWText[inTrash ? "permanentlyDelete" : "delete"], systemImage: "trash", kind: .danger) { actions.bulkDelete(chosen) })
        return bar
    }

    private var filterTitle: String {
        if showsDirectory { return BWText["myFolders"] }
        if preferences.usesNewVaultLayout, navigation.filter == .allItems, navigation.owner != .all { return ownerName }
        if preferences.usesNewVaultLayout, selectedFolder || selectedCollection,
           let leaf = title(for: navigation.filter).split(separator: "/").last { return String(leaf) }
        return title(for: navigation.filter)
    }

    func title(for filter: VaultFilter) -> String {
        switch filter {
        case .allItems: BWText["allItems"]
        case .favorites: BWText["favorites"]
        case .archive: BWText["archiveNoun"]
        case .trash: BWText["trash"]
        case .type(.login): BWText["typeLogin"]
        case .type(.identity): BWText["identities"]
        case .type(.card): BWText["cards"]
        case .type(.secureNote): BWText["notes"]
        case .type(.sshKey): BWText["sshKeys"]
        case .folder(let id): vault.folders.first { $0.id == id }?.name ?? BWText["noneFolder"]
        case .collection(let id): vault.collections.first { $0.id == id }?.name ?? BWText["collections"]
        }
    }

    private var searchInput: Binding<String> {
        Binding(get: { navigation.input }, set: { navigation.setInput($0) })
    }

    private var completions: [String] {
        VaultQuery.suggestions(for: navigation.input, folders: vault.folders)
    }

    private var search: some View {
        let send = navigation.page == .sends
        return BWSearchField(text: send ? $navigation.sendSearch : searchInput,
                      placeholder: BWText[send ? "search" : navigation.searchPlaceholderKey],
                      takesFocus: !hasPanel, focusRequest: navigation.searchFocusRequest, vaultStyle: true,
                      clearTokens: send || navigation.tokens.isEmpty ? nil : { navigation.search = "" })
            .onSubmit { if !send { navigation.setInput(navigation.input, submit: true) } }
            .onKeyPress(.tab) {
                guard !send, let first = completions.first else { return .ignored }
                navigation.complete(first)
                return .handled
            }
    }

    private func facetTitle(_ facet: SearchFacet) -> String {
        switch facet {
        case .type(let type): title(for: .type(type))
        case .folder(let id): title(for: .folder(id))
        case .collection(let id): title(for: .collection(id))
        case .owner(.organization(let id)): vault.organizations.first { $0.id == id }?.name ?? BWText["vault"]
        case .owner(.user): BWText["myVault"]
        case .owner(.all): BWText["allVaults"]
        case .favorite: BWText["favorites"]
        case .passkey: BWText["passkeys"]
        case .code: BWText["verificationCode"]
        case .attachment: BWText["attachments"]
        case .active: BWText["active"].localizedCapitalized
        case .archived: BWText["archiveNoun"]
        case .deleted: BWText["trash"]
        }
    }

    private func filterBar(_ results: VaultSearchResults) -> some View {
        let active = navigation.activeFilters
        let suggestions = completions
        let hasFilters = !navigation.tokens.isEmpty || !active.isEmpty
        let available = results.availableFilters(excluding: active)
        let types = ItemType.allCases.map(SearchFacet.type).filter(available.contains)
        let groups: [(String, [SearchFacet])] = [
            ("vault", ([SearchFacet.owner(.user)] + vault.organizations.map { .owner(.organization($0.id)) }).filter(available.contains)),
            ("types", types),
            ("folders", ([SearchFacet.folder(nil)] + vault.folders.map { .folder($0.id) }).filter(available.contains)),
            ("collections", vault.collections.map { SearchFacet.collection($0.id) }.filter(available.contains))
        ].filter { !$0.1.isEmpty }
        let other = [SearchFacet.favorite, .code, .passkey, .attachment, .active, .archived, .deleted].filter(available.contains)
        return HStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button { navigation.complete(suggestion) } label: {
                            Label(suggestion, systemImage: "plus").lineLimit(1)
                                .padding(.horizontal, 10).frame(height: 26)
                                .background(.quaternary, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                    ForEach(navigation.tokens, id: \.self) { token in
                        Button { navigation.removeToken(token) } label: {
                            HStack(spacing: 6) {
                                Text(verbatim: token).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220)
                                Image(systemName: "xmark").imageScale(.small)
                            }
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                        }
                        .buttonStyle(.plain).help(token)
                        .accessibilityLabel(BWText["remove"] + " " + token)
                    }
                    ForEach(active, id: \.self) { facet in
                        facetChip(facet, count: nil)
                    }
                    ForEach(types, id: \.self) { facet in
                        facetChip(facet, count: results.counts[facet])
                    }
                }
            }.scrollIndicators(.hidden)
            if !available.isEmpty {
                Menu {
                    ForEach(groups, id: \.0) { group in
                        Menu(BWText[group.0]) { options(group.1, results) }
                    }
                    if !other.isEmpty {
                        if !groups.isEmpty { Divider() }
                        options(other, results)
                    }
                } label: { Label(BWText["filter"], systemImage: "plus") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            if hasFilters {
                Button(BWText["clearAll"]) { navigation.clearSearchFilters() }.buttonStyle(.link).fixedSize()
            }
        }
        .font(.callout).frame(height: !hasFilters && suggestions.isEmpty && available.isEmpty ? 0 : 30)
    }

    private func options(_ facets: [SearchFacet], _ results: VaultSearchResults) -> some View {
        ForEach(facets, id: \.self) { facet in
            Button { navigation.toggleFilter(facet) } label: {
                Text(verbatim: facetTitle(facet) + "  ·  " + String(results.counts[facet, default: 0]))
            }
        }
    }

    private func facetChip(_ facet: SearchFacet, count: Int?) -> some View {
        Button { navigation.toggleFilter(facet) } label: {
            HStack(spacing: 6) {
                Text(verbatim: facetTitle(facet)).lineLimit(1)
                if let count {
                    Text(verbatim: String(count)).monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Image(systemName: "xmark").imageScale(.small)
                }
            }
            .padding(.horizontal, 10).frame(height: 26)
            .background(count == nil ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.11), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BWText[count == nil ? "remove" : "filter"] + " " + facetTitle(facet))
        .accessibilityValue(count.map { String($0) } ?? "")
        .help(BWText[count == nil ? "remove" : "filter"] + " " + facetTitle(facet))
    }

    private func header(width: CGFloat, results: VaultSearchResults) -> some View {
        let besideRail = navigation.isSideNavigationCollapsed || !navigation.sideNavigation.isPushMode
        let leadingInset = besideRail ? Metric.windowButtonsWidth + 40 - SideNavigationSize.rail - 16 : 0
        let inline = width - leadingInset >= 580
        return VStack(spacing: 0) {
            HStack(spacing: 9) {
                if navigation.page == .sends {
                    Image(systemName: "paperplane.fill").font(.system(size: 16)).foregroundStyle(.theme(.vaultSymbol))
                        .accessibilityHidden(true)
                } else if preferences.usesNewVaultLayout {
                    sectionSymbol
                } else {
                    Button(action: home) {
                        Illustration(.brandMark).foregroundStyle(.theme(.vaultSymbol)).frame(width: 19, height: 19)
                    }
                    .buttonStyle(.plain).help(BWText["vault"]).accessibilityLabel(BWText["vault"])
                }
                Text(navigation.page == .sends ? BWText["send"] : (navigation.searching ? BWText["searchResults"] : filterTitle)).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if navigation.page == .vault && navigation.searching {
                    Text(verbatim: String(results.rows.count)).monospacedDigit().foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: Capsule())
                }
                Spacer(minLength: 0)
                if inline { search.frame(width: min(320, width * 0.46)).transition(.identity) }
                if showsDirectory {
                    Button { navigation.folderDialog = .add } label: {
                        Label(BWText["addFolder"], systemImage: "folder.badge.plus")
                    }.buttonStyle(.borderedProminent)
                } else {
                    VaultNewButton(model: model, navigation: navigation)
                }
            }
            .padding(.leading, leadingInset)
            .frame(height: 61)
            .background { WindowDragRegion() }
            if !inline { search.padding(.bottom, 6).transition(.identity) }
            if navigation.page == .vault && navigation.searching {
                filterBar(results).padding(.bottom, 8)
            } else if preferences.usesNewVaultLayout && navigation.page == .vault && !showsDirectory {
                browseBar(count: results.rows.count, width: width).padding(.bottom, 7)
            }
        }
        .padding(.horizontal, 16)
    }

    @FocusState private var compactFocused: Bool

    private func compactHeader(_ rows: [VaultItemSummary]) -> some View {
        HStack(spacing: 10) {
            Button {
                dismissResults()
                navigation.leaveForm {
                    navigation.itemForm = nil
                    navigation.openItemID = nil
                }
            } label: { Label(BWText["allItems"], systemImage: "chevron.left").lineLimit(1) }
                .buttonStyle(.link)
            Spacer(minLength: 0)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(BWText[navigation.searchPlaceholderKey], text: searchInput)
                    .textFieldStyle(.plain)
                    .focused($compactFocused)
                    .onSubmit {
                        if !VaultQuery.splitInput(navigation.input, submit: true).tokens.isEmpty {
                            navigation.setInput(navigation.input, submit: true)
                        } else if let item = rows.first(where: { $0.id == resultID }) { open(item) }
                    }
                    .onKeyPress(.tab) {
                        guard let first = completions.first else { return .ignored }
                        navigation.complete(first)
                        return .handled
                    }
                    .onKeyPress(.upArrow) { moveResult(-1, in: rows) }
                    .onKeyPress(.downArrow) { moveResult(1, in: rows) }
                    .onExitCommand { dismissResults() }
                if !navigation.search.isEmpty {
                    Button { navigation.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel(BWText["resetSearch"])
                } else {
                    Text(verbatim: "⌘F").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).frame(maxWidth: 310).frame(height: 35)
            .glassEffect(.regular, in: .capsule)
            .overlay(Capsule().stroke(Color.accentColor, lineWidth: compactFocused ? 2 : 0))
            .onChange(of: navigation.searchFocusRequest) { compactFocused = true }
            .onChange(of: compactFocused) {
                if compactFocused {
                    showsResults = true
                    resultID = rows.first { $0.id == navigation.openItemID }?.id ?? rows.first?.id
                }
            }
            .onChange(of: navigation.search) { resultID = rows.first?.id }
            .onChange(of: rows.first?.id) {
                if !rows.contains(where: { $0.id == resultID }) { resultID = rows.first?.id }
            }
            VaultNewButton(model: model, navigation: navigation)
        }
        .onChange(of: navigation.isNewMenuOpen) { if navigation.isNewMenuOpen { dismissResults() } }
        .onChange(of: navigation.sideNavigation.isOpen) { if navigation.sideNavigation.isOpen { dismissResults() } }
        .padding(.leading, Metric.windowButtonsWidth + 40).padding(.trailing, 15).frame(height: Metric.windowStripHeight)
        .background { WindowDragRegion() }
    }

    private func moveResult(_ delta: Int, in rows: [VaultItemSummary]) -> KeyPress.Result {
        guard !rows.isEmpty else { return .handled }
        let current = rows.firstIndex { $0.id == resultID } ?? 0
        resultID = rows[min(rows.count - 1, max(0, current + delta))].id
        return .handled
    }

    private func resultsOverlay(_ results: VaultSearchResults) -> some View {
        let rows = results.rows
        return ZStack(alignment: .topTrailing) {
            Color.clear.contentShape(Rectangle()).onTapGesture { dismissResults() }
            VStack(alignment: .leading, spacing: 6) {
                if navigation.searching { filterBar(results).padding(.horizontal, 8) }
                Text(rows.isEmpty ? BWText["noSearchResults"] : (navigation.searching ? BWText["searchResults"] : ownerName))
                    .font(.headline).foregroundStyle(.secondary).padding(.horizontal, 10)
                if !rows.isEmpty {
                    BWScrollView(scrollTarget: resultID.map { BWScrollTarget(id: $0) }) {
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { item in
                                Button { open(item) } label: {
                                    rowTitle(item, selected: resultID == item.id)
                                        .padding(.horizontal, 10).frame(height: 48)
                                        .background(resultID == item.id ? Color.accentColor : .clear,
                                                    in: RoundedRectangle(cornerRadius: 9))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: CGFloat(min(6, rows.count)) * 48)
                    Divider()
                    HStack(spacing: 12) {
                        Label(BWText["select"], systemImage: "arrow.up.arrow.down")
                        Label(BWText["viewItem"], systemImage: "return")
                        Label(BWText["back"], systemImage: "escape")
                    }
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
                }
            }
            .padding(11).frame(width: 360)
            .background { VaultMenuSurface() }
            .padding(.trailing, 30)
        }
        .padding(.top, 53)
    }

    /// The account at the bottom of the side navigation, which opens the menu of the accounts
    /// (app-account-switcher-v2, which the reference has in the header).
    private var accountButton: some View {
        AccountNavButton(model: model, account: account, opensMenu: navigation.accountMenuStartsOpen, isMenuOpen: $accountMenuOpen)
    }

    // MARK: Table

    private static let checkboxColumn: CGFloat = 38
    private static let ownerColumn: CGFloat = 210
    private static let optionsColumn: CGFloat = Metric.space(56)

    private func optionsColumn(in width: CGFloat, showsOwner: Bool) -> CGFloat {
        if width < 425 { return 84 }
        let nameCell = 2 * Metric.space(3) + 29 + Metric.space(2)
        let rest = width - Self.checkboxColumn - (showsOwner ? Self.ownerColumn : 0) - nameCell
        return min(Self.optionsColumn, max(0, rest))
    }

    private func table(items: [VaultItemSummary], showsOwner: Bool, width: CGFloat) -> some View {
        let optionsColumn = optionsColumn(in: width, showsOwner: showsOwner)
        let showLocation = preferences.usesNewVaultLayout && width >= 850
        return LazyVStack(spacing: 0) {
            tableHeader(items: items, showsOwner: showsOwner, showLocation: showLocation, optionsColumn: optionsColumn)
            Rectangle().fill(.theme(.vaultLine)).frame(height: 1)
            ForEach(items) { item in
                // One child per item lets the lazy stack count rows without building their contents.
                VStack(spacing: 0) {
                    row(item, showsOwner: showsOwner, showLocation: showLocation, optionsColumn: optionsColumn)
                    if item.id != items.last?.id {
                        Rectangle().fill(.theme(.vaultLine)).frame(height: 1).padding(.leading, 79)
                    }
                }
            }
            // The empty state comes after the table and its "tw-mb-4".
            if items.isEmpty { emptyState.padding(.top, Metric.space(4)) }
        }
    }

    private func tableHeader(items: [VaultItemSummary], showsOwner: Bool, showLocation: Bool, optionsColumn: CGFloat) -> some View {
        HStack(spacing: 0) {
            checkboxCell(BWCheckboxBox(isOn: Binding(get: { !items.isEmpty && items.allSatisfy { navigation.checkedItemIDs.contains($0.id) } },
                                                     set: { navigation.checkedItemIDs = $0 ? Set(items.map(\.id)) : [] }),
                                       label: BWText["selectAll"], vaultStyle: true)
                .disabled(items.isEmpty))
            sortableHeader(BWText["name"], .name)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            if showsOwner {
                sortableHeader(BWText[preferences.usesNewVaultLayout ? "vault" : "owner"], .owner)
                    .frame(width: Self.ownerColumn, alignment: .leading)
            }
            if showLocation {
                Text(BWText["folder"]).font(.system(size: 12, weight: .medium))
                    .padding(.leading, 8).frame(width: 162, alignment: .leading)
            }
            Text(BWText["options"])
                .font(.system(size: 12, weight: .medium))
                .padding(Metric.space(3))
                .frame(width: optionsColumn, alignment: .trailing)
        }
        .foregroundStyle(.secondary)
        .frame(height: 36)
    }

    /// td "tw-p-3" "tw-w-10" around a checkbox with "!-tw-ms-px"; the box sits 1.5 pixels above the
    /// middle of the row (measured).
    private func checkboxCell(_ checkbox: some View) -> some View {
        checkbox
            .padding(.leading, Metric.space(3) - 1)
            .offset(y: -1.5)
            .frame(width: Self.checkboxColumn, alignment: .leading)
    }

    /// bitSortable: a button with the label and an icon after "tw-ms-2", in a one pixel transparent border.
    /// A click on another column sorts upwards; a click on the same column turns the order.
    private func sortableHeader(_ label: String, _ column: VaultSort.Column) -> some View {
        let active = navigation.sort?.column == column ? navigation.sort : nil
        return Button {
            navigation.sort = .afterClick(on: column, from: navigation.sort)
        } label: {
            // The icon has "tw-ms-2" after the space that follows the label.
            HStack(spacing: Metric.space(2) + 0.28 * TextStyle.body.size) {
                Text(label).lineLimit(1).font(.system(size: 12, weight: .medium))
                Image(systemName: active.map { $0.isAscending ? "arrow.up" : "arrow.down" } ?? "arrow.up.arrow.down")
                    .font(.system(size: 10))
            }
            .fixedSize()
            .padding(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .padding(Metric.space(3))
    }

    private func row(_ item: VaultItemSummary, showsOwner: Bool, showLocation: Bool, optionsColumn: CGFloat) -> some View {
        let selected = item.id == navigation.openItemID || (navigation.itemForm?.mode == .edit && item.id == navigation.itemForm?.original.id)
        return HStack(spacing: 0) {
            checkboxCell(BWCheckboxBox(isOn: Binding(get: { navigation.checkedItemIDs.contains(item.id) },
                                                     set: { isOn in
                                                         if isOn {
                                                             navigation.checkedItemIDs.insert(item.id)
                                                         } else {
                                                             navigation.checkedItemIDs.remove(item.id)
                                                         }
                                                     }),
                                       label: item.name, vaultStyle: true)
                .environment(\.vaultRowSelected, selected))
            Button { open(item) } label: { rowTitle(item, selected: selected) }
                .buttonStyle(.plain)
                .focused($focusedRowID, equals: item.id)
                .accessibilityAddTraits(selected ? .isSelected : [])
            if showsOwner {
                Label(vault.organizationName(of: item) ?? BWText["myVault"],
                      systemImage: item.organizationID == nil ? "person" : "building.2")
                    .font(.system(size: 12)).lineLimit(1)
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                    .padding(.horizontal, 8)
                    .frame(width: Self.ownerColumn, alignment: .leading)
                    .contentShape(Rectangle()).onTapGesture { open(item) }
            }
            if showLocation { folderCell(item, selected: selected) }
            // td bitCell "tw-text-right tw-whitespace-nowrap" with the "tw-p-3" of a cell.
            quickActions(item, isCompact: optionsColumn < Self.optionsColumn)
                .environment(\.vaultRowActions, true)
                .environment(\.vaultRowSelected, selected)
                .environment(\.vaultRowCompact, optionsColumn <= 84)
                .padding(.trailing, 3)
                .frame(width: optionsColumn, alignment: .trailing)
        }
        .frame(height: 61)
        .onHover { inside in
            if inside { hoveredRowID = item.id } else if hoveredRowID == item.id { hoveredRowID = nil }
        }
        .overlay {
            if focusedRowID == item.id {
                RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.white : Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .background {
            let hovered = (hoveredRowID ?? navigation.pointerOnCheckboxItemID) == item.id
            let checked = navigation.checkedItemIDs.contains(item.id)
            RoundedRectangle(cornerRadius: 10)
                .fill(selected ? Color.accentColor.mix(with: .black, by: 0.095) : Color.accentColor.opacity(checked ? 0.16 : hovered ? 0.08 : 0))
        }
        .overlay(alignment: .leading) {
            if selected { Capsule().fill(.white).frame(width: 3, height: 18).padding(.leading, 4) }
        }
    }

    private func dismissResults() {
        compactFocused = false
        showsResults = false
    }

    private func open(_ item: VaultItemSummary) {
        dismissResults()
        guard !item.isUndecryptable else {
            navigation.decryptionFailureItemID = item.id
            return
        }
        navigation.perform(on: item) {
            navigation.leaveForm {
                navigation.itemForm = nil
                navigation.openItemID = item.id
            }
        }
    }

    private func rowTitle(_ item: VaultItemSummary, selected: Bool) -> some View {
        HStack(spacing: 9) {
            ItemRowIcon(model: model, item: item, badgeSize: 32).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(item.isUndecryptable ? BWText["errorCannotDecrypt"] : item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                    if navigation.searching && (item.isInTrash || item.isArchived) {
                        Text(BWText[item.isInTrash ? "trash" : "archiveNoun"]).font(.caption)
                            .padding(.horizontal, 6).background(.quaternary, in: Capsule())
                    }
                    if item.isFavorite {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(.orange)
                            .accessibilityLabel(BWText["favorite"])
                    }
                    if item.attachmentCount > 0 {
                        Image(systemName: "paperclip").font(.caption).help(BWText["attachments"])
                    }
                }
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(.system(size: 12))
                        .foregroundStyle(selected ? Color.white.opacity(0.92) : Color.secondary)
                }
            }
            .lineLimit(1)
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    static func icon(for type: ItemType) -> BWIcon {
        ItemRowIcon.icon(for: type)
    }

    /// The last cell of vault-cipher-row: the launch button of a login with a website, the quick copy
    /// buttons of vault-item-copy-actions, then the menu button. The launch and the menu button have
    /// the default size; the copy buttons are small.
    /// A button for a field the item does not have is disabled, as in the reference.
    private func quickActions(_ item: VaultItemSummary, isCompact: Bool) -> some View {
        HStack(spacing: 0) {
            if item.isUndecryptable {
                // `decryptionFailure`: the menu with "delete" and nothing else.
                EmptyView()
            } else if item.type == .login, item.fields.contains(.website) {
                BWIconButton(.externalLink, label: BWText["launchWebsite"]) { launch(item) }
            }
            // showCopyActions: an item in the trash or in the archive has no copy buttons.
            if !item.isInTrash, !item.isArchived, !item.isUndecryptable {
                ItemCopyActions(model: model, navigation: navigation, item: item,
                                showsQuickCopy: preferences.showsQuickCopyActions && !isCompact)
            }
            BWIconButton(.ellipsisV, label: BWText["moreOptions"]) { navigation.openMenuItemID = item.id }
                .bwMenu(isOpen: Binding(get: { navigation.openMenuItemID == item.id },
                                        set: { if !$0 { navigation.openMenuItemID = nil } })) { menuItems(item) }
        }
        .environment(\.iconButtonGlyphSize, isCompact ? 14 : Metric.vaultActionIconSize)
        .environment(\.iconButtonHoverSize, isCompact ? 25 : Metric.vaultActionHoverSize)
    }

    /// The `bit-menu` of vault-cipher-row.component.html for an item of the personal vault.
    private func menuItems(_ item: VaultItemSummary) -> [BWMenuItem] {
        let actions = ItemActions(model: model, navigation: navigation)
        if item.isUndecryptable {
            return [BWMenuItem(BWText[item.isInTrash ? "permanentlyDelete" : "delete"], systemImage: "trash", kind: .danger) { actions.delete(item) }]
        }
        var items = [
            BWMenuItem(BWText[item.isFavorite ? "unfavorite" : "favorite"], systemImage: "star") { actions.toggleFavorite(item) },
            // The reference shows "edit" for an item in the trash too, where its form saves nothing; PassVault has no form there.
            BWMenuItem(BWText["edit"], systemImage: "square.and.pencil", isEnabled: !item.isInTrash && !item.isReadOnly) { actions.edit(item) },
            BWMenuItem(BWText["attachments"], systemImage: "paperclip", isEnabled: !item.isInTrash && !item.isReadOnly) {
                actions.showAttachments(item)
            },
        ]
        if !item.isInTrash {
            // An item of an organization is copied only by one who may change it.
            if !item.isReadOnly { items.append(BWMenuItem(BWText["clone"], systemImage: "plus.square.on.square") { actions.clone(item) }) }
            // "Assign to collections": while the account has an organization, for an item the user may change.
            if !vault.organizations.isEmpty, !item.isReadOnly {
                items.append(BWMenuItem(BWText["assignToCollections"], systemImage: "rectangle.stack.badge.plus") { actions.assignToCollections(item) })
            }
            items.append(item.isArchived
                ? BWMenuItem(BWText["unArchive"], systemImage: "tray.and.arrow.up") { actions.unarchive(item) }
                : BWMenuItem(BWText["archiveVerb"], systemImage: "archivebox") { actions.archive(item) })
        } else {
            items.append(BWMenuItem(BWText["restore"], systemImage: "arrow.uturn.backward") { actions.restore(item) })
        }
        if item.canDelete {
            items.append(BWMenuItem(BWText[item.isInTrash ? "permanentlyDelete" : "delete"], systemImage: "trash", kind: .danger) { actions.delete(item) })
        }
        return items
    }

    /// Opens the first website of a login in the browser.
    private func launch(_ item: VaultItemSummary) {
        Task {
            guard let website = try? await model.item(id: item.id).value(of: .website),
                  let url = LoginContent.launchURL(ofWebsite: website) else { return }
            NSWorkspace.shared.open(url)
        }
    }

    /// emptyState$ in vault.component.ts.
    private var emptyState: some View {
        let filtered = preferences.usesNewVaultLayout && !navigation.searching && !navigation.browsing.filters.isEmpty
        let (illustration, title, description): (Illustration.Name, String, String) =
            if filtered {
                (.noResults, "noItemsMatchSelectedFilters", "clearFiltersOrTryAnother")
            } else if !navigation.search.trimmingCharacters(in: .whitespaces).isEmpty {
                (.noResults, "noSearchResults", "clearFiltersOrTryAnother")
            } else {
                switch navigation.filter {
                case .trash: (.emptyTrash, "noItemsInTrash", "noItemsInTrashDesc")
                case .favorites: (.favorites, "emptyFavorites", "emptyFavoritesDesc")
                case .archive: (.itemTypes, "noItemsInArchive", "noItemsInArchiveDesc")
                default: (.itemTypes, "noItemsInVault", "emptyVaultDescription")
                }
            }
        // showAddCipherBtn: not for the trash, the favourites and the archive.
        let showsNewButton = ![VaultFilter.trash, .favorites, .archive].contains(navigation.filter)
        return StatusLockup(illustration: illustration, title: BWText[title], description: BWText[description]) {
            if filtered {
                BWButton(BWText["showAll"], isBlock: false) { navigation.browsing = .init() }
            } else if showsNewButton {
                // vault-new-cipher-menu with buttonType "secondary" and no icon: "add item". It is the
                // menu of the strip at the top and opens there, so that one menu serves both.
                BWButton(BWText["addItem"], isBlock: false) { navigation.isNewMenuOpen = true }
            }
        }
    }
}
