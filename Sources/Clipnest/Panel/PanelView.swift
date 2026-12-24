import AppKit
import SwiftUI

struct PanelView: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var store: Store
    @FocusState private var searchFocused: Bool

    var body: some View {
        let list = store.results
        VStack(spacing: 12) {
            TopBar(searchFocused: $searchFocused)
            if list.isEmpty {
                EmptyStateView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                                CardView(item: item, index: idx, selected: idx == state.selection)
                                    .id(item.id)
                                    .onTapGesture(count: 2) { PanelController.shared.paste(item) }
                                    .simultaneousGesture(TapGesture().onEnded { state.selection = idx })
                                    .contextMenu { CardMenu(item: item) }
                                    .onDrag { DragProvider.provider(for: item) }
                                    .onAppear { store.loadMoreIfNeeded(currentIndex: idx) }
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: state.selection) { _, new in
                        guard list.indices.contains(new) else { return }
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(list[new].id, anchor: .center) }
                    }
                    .onChange(of: state.scrollResetToken) { _, _ in
                        if let first = list.first { proxy.scrollTo(first.id, anchor: .leading) }
                    }
                }
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VisualEffectBackground())
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5) }
        .onChange(of: state.focusToken) { _, _ in searchFocused = true }
        .onChange(of: state.query) { _, _ in state.selection = 0 }
        .onAppear { searchFocused = true }
    }
}
