import SwiftUI
import LibrePawKit

/// The two tabs at the bottom of the map's panel, see `MapPanel`.
enum PanelTab: Hashable {
    case pets
    case settings
}

/// How far the map's panel is pulled up: only its tab bar, or as far as
/// its content needs (see `MapPanelLayout.height(for:)`).
enum PanelDetent: Hashable, CaseIterable {
    case collapsed
    case expanded
}

/// The app's navigation, injected into the environment from `RootView`:
/// which tab the map's panel shows, how far it's pulled up, the pet it's
/// focused on, and what's pushed on top of that. A view inside the panel
/// (a pet's row) or on the map itself (a tapped pin) changes these to move
/// the whole screen at once, instead of each keeping its own copy.
@Observable
@MainActor
final class AppNavigation {
    var selectedTab: PanelTab = .pets
    var detent: PanelDetent = .expanded

    /// The pet whose detail the panel shows instead of the list, `nil` for
    /// the list itself.
    var focusedPetID: Int?

    /// What a focused pet's `PetDetailView` pushed (Find, Trail,
    /// Excursions, Homes, Share), full screen over the map and its panel.
    /// Type-erased, `PetDetailRoute` is private to that view.
    var path = NavigationPath()

    /// Set to move the map's camera to a specific pet. A one-shot signal
    /// `PetMapView` observes and clears once consumed, the map itself is a
    /// single, long-lived view.
    var mapFocusPet: Pet?

    /// Bumped whenever a pet's photo is saved. Traccar always names an
    /// uploaded photo "device.jpg" (see `PetAnnotationView.overrideImage`),
    /// so a changed photo leaves `photoURL` untouched, the map's pins and
    /// the panel's avatars re-fetch on this instead.
    var photoGeneration = 0

    /// Shows `pet`'s detail in the panel and centers the map on it.
    func focus(on pet: Pet) {
        selectedTab = .pets
        path = NavigationPath()
        focusedPetID = pet.id
        detent = .expanded
        mapFocusPet = pet
    }

    /// Back from a pet's detail to the list of all pets.
    func clearFocus() {
        focusedPetID = nil
    }
}
