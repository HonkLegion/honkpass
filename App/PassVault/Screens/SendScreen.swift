import DesignKit
import Engine
import SwiftUI
import VaultModel

struct SendList: View {
    let model: AppModel
    @Bindable var navigation: VaultNavigation
    let width: CGFloat
    @State private var hoveredID: String?

    private var actions: SendActions { SendActions(model: model, navigation: navigation) }

    var body: some View {
        let rows = model.state.vault.sends.shown(type: navigation.sendFilter, search: navigation.sendSearch, sort: navigation.sendSort)
        let showsDate = width >= 540
        if rows.isEmpty {
            GeometryReader { area in
                BWScrollView {
                    emptyState.frame(minHeight: area.size.height * 0.88)
                }
            }
        } else {
            BWScrollView {
                LazyVStack(spacing: 0) {
                    HStack(spacing: 8) {
                        sortButton(BWText["name"], .name)
                        Spacer(minLength: 0)
                        if showsDate {
                            sortButton(BWText["deletionDate"], .deletionDate)
                                .frame(width: 174, alignment: .leading)
                        }
                        Text(BWText["options"]).frame(width: 64, alignment: .trailing)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    Divider()
                    ForEach(rows) { send in
                        row(send, showsDate: showsDate)
                        if send.id != rows.last?.id { Divider().padding(.leading, 59) }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 20)
            }
        }
    }

    private func sortButton(_ title: String, _ column: SendSort.Column) -> some View {
        let active = navigation.sendSort.column == column
        return Button {
            navigation.sendSort = SendSort(column: column, isAscending: !active || !navigation.sendSort.isAscending)
        } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1)
                Image(systemName: active ? (navigation.sendSort.isAscending ? "chevron.up" : "chevron.down") : "arrow.up.arrow.down")
                    .font(.caption2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(_ send: VaultSendSummary, showsDate: Bool) -> some View {
        let selected = navigation.sendForm?.original?.id == send.id
        let statuses = marks(of: send, at: Date())
        let secondary = selected ? Color.white.opacity(0.92) : Color.secondary
        let date = ItemPanel.medium(send.deletionDate)
        let category = BWText[send.type == .file ? "sendTypeFile" : "sendTypeText"]
        let subtitle: String = showsDate ? category : date
        let label = ([send.name] + statuses.map(\.text) + [BWText["deletionDate"], date]).joined(separator: ", ")
        return HStack(spacing: 8) {
            Button { actions.open(send) } label: {
                HStack(spacing: 11) {
                    VaultBadge(send.type == .file ? "doc" : "doc.text",
                               tint: .theme(send.type == .file ? .vaultIdentity : .vaultLogin), size: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(send.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            ForEach(statuses, id: \.text) { mark in
                                Image(systemName: mark.icon.systemName).font(.caption).help(mark.text)
                            }
                        }
                        Text(subtitle)
                            .font(.system(size: 12)).foregroundStyle(secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if showsDate {
                        Text(date).font(.system(size: 12)).foregroundStyle(secondary).lineLimit(1)
                            .frame(width: 174, alignment: .leading)
                    }
                }
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 61, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityAddTraits(selected ? .isSelected : [])
            HStack(spacing: 2) {
                BWIconButton(.clone, label: BWText["copySendLink"], size: .small) { actions.copyLink(of: send.id) }
                BWIconButton(.ellipsisV, label: BWText["options"], size: .small) { navigation.openSendMenuID = send.id }
                    .bwMenu(isOpen: Binding(get: { navigation.openSendMenuID == send.id },
                                            set: { if !$0 { navigation.openSendMenuID = nil } })) { menuItems(send) }
            }
            .environment(\.vaultRowActions, true)
            .environment(\.vaultRowSelected, selected)
            .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .background(selected ? Color.accentColor.mix(with: .black, by: 0.095)
                    : Color.accentColor.opacity(hoveredID == send.id ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            if selected { Capsule().fill(.white).frame(width: 3, height: 18).padding(.leading, 4) }
        }
        .onHover { inside in
            if inside { hoveredID = send.id } else if hoveredID == send.id { hoveredID = nil }
        }
    }

    private func marks(of send: VaultSendSummary, at time: Date) -> [(icon: BWIcon, text: String)] {
        var marks: [(icon: BWIcon, text: String)] = []
        if send.hasPassword { marks.append((.lock, BWText["passwordProtected"])) }
        if send.isDisabled { marks.append((.exclamationTriangle, BWText["sendNotCompliantWithYourOrgsPolicy"])) }
        if send.isExpired(at: time) { marks.append((.clock, BWText["expired"])) }
        if send.isMaxAccessCountReached { marks.append((.exclamationTriangle, BWText["maxAccessCountReached"])) }
        if send.isPendingDeletion(at: time) { marks.append((.trash, BWText["pendingDeletion"])) }
        return marks
    }

    private func menuItems(_ send: VaultSendSummary) -> [BWMenuItem] {
        var items = [BWMenuItem(BWText["copySendLink"], systemImage: "link") { actions.copyLink(of: send.id) }]
        if send.hasPassword {
            items.append(BWMenuItem(BWText["removePassword"], systemImage: "lock.open") { actions.removePassword(of: send.id) })
        }
        items.append(BWMenuItem(BWText["delete"], systemImage: "trash", kind: .danger) { actions.delete(send.id) })
        return items
    }


    @ViewBuilder
    private var emptyState: some View {
        if !navigation.sendSearch.trimmingCharacters(in: .whitespaces).isEmpty {
            StatusLockup(illustration: .noResults, title: BWText["sendsTitleNoSearchResults"],
                         description: BWText["sendsBodyNoSearchResults"]) { EmptyView() }
        } else {
            StatusLockup(illustration: .noSend, title: BWText["sendsTitleNoItems"], description: BWText["sendsBodyNoItems"]) {
                BWButton(BWText["createSendV2"], kind: .primary, isBlock: false) { navigation.isNewSendMenuOpen = true }
            }
        }
    }
}
