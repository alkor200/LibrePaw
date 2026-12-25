import SwiftUI

/// Where the map's panel sits and how tall it is at each `PanelDetent`,
/// for one screen size and what the panel shows. Shared with the map
/// itself, which keeps its pets and ornaments clear of whatever the panel
/// covers.
struct MapPanelLayout {
    /// The screen's safe area, as an outer `GeometryReader` reports it.
    let size: CGSize
    let safeAreaInsets: EdgeInsets
    /// How tall the selected tab's content would like to be, see
    /// `PanelPage`.
    var contentHeight: CGFloat

    static let horizontalMargin: CGFloat = 10
    /// Just the grabber (20) and the tab bar (62, plus 8 below it).
    static let collapsedHeight: CGFloat = 90

    private var screenHeight: CGFloat { size.height + safeAreaInsets.top + safeAreaInsets.bottom }

    /// Between the panel and the screen's bottom edge, level with where
    /// the system's own floating tab bar sits on a phone with a home
    /// indicator.
    var bottomMargin: CGFloat { max(safeAreaInsets.bottom - 14, 10) }

    /// Up to just below the status bar.
    private var maximumHeight: CGFloat {
        max(Self.collapsedHeight, screenHeight - safeAreaInsets.top - 8 - bottomMargin)
    }

    func height(for detent: PanelDetent) -> CGFloat {
        switch detent {
        case .collapsed:
            Self.collapsedHeight
        case .expanded:
            // Only as far up as the content needs, the rest of the map
            // stays in view.
            min(maximumHeight, Self.collapsedHeight + contentHeight)
        }
    }

    /// How much of the screen, measured up from its bottom edge, the panel
    /// covers at `detent`.
    func coveredHeight(for detent: PanelDetent) -> CGFloat {
        height(for: detent) + bottomMargin
    }
}

/// A floating Liquid Glass panel over the map, modeled on Find My's: a
/// grabber on top, a tab bar at the bottom, and the selected tab's content
/// in between, shown as far as the panel is pulled up, never further than
/// that content needs. Dragging the grabber, the tab bar, or any
/// `panelDragHandle()` inside the content moves it between its detents.
struct MapPanel<Content: View>: View {
    let layout: MapPanelLayout
    @Binding var detent: PanelDetent
    @Binding var selectedTab: PanelTab
    /// The already selected tab tapped again, to go back to its start.
    let onReselectTab: (PanelTab) -> Void
    /// Where a `PanelPage` inside reports how tall it would like to be.
    let onContentHeightChange: (CGFloat) -> Void
    @ViewBuilder let content: Content

