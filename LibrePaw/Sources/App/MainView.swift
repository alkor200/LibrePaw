import SwiftUI
import LibrePawKit

/// The authenticated app's root UI, laid out like Find My: the map, full
/// screen, with a floating glass panel over it holding the Pets and
/// Settings tabs (see `MapPanel`). A pet's Trail, Excursions and so on
/// push full screen over both, a map in a panel over a map read as a
/// frame around the wrong screen.
struct MainView: View {
    let session: StoredSession
    let petRepository: PetRepository
    let locationService: LocationService
    let onLogOut: () -> Void
    @State private var mapViewModel: PetMapViewModel
    @State private var petListViewModel: PetListViewModel
    /// How tall the selected tab's page would like to be, see
    /// `PanelPage`.
    @State private var contentHeight: CGFloat = 0
    @Environment(AppNavigation.self) private var navigation

    init(session: StoredSession, petRepository: PetRepository, locationService: LocationService, onLogOut: @escaping () -> Void) {
        self.session = session
        self.petRepository = petRepository
        self.locationService = locationService
        self.onLogOut = onLogOut
        _mapViewModel = State(initialValue: PetMapViewModel(petRepository: petRepository))
        _petListViewModel = State(initialValue: PetListViewModel(petRepository: petRepository))
    }

    var body: some View {
        @Bindable var navigation = navigation
        NavigationStack(path: $navigation.path) {
            mapAndPanel
                .toolbar(.hidden, for: .navigationBar)
        }
        .task { petListViewModel.startLiveUpdates() }
        .onDisappear { petListViewModel.stopLiveUpdates() }
    }

    private var mapAndPanel: some View {
        @Bindable var navigation = navigation
        return GeometryReader { geometry in
            let layout = MapPanelLayout(
                size: geometry.size,
                safeAreaInsets: geometry.safeAreaInsets,
                contentHeight: contentHeight
            )
            ZStack(alignment: .bottom) {
                PetMapView(
                    viewModel: mapViewModel,
                    petRepository: petRepository,
                    locationService: locationService,
                    coveredBottomHeight: layout.coveredHeight(for: navigation.detent),
                    coveredTopHeight: geometry.safeAreaInsets.top,
                    // MapLibre already keeps its ornaments above the home
                    // indicator, counting that inset twice left the logo
                    // about 40 points above the collapsed panel.
                    ornamentBottomInset: layout.coveredHeight(for: .collapsed) - geometry.safeAreaInsets.bottom
                )

                MapPanel(
                    layout: layout,
                    detent: $navigation.detent,
                    selectedTab: $navigation.selectedTab,
                    onReselectTab: reselect,
                    onContentHeightChange: { contentHeight = $0 }
                ) {
                    switch navigation.selectedTab {
                    case .pets:
                        PetsPanel(
                            listViewModel: petListViewModel,
                            mapViewModel: mapViewModel,
                            petRepository: petRepository,
                            locationService: locationService
                        )
                    case .settings:
                        SettingsView(session: session, onLogOut: onLogOut)
                    }
                }
                .padding(.horizontal, MapPanelLayout.horizontalMargin)
                .padding(.bottom, layout.bottomMargin)
            }
            // Measured from the screen's real bottom edge, `layout` already
            // has the home indicator's inset. The map only needs the top
            // inset, for its own buttons below the status bar.
            .ignoresSafeArea(.container, edges: .bottom)
        }
        // The panel's heights are worked out from the whole screen, not
        // what the keyboard leaves of it, nothing in it takes text input.
        .ignoresSafeArea(.keyboard)
    }

    /// The Pets tab tapped while already showing: out of a focused pet,
    /// back to the list.
    private func reselect(_ tab: PanelTab) {
        guard tab == .pets else { return }
        navigation.clearFocus()
    }
}
