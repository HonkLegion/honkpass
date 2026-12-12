import SwiftUI

/// The generator exposes the same selection to mouse, keyboard and VoiceOver.
public struct BWTabs<ID: Hashable>: View {
    private let tabs: [(id: ID, label: String)]
    @Binding private var selection: ID

    public init(_ tabs: [(id: ID, label: String)], selection: Binding<ID>) {
        self.tabs = tabs
        _selection = selection
    }

    public var body: some View {
        Picker(BWText["type"], selection: $selection) {
            ForEach(tabs, id: \.id) { tab in
                Text(tab.label).tag(tab.id)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.large)
        .frame(maxWidth: .infinity)
    }
}
