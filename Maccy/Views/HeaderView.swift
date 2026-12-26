import SwiftUI

struct HeaderView: View {
  @State private var appState = AppState.shared

  let controller: SlideoutController
  @FocusState.Binding var searchFocused: Bool

  var previewPlacement: SlideoutPlacement {
    return controller.placement
  }

  var body: some View {
    HStack(alignment: .center, spacing: 8) {
      ListHeaderView(
        searchFocused: $searchFocused,
        searchQuery: $appState.history.searchQuery
      )

      let total = appState.history.totalCount
      let count = appState.history.searchQuery.isEmpty ? "\(total)" : "\(appState.history.items.count) / \(total)"
      Text(verbatim: count)
        .font(.callout.monospacedDigit())
        .foregroundStyle(.secondary)
        .fixedSize()
        .accessibilityIdentifier("history-count")

      ToolbarButton {
        controller.togglePreview()
      } label: {
        Image(
          systemName: previewPlacement == .right
            ? "sidebar.left" : "sidebar.right"
        )
      }
      .shortcutKeyHelp(
        name: .togglePreview,
        key: controller.state.isOpen ? "ClosePreview" : "OpenPreview",
        tableName: "PreviewItemView",
        replacementKey: "previewKey"
      )
      .foregroundStyle(.secondary)
      .frame(width: 32, height: 32)
    }
    .padding(.horizontal, Popup.horizontalPadding)
    .frame(height: Popup.searchFieldHeight)
    .opacity(appState.searchVisible ? 1 : 0)
    .allowsHitTesting(appState.searchVisible)
    .accessibilityHidden(!appState.searchVisible)
    .layoutPriority(1)
    .padding(.top, Popup.verticalPadding)
    .frame(maxHeight: !appState.searchVisible ? 0 : nil, alignment: .top)
    .readHeight(appState, into: \.popup.headerHeight)
  }
}