    /// How far the current drag has moved the panel, positive downward.
    @State private var dragTranslation: CGFloat = 0
    @Namespace private var tabSelection

    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 34, style: .continuous) }

    private var restingHeight: CGFloat { layout.height(for: detent) }

    private var currentHeight: CGFloat {
        let minimum = layout.height(for: .collapsed)
        let maximum = layout.height(for: .expanded)
        let height = restingHeight - dragTranslation
        // Resists, rather than stops, a drag past either end.
        if height < minimum { return minimum - rubberBand(minimum - height) }
        if height > maximum { return maximum + rubberBand(height - maximum) }
        return height
    }

    /// Fades the content in over the first stretch above the collapsed
    /// height, so a barely opened panel isn't a squashed sliver of it.
    private var contentOpacity: Double {
        min(1, max(0, (currentHeight - MapPanelLayout.collapsedHeight) / 80))
    }

    var body: some View {
        VStack(spacing: 0) {
            grabber
            // Exactly the room left between grabber and tab bar, cut off
            // at its edges. Left to size itself, content that can't shrink
            // below its own header pushed the grabber out the top and the
            // tab bar out the bottom of a collapsed panel (confirmed live).
            content
                .frame(maxWidth: .infinity)
                .frame(height: max(0, currentHeight - MapPanelLayout.collapsedHeight), alignment: .top)
                .clipped()
                .opacity(contentOpacity)
                .allowsHitTesting(contentOpacity > 0.5)
            tabBar
                .panelDragHandle()
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        }
        .frame(height: currentHeight)
        .clipShape(Self.shape)
        .panelGlass(in: Self.shape)
        // Follows its content growing or shrinking (a pet focused, the
        // list back) smoothly rather than in a jump.
        .animation(.panelSpring, value: layout.height(for: detent))
        .environment(\.panelActions, PanelActions(
            dragChanged: dragChanged,
            dragEnded: dragEnded,
            contentHeightChanged: contentHeightChanged
        ))
    }

    // MARK: - Grabber

    private var grabber: some View {
        Capsule()
            .fill(.appSecondaryText.opacity(0.5))
            .frame(width: 38, height: 5)
            .frame(maxWidth: .infinity)
            .frame(height: 20)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.panelSpring) {
                    detent = detent == .collapsed ? .expanded : .collapsed
                }
            }
            .panelDragHandle()
            .accessibilityElement()
            .accessibilityLabel(Text("Panel"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAdjustableAction { direction in
                let all = PanelDetent.allCases
                guard let index = all.firstIndex(of: detent) else { return }
                let next = direction == .increment ? index + 1 : index - 1
                guard all.indices.contains(next) else { return }
                withAnimation(.panelSpring) { detent = all[next] }
            }
    }

    // MARK: - Tab bar

    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton(.pets, title: "Pets", systemImage: "pawprint.fill")
            tabButton(.settings, title: "Settings", systemImage: "gearshape.fill")
        }
        .padding(4)
        .background(.appText.opacity(0.05), in: Capsule())
    }

    private func tabButton(_ tab: PanelTab, title: LocalizedStringKey, systemImage: String) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            withAnimation(.panelSpring) {
                if isSelected {
                    onReselectTab(tab)
                } else {
                    selectedTab = tab
                }
                if detent == .collapsed {
                    detent = .expanded
                }
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(isSelected ? .appPrimaryDark : .appText)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background {
                if isSelected {
                    Capsule()
                        .fill(.appText.opacity(0.08))
                        .matchedGeometryEffect(id: "selection", in: tabSelection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Dragging

    private func contentHeightChanged(_ height: CGFloat) {
        onContentHeightChange(height)
    }

    private func dragChanged(_ translation: CGFloat) {
        dragTranslation = translation
    }

    /// Settles on whichever detent is closest to where the drag would have
    /// coasted to, so a quick flick carries on to the next one.
    private func dragEnded(_ predictedTranslation: CGFloat) {
        let projected = restingHeight - predictedTranslation
        let nearest = PanelDetent.allCases.min {
            abs(layout.height(for: $0) - projected) < abs(layout.height(for: $1) - projected)
        } ?? detent
        withAnimation(.panelSpring) {
            detent = nearest
            dragTranslation = 0
        }
    }

    private func rubberBand(_ overshoot: CGFloat) -> CGFloat {
        let limit: CGFloat = 60
        return limit * (1 - 1 / (overshoot / limit + 1))
    }
}

/// A tab's title at the top of the panel, Find My style.
struct PanelHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        HStack {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(.appText)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One screen of the panel: a header that stays put and doubles as a drag
/// handle, and content below it that scrolls once it doesn't fit. Tells the
/// panel how tall both together would like to be, so it only rises that
/// far.
struct PanelPage<Header: View, Content: View>: View {
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @Environment(\.panelActions) private var panelActions
    @State private var headerHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            header
                .contentShape(Rectangle())
                .panelDragHandle()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    headerHeight = $0
                    report()
                }
            ScrollView {
                // Inside the scroll view, so its own height, not however
                // much of it the panel has room for right now.
                content
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        contentHeight = $0
                        report()
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear(perform: report)
    }

    private func report() {
        panelActions?.contentHeightChanged(headerHeight + contentHeight)
    }
}

/// What the panel hands down to its content: its drag, so a header inside
/// it can be a drag handle too (see `panelDragHandle()`), and where to
/// report how tall that content would like to be (see `PanelPage`).
struct PanelActions: Sendable {
    /// The drag's translation so far, positive downward.
    let dragChanged: @MainActor (CGFloat) -> Void
    /// Where the drag would end if it coasted on, positive downward.
    let dragEnded: @MainActor (CGFloat) -> Void
    let contentHeightChanged: @MainActor (CGFloat) -> Void
}

private struct PanelActionsKey: EnvironmentKey {
    static let defaultValue: PanelActions? = nil
}

extension EnvironmentValues {
    var panelActions: PanelActions? {
        get { self[PanelActionsKey.self] }
        set { self[PanelActionsKey.self] = newValue }
    }
}

private struct PanelDragHandle: ViewModifier {
    @Environment(\.panelActions) private var panelActions

    func body(content: Content) -> some View {
        // In the global space, the panel's own frame moves along with the
        // finger, in its local space the translation would chase itself.
        // Simultaneous, so buttons inside a handle still get their taps.
        content.simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { panelActions?.dragChanged($0.translation.height) }
                .onEnded { panelActions?.dragEnded($0.predictedEndTranslation.height) }
        )
    }
}

extension View {
    /// Lets dragging this view pull the enclosing `MapPanel` up or down.
    func panelDragHandle() -> some View {
        modifier(PanelDragHandle())
    }

    /// Liquid Glass where the system has it, a material before that.
    @ViewBuilder
    fileprivate func panelGlass(in shape: some Shape) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }
}

extension Animation {
    static var panelSpring: Animation { .spring(response: 0.38, dampingFraction: 0.86) }
}
