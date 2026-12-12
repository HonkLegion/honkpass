import SwiftUI

/// The same actions stay available when only the icons fit beside the selection count.
public struct BWBulkActionsBar: View {
    private let count: Int
    private let onClear: () -> Void
    private let actions: [BWMenuItem]

    public init(count: Int, onClear: @escaping () -> Void, actions: [BWMenuItem]) {
        self.count = count
        self.onClear = onClear
        self.actions = actions
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(showsTitles: true, showsCountLabel: true)
            bar(showsTitles: false, showsCountLabel: true)
            bar(showsTitles: false, showsCountLabel: false)
        }
        .padding(6)
        .background { VaultMenuSurface() }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(BWText["bulkActionsBar"])
    }

    private func bar(showsTitles: Bool, showsCountLabel: Bool) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 5) {
                Text(String(count)).fontWeight(.semibold).monospacedDigit()
                if showsCountLabel { Text(BWText["selectedLowercase"]).foregroundStyle(.secondary) }
            }
            .padding(.leading, 9)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) \(BWText["selectedLowercase"])")
            BarButton(item: BWMenuItem(BWText["clear"], systemImage: "xmark.circle", action: onClear), showsTitle: false)
            Divider().frame(height: 19).padding(.horizontal, 3)
            ForEach(Array(actions.enumerated()), id: \.offset) { _, item in
                BarButton(item: item, showsTitle: showsTitles)
            }
        }
        .font(.system(size: 13))
        .fixedSize()
    }

    private struct BarButton: View {
        let item: BWMenuItem
        let showsTitle: Bool
        @State private var hovered = false

        var body: some View {
            Button(action: item.action) {
                HStack(spacing: 6) {
                    if let image = item.systemImage { Image(systemName: image).font(.system(size: 14)) }
                    if showsTitle { Text(item.title) }
                }
                .foregroundStyle(item.kind == .danger ? Color.theme(.vaultDanger) : Color.primary)
                .padding(.horizontal, showsTitle ? 9 : 0)
                .frame(minWidth: 32, minHeight: 32)
                .background(Color.primary.opacity(hovered ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .accessibilityLabel(item.title)
            .help(item.title)
        }
    }
}
