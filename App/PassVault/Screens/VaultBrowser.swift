import AppKit
import DesignKit
import SwiftUI
import VaultModel

extension VaultScreen {
    var showsDirectory: Bool {
        preferences.usesNewVaultLayout && navigation.page == .vault && navigation.browsing.directory && !navigation.searching
    }

    var searchPreference: VaultFilter {
        if preferences.usesNewVaultLayout && navigation.filter == .allItems {
            return navigation.browsing.preferred
        }
        return navigation.filter
    }

    private func browse(_ filter: VaultFilter = .allItems, owner: VaultOwner = .all,
                        directory: Bool = false, keepFilters: Bool = false) {
        navigation.leaveForm {
            navigation.itemForm = nil
            navigation.sendForm = nil
            navigation.openItemID = nil
            // A sidebar selection during search changes ranking, not the global query.
            if directory { navigation.search = "" }
            if !keepFilters { navigation.browsing = .init() }
            navigation.browsing.directory = directory
            navigation.showVault(filter, owner: owner)
        }
    }

    private func active(_ filter: VaultFilter, owner: VaultOwner = .all) -> Bool {
        navigation.page == .vault && !showsDirectory && navigation.filter == filter && navigation.owner == owner
    }

    var navigationTitle: some View {
        HStack(spacing: 5) {
            Illustration(.brandMark).foregroundStyle(.theme(.vaultSymbol)).frame(width: 20, height: 20)
            Text(BWText.settings.productName).font(.system(size: 16, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.leading, 17).padding(.trailing, 10)
    }

    @ViewBuilder var vaultLinks: some View {
        NavItem(BWText["allItems"], icon: .grid, isActive: active(.allItems)) { browse() }
        groupTitle("vaults")
        NavItem(BWText["myVault"], icon: .init(systemName: "person"), isActive: active(.allItems, owner: .user)) {
            browse(owner: .user)
        }
        ForEach(vault.organizations) { organization in
            let owner = VaultOwner.organization(organization.id)
            let expanded = navigation.expandedOrganizations.contains(organization.id)
            NavItem(organization.name, icon: .init(systemName: "building.2"),
                    isActive: active(.allItems, owner: owner), chevron: expanded ? .open : .closed,
                    onToggle: {
                        if expanded { navigation.expandedOrganizations.remove(organization.id) }
                        else { navigation.expandedOrganizations.insert(organization.id) }
                    }) { browse(owner: owner) }
            if expanded {
                ForEach(vault.collections.filter { $0.organizationID == organization.id }.sorted(by: { $0.name < $1.name })) { group in
                    let parts = group.name.split(separator: "/")
                    NavItem(parts.last.map(String.init) ?? group.name, icon: .collectionShared, depth: max(1, parts.count),
                            isActive: active(.collection(group.id), owner: owner)) {
                        browse(.collection(group.id), owner: owner)
                    }
                    .help(group.name)
                }
            }
        }
        if preferences.showsFolderTree && !onlyRail {
            let pinned = preferences.pinnedFolderIDs(for: account)
            groupTitle("myFolders")
            Group {
                ForEach(visibleFolders, id: \.node.id) { row in
                    folderLink(row.node, depth: row.depth - 1, pinned: pinned.contains(row.node.id))
                }
                NavItem(BWText["noneFolder"], icon: .folder, isActive: active(.folder(nil))) { browse(.folder(nil)) }
            }
            .environment(\.reservesSidebarDisclosureSpace, true)
        } else if !onlyRail {
            let pins = pinnedFolders
            if !pins.isEmpty {
                groupTitle("hpPinned")
                ForEach(pins) { folder in folderLink(folder, depth: 0, pinned: true) }
            }
        }
    }

    @ViewBuilder var managementLinks: some View {
        groupTitle("manage")
        NavItem(BWText["myFolders"], icon: .init(systemName: "folder.badge.gearshape"), isActive: showsDirectory) {
            browse(directory: true)
        } trailing: {
            NavIconButton(.init(systemName: "plus"), label: BWText["addFolder"]) { navigation.folderDialog = .add }
        }
        NavItem(BWText["archiveNoun"], icon: .archive, isActive: active(.archive)) { browse(.archive) }
        NavItem(BWText["trash"], icon: .trash, isActive: active(.trash)) { browse(.trash) }
        NavItem(BWText["settings"], icon: .init(systemName: "gearshape")) {
            NSApp.sendAction(#selector(AppDelegate.openSettings(_:)), to: NSApp.delegate, from: nil)
        }
    }

    private var allFolders: [FolderNode] {
        func flatten(_ nodes: [FolderNode]) -> [FolderNode] {
            nodes.flatMap { [$0] + flatten($0.children) }
        }
        return flatten(vault.folderTree)
    }

    private var pinnedFolders: [FolderNode] {
        let ids = preferences.pinnedFolderIDs(for: account)
        return ids.isEmpty ? [] : allFolders.filter { ids.contains($0.id) }
    }

    private func folderLink(_ node: FolderNode, depth: Int, pinned: Bool) -> some View {
        let expanded = navigation.openFolderIDs.contains(node.id)
        return NavItem(node.name, icon: .folder, depth: depth, isActive: active(.folder(node.id)),
                       chevron: !preferences.showsFolderTree || node.children.isEmpty ? nil : (expanded ? .open : .closed),
                       onToggle: {
                           if expanded { navigation.openFolderIDs.remove(node.id) } else { navigation.openFolderIDs.insert(node.id) }
                       }) {
            browse(.folder(node.id))
        } trailing: {
            if pinned { pinButton(node, pinned: true) }
        }
        .contextMenu {
            Button(BWText[pinned ? "hpUnpinFolder" : "hpPinFolder"]) { togglePin(node) }
            Button(BWText["editFolder"]) { navigation.folderDialog = .edit(node.folder) }
        }
    }

    private func togglePin(_ node: FolderNode) {
        preferences.togglePinnedFolder(node.id, for: account)
    }

    private func pinButton(_ node: FolderNode, pinned: Bool) -> some View {
        let text = BWText[pinned ? "hpUnpinFolder" : "hpPinFolder"]
        return Button { togglePin(node) } label: {
            Image(systemName: pinned ? "pin.fill" : "pin").font(.system(size: 12))
                .foregroundStyle(pinned ? Color.accentColor : Color.secondary)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(text).accessibilityLabel(text + " " + node.name)
    }

    @ViewBuilder var sectionSymbol: some View {
        let icon: String = switch navigation.filter {
        case .folder: "folder"
        case .collection: "folder.badge.person.crop"
        case .archive: "archivebox"
        case .trash: "trash"
        default: showsDirectory ? "folder" : (navigation.owner == .all ? "square.grid.2x2" :
            (navigation.owner == .user ? "person" : "building.2"))
        }
        Image(systemName: navigation.searching ? "magnifyingglass" : icon)
            .font(.system(size: 16, weight: .medium)).foregroundStyle(.theme(.vaultSymbol))
            .accessibilityHidden(true)
    }

    @ViewBuilder var folderDirectory: some View {
        ScrollView {
            folderGrid(vault.folderTree)
                .padding(.top, 6).padding(.bottom, 20)
        }
    }

    @ViewBuilder var subfolders: some View {
        let folders = allFolders
        if case .folder(let id?) = navigation.filter,
           let current = folders.first(where: { $0.id == id }) {
            HStack(spacing: 7) {
                Button(BWText["myFolders"]) { browse(directory: true) }
                if let parent = folders.first(where: { $0.children.contains(where: { $0.id == current.id }) }) {
                    Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary)
                    Button(parent.name) { browse(.folder(parent.id)) }
                }
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary)
                Text(current.name).lineLimit(1)
                pinButton(current, pinned: preferences.pinnedFolderIDs(for: account).contains(current.id))
                Spacer()
                Button { navigation.folderDialog = .edit(current.folder) } label: {
                    Image(systemName: "pencil")
                }.help(BWText["editFolder"]).accessibilityLabel(BWText["editFolder"])
            }
            .font(.callout).buttonStyle(.link).padding(.horizontal, 18)
            if !current.children.isEmpty {
                folderGrid(current.children).padding(.vertical, 6)
            }
        }
    }

    private func folderGrid(_ folders: [FolderNode]) -> some View {
        let pinned = preferences.pinnedFolderIDs(for: account)
        let counts = vault.items.reduce(into: [String: Int]()) { result, item in
            if let id = item.folderID, !item.isArchived && !item.isInTrash { result[id, default: 0] += 1 }
        }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 370), spacing: 12)], spacing: 12) {
            ForEach(folders) { node in
                HStack(spacing: 4) {
                    Button { browse(.folder(node.id)) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.fill").font(.system(size: 26))
                                .foregroundStyle(.tint).symbolRenderingMode(.hierarchical)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(node.name).font(.headline).lineLimit(1)
                                HStack(spacing: 6) {
                                    Label(counts[node.id, default: 0].formatted(), systemImage: "list.bullet")
                                        .accessibilityLabel(BWText["items"] + " " + counts[node.id, default: 0].formatted())
                                    if !node.children.isEmpty {
                                        Label(node.children.count.formatted(), systemImage: "folder")
                                            .accessibilityLabel(BWText["folders"] + " " + node.children.count.formatted())
                                    }
                                }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(height: 74).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    pinButton(node, pinned: pinned.contains(node.id))
                }
                .padding(.leading, 14).padding(.trailing, 10)
                .background(.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(.theme(.vaultLine)))
                .contextMenu {
                    Button(BWText["editFolder"]) { navigation.folderDialog = .edit(node.folder) }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    func browseBar(count: Int, width: CGFloat) -> some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    Menu {
                        Picker(BWText["type"], selection: $navigation.browsing.type) {
                            Text(BWText["all"]).tag(ItemType?.none)
                            ForEach(ItemType.allCases, id: \.self) { type in
                                Text(title(for: .type(type))).tag(Optional(type))
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        chip(typeLabel(compact: width < 500), active: navigation.browsing.type != nil)
                    }
                    .accessibilityLabel(BWText["type"])
                    if width >= 480 { Divider().frame(height: 17).padding(.horizontal, 3) }
                    Button { navigation.browsing.favorites.toggle() } label: {
                        chip(width < 510 ? "" : BWText["favorites"], active: navigation.browsing.favorites, star: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(BWText["favorites"]).help(BWText["favorites"])
                    .accessibilityAddTraits(navigation.browsing.favorites ? .isSelected : [])
                    if width < 755 {
                        Menu {
                            Menu(BWText["vault"]) { ownerOptions }
                            if navigation.filter != .trash && navigation.filter != .archive {
                                folderMenus
                            }
                        } label: {
                            chip(BWText["location"], active: navigation.owner != .all || selectedFolder || selectedCollection)
                        }
                    } else {
                        Menu { ownerOptions } label: {
                            chip(navigation.owner == .all ? BWText["vault"] : ownerName, active: navigation.owner != .all)
                        }
                        if navigation.filter != .trash && navigation.filter != .archive { folderMenus }
                    }
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .padding(.horizontal, 1).padding(.vertical, 3)
            }
            .scrollIndicators(.hidden)
            .onChange(of: navigation.browsing.filters) { navigation.checkedItemIDs = [] }
            if width > 500 {
                HStack(spacing: 6) {
                    Text(BWText["items"])
                    Text(count.formatted()).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: Capsule())
                }.foregroundStyle(.secondary).fixedSize().padding(.trailing, 4)
            }
        }
        .font(.system(size: 12, weight: .medium)).frame(height: 34)
    }

    private func typeLabel(compact: Bool) -> String {
        let value = navigation.browsing.type.map { title(for: .type($0)) } ?? BWText["all"]
        if compact { return navigation.browsing.type == nil ? BWText["type"] : value }
        return BWText["type"] + ": " + value
    }

    @ViewBuilder private var ownerOptions: some View {
        Button(BWText["allVaults"]) { changeOwner(.all) }
        Button(BWText["myVault"]) { changeOwner(.user) }
        ForEach(vault.organizations) { organization in
            Button(organization.name) { changeOwner(.organization(organization.id)) }
        }
    }

    private func changeOwner(_ owner: VaultOwner) {
        let filter = navigation.filter
        browse(filter == .archive || filter == .trash ? filter : .allItems, owner: owner, keepFilters: true)
    }

    @ViewBuilder private var folderMenus: some View {
        let shared: String? = if case .collection = navigation.filter { title(for: navigation.filter) } else { nil }
        let folder: String? = if case .folder = navigation.filter { title(for: navigation.filter) } else { nil }
        if !vault.collections.isEmpty {
            Menu {
                Button(BWText["all"]) { browse(owner: navigation.owner, keepFilters: true) }
                Divider()
                ForEach(vault.collections.sorted { $0.name < $1.name }) { group in
                    let organization = vault.organizations.first { $0.id == group.organizationID }
                    let prefix = vault.organizations.count > 1 ? organization.map { $0.name + " / " } ?? "" : ""
                    Button(prefix + group.name) {
                        browse(.collection(group.id), owner: .organization(group.organizationID), keepFilters: true)
                    }
                }
            } label: {
                chip(shared ?? BWText["sharedFolders"], active: shared != nil)
            }
        }
        Menu {
            Button(BWText["all"]) { browse(owner: navigation.owner, keepFilters: true) }
            Button(BWText["noneFolder"]) { browse(.folder(nil), owner: navigation.owner, keepFilters: true) }
            Divider()
            ForEach(allFolders) { node in
                Button(node.folder.name) { browse(.folder(node.id), owner: navigation.owner, keepFilters: true) }
            }
        } label: { chip(folder ?? BWText["myFolders"], active: folder != nil) }
    }

    private func chip(_ text: String, active: Bool, star: Bool = false) -> some View {
        HStack(spacing: 6) {
            if star { Image(systemName: active ? "star.fill" : "star").font(.system(size: 11)) }
            if !text.isEmpty { Text(text).lineLimit(1).frame(maxWidth: 140) }
            if !star { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)) }
        }
        .foregroundStyle(active ? Color.accentColor : Color.primary)
        .padding(.horizontal, 10).frame(height: 27)
        .background(active ? Color.accentColor.opacity(0.13) : Color.secondary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.18)))
        .contentShape(Rectangle()).fixedSize()
    }

    func folderCell(_ item: VaultItemSummary, selected: Bool) -> some View {
        let collection = vault.collections.first { item.collectionIDs.contains($0.id) }
        let folder = vault.folders.first { $0.id == item.folderID }
        return Group {
            if let name = folder?.name ?? collection?.name {
                Button {
                    if let folder { browse(.folder(folder.id)) }
                    else if let collection {
                        browse(.collection(collection.id), owner: .organization(collection.organizationID))
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: folder != nil ? "folder" : "folder.badge.person.crop")
                        Text(name.split(separator: "/").last.map(String.init) ?? name).lineLimit(1)
                    }
                    .padding(.horizontal, 7).frame(height: 22)
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).help(name)
            } else {
                Text(verbatim: "—")
            }
        }
        .font(.system(size: 12)).foregroundStyle(selected ? Color.white : Color.secondary)
        .padding(.horizontal, 8).frame(width: 162, alignment: .leading)
    }
}
