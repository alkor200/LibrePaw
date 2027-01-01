import SwiftUI
import MapLibre
import MapLibreSwiftDSL
import MapLibreSwiftUI
import CoreLocation
import LibrePawKit

struct PetMapView: View {
    let viewModel: PetMapViewModel
    let petRepository: PetRepository
    let locationService: LocationService
    /// How much of the screen, up from its bottom edge, the panel covers
    /// right now (see `MapPanelLayout.coveredHeight(for:)`). A focused pet
    /// is centered in what's left above it, not behind it.
    let coveredBottomHeight: CGFloat
    /// The status bar's height, kept clear the same way.
    let coveredTopHeight: CGFloat
    /// Lifts MapLibre's own ornament row (logo, attribution) to sit just
    /// above the collapsed panel, so it's only ever hidden while the panel
    /// is pulled up. On top of the screen's safe area, which MapLibre adds
    /// itself.
    let ornamentBottomInset: CGFloat
    @State private var camera: MapViewCamera = .default()
    /// A snapshot of `PetAnnotationView` per pet (photo included), fed to
    /// `SymbolStyleLayer` as a per-feature icon. Populated by the
    /// `.task(id:)` below, keyed on every pet's ``PinRenderKey`` so a pet
    /// that only gets its first position after this view has already
    /// appeared still gets rendered (a plain `.task` without `id:` only
    /// ever runs once, against whatever `petsWithPosition` was at first
    /// appearance, confirmed live: with a `.task` plain, a pet whose
    /// position arrived after mount kept the fallback icon forever).
    @State private var pinImages: [Int: UIImage] = [:]
    /// What each of `pinImages` was rendered from. A pin is re-rendered
    /// whenever its pet's key changes, not just rendered once per pet id,
    /// otherwise the status ring stayed whatever color it first had (an
    /// offline pet kept its green ring) and a newly saved photo never
    /// showed up on the map.
    @State private var pinRenderKeys: [Int: PinRenderKey] = [:]
    /// Which pet's long-press asked for a navigation app chooser; `nil`
    /// dismisses the dialog.
    @State private var navigationChoicePet: Pet?
    @Environment(AppNavigation.self) private var navigation
    @Environment(\.colorScheme) private var colorScheme

    private static let petLayerID = "pet-pins"
    private static let walkLayerIDPrefix = "active-walk-"
    private static let fallbackPinImage = UIImage(systemName: "pawprint.circle.fill")!
        .withTintColor(.gray, renderingMode: .alwaysOriginal)

    var body: some View {
        mapContent
            .ignoresSafeArea()
            // Outside the full-bleed map rather than on it, so it keeps clear
            // of the status bar on its own: on the map, which ignores the safe
            // area, neither `.safeAreaPadding` nor a reader's top inset
            // (0 there) did.
            .overlay(alignment: .top) {
                if let errorMessage = viewModel.errorMessage {
                    Label(errorMessage, systemImage: "wifi.exclamationmark")
                        .font(.footnote)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.thinMaterial, in: Capsule())
                        .padding(.top, 8)
                }
            }
            // Top right, where Find My keeps its own map controls, the
            // bottom of the screen belongs to the panel. Below MapLibre's
            // compass, which appears in the same corner once the map is
            // rotated and otherwise sat right underneath the button.
            .overlay(alignment: .topTrailing) {
                Button {
                    locationService.requestAuthorizationIfNeeded()
                    if let coordinate = locationService.coordinate?.clLocationCoordinate2D {
                        center(on: coordinate)
                    }
                } label: {
                    Image(systemName: "location.fill")
                        .mapControlButtonStyle()
                }
                .padding(.trailing, 12)
                .padding(.top, 60)
            }
    }

    private var mapContent: some View {
        MapView(styleURL: OpenFreeMapStyle.url(for: colorScheme), camera: $camera) {
            // Routes of the pets out right now, below the pins so a pin
            // always sits on top of its own route's end.
            for walk in viewModel.activeWalks where walk.trail.count > 1 {
                let walkSource = ShapeSource(identifier: "\(Self.walkLayerIDPrefix)\(walk.petID)") {
                    MLNPolylineFeature(coordinates: walk.trail.map(\.coordinate.clLocationCoordinate2D))
                }
                LineStyleLayer(identifier: "\(Self.walkLayerIDPrefix)\(walk.petID)", source: walkSource)
                    .lineCap(.round)
                    .lineJoin(.round)
                    .lineColor(viewModel.walkColor(forPetID: walk.petID) ?? PetMapViewModel.walkPalette[0])
                    .lineWidth(4)
            }

            // The whole layer only added once there's at least one pet, and
            // `mappings` below always has at least one entry whenever it
            // is: an empty `mappings` dictionary crashes MapLibre's style
            // engine outright ("Expected at least 4 arguments, but found
            // only 2", confirmed live) rather than just matching nothing,
            // which it otherwise would on every very first render, before
            // `pinImages` has anything in it yet (`renderPinImage(for:)`
            // is async). `effectivePinImages` papers over that gap with
            // the fallback icon per pet until the real photo is ready.
            if !viewModel.petsWithPosition.isEmpty {
                let petSource = ShapeSource(identifier: "pets") {
                    for pet in viewModel.petsWithPosition {
                        if let position = pet.lastPosition {
                            MLNPointFeature(coordinate: position.coordinate.clLocationCoordinate2D) { feature in
                                feature.attributes["petId"] = pet.id
                            }
                        }
                    }
                }

                let effectivePinImages = Dictionary(uniqueKeysWithValues: viewModel.petsWithPosition.map { pet in
                    (AnyHashable(pet.id), pinImages[pet.id] ?? Self.fallbackPinImage)
                })

                SymbolStyleLayer(identifier: Self.petLayerID, source: petSource)
                    .iconImage(featurePropertyNamed: "petId", mappings: effectivePinImages, default: Self.fallbackPinImage)
                    .iconAllowsOverlap(true)
            }
        }
        // Pushes MapLibre's own built-in ornaments (logo, attribution,
        // compass) up to sit just above the collapsed panel.
        .mapContentInset(UIEdgeInsets(top: 0, left: 0, bottom: ornamentBottomInset, right: 0))
        // `showsUserLocation` has no DSL-level modifier yet (see
        // `unsafeMapViewControllerModifier`'s own doc comment, which gives
        // this exact example), unlike the MapKit version's `UserAnnotation()`.
        .unsafeMapViewControllerModifier { controller in
            controller.mapView.showsUserLocation = true
        }
        // Limitation: unlike the MapKit version's `.contextMenu`
        // (anchored right over the pressed pin), MapLibreSwiftUI's
        // `onLongPressMapGesture` only gives a coordinate, no built-in
        // feature hit-testing for long press (`onTapMapGesture(on:)` has
        // that, long press doesn't). Approximated here by nearest pet
        // within a small radius rather than true hit-testing, and
        // presented as a confirmationDialog (always a bottom sheet on
        // iPhone, see the fix earlier this session for why that's not
        // anchored either way).
        .onTapMapGesture(on: [Self.petLayerID]) { _, features in
            guard let petId = features.first?.attributes["petId"] as? Int,
                  let pet = viewModel.petsWithPosition.first(where: { $0.id == petId }) else { return }
            withAnimation(.panelSpring) {
                navigation.focus(on: pet)
            }
        }
        .onLongPressMapGesture { context in
            guard let pet = nearestPet(to: Coordinate(context.coordinate)) else { return }
            if !NavigationApp.openIfOnlyOneInstalled(for: pet) {
                navigationChoicePet = pet
            }
        }
        .confirmationDialog(
            "Navigate to \(navigationChoicePet?.name ?? "")",
            isPresented: Binding(
                get: { navigationChoicePet != nil },
                set: { if !$0 { navigationChoicePet = nil } }
            ),
            titleVisibility: .visible,
            presenting: navigationChoicePet
        ) { pet in
            ForEach(NavigationApp.installed) { app in
                Button(app.label) {
                    app.openDirections(to: pet)
                }
            }
        }
        .onChange(of: navigation.mapFocusPet) { _, pet in
            guard let pet else { return }
            focus(on: pet)
            navigation.mapFocusPet = nil
        }
        // The panel grows or shrinks to fit what it shows (a pet's detail
        // is taller than the list, Settings taller still), keep a focused
        // pet, or else every pet, in view above it.
        .onChange(of: coveredBottomHeight) {
            if let id = navigation.focusedPetID, let pet = viewModel.pets.first(where: { $0.id == id }) {
                focus(on: pet)
            } else {
                fitCameraToAllPets()
            }
        }
        .onChange(of: viewModel.petsWithPosition.map(\.id)) {
            fitCameraToAllPets()
        }
        .task(id: viewModel.petsWithPosition.map { PinRenderRequest(petID: $0.id, key: pinRenderKey(for: $0)) }) {
            for pet in viewModel.petsWithPosition {
                let key = pinRenderKey(for: pet)
                guard pinRenderKeys[pet.id] != key else { continue }
                let image = await renderPinImage(for: pet)
                // A cancelled photo fetch renders without the photo, don't
                // let that replace a good pin or mark this key as done.
                guard !Task.isCancelled else { return }
                pinImages[pet.id] = image
                pinRenderKeys[pet.id] = key
            }
        }
        .task {
            viewModel.startLiveUpdates()
            locationService.requestAuthorizationIfNeeded()
            locationService.startUpdating()
        }
        .onDisappear {
            viewModel.stopLiveUpdates()
            locationService.stopUpdating()
        }
    }

    private struct PinRenderKey: Hashable {
        let status: Pet.Status
        let photoURL: URL?
        let photoGeneration: Int
    }

    private struct PinRenderRequest: Hashable {
        let petID: Int
        let key: PinRenderKey
    }

    private func pinRenderKey(for pet: Pet) -> PinRenderKey {
        PinRenderKey(status: pet.status, photoURL: pet.photoURL, photoGeneration: navigation.photoGeneration)
    }

    /// Renders a snapshot of `PetAnnotationView` (fetching the photo once,
    /// up front, via `overrideImage` rather than letting the view's own
    /// `.task` fetch it, since `ImageRenderer.uiImage` is read synchronously
    /// right after construction and wouldn't wait for that).
    private func renderPinImage(for pet: Pet) async -> UIImage {
        let photoData = try? await petRepository.fetchPhoto(for: pet)
        let photo = photoData.flatMap { UIImage(data: $0) }
        // `ImageRenderer` captures exactly `PetAnnotationView`'s own frame
        // (its `size` parameter), with no room for its `.shadow(radius:)`
        // to render into, so without this padding the shadow got hard
        // clipped at the circle's edge (confirmed live: a visibly
        // pixelated, cut-off ring around the pin).
        let renderer = ImageRenderer(content: PetAnnotationView(pet: pet, petRepository: petRepository, overrideImage: photo).padding(6))
        renderer.scale = UIScreen.main.scale
        renderer.isOpaque = false
        return renderer.uiImage ?? Self.fallbackPinImage
    }

    /// Long press only gives a coordinate (see the comment on
    /// `onLongPressMapGesture` above), approximated here as "the nearest
    /// pet, if close enough to plausibly be the one pressed".
    private func nearestPet(to coordinate: Coordinate, maximumDistanceMeters: Double = 50) -> Pet? {
        viewModel.petsWithPosition
            .compactMap { pet -> (Pet, Double)? in
                guard let position = pet.lastPosition else { return nil }
                return (pet, coordinate.distanceMeters(to: position.coordinate))
            }
            .filter { $0.1 <= maximumDistanceMeters }
            .min { $0.1 < $1.1 }
            .map(\.0)
    }

    /// Shows `pet` above the panel: its walk's whole route so far while
    /// it's out, otherwise just where it is.
    private func focus(on pet: Pet) {
        let current = viewModel.pets.first { $0.id == pet.id } ?? pet
        if let walk = viewModel.activeWalks.first(where: { $0.petID == pet.id }), walk.trail.count > 1 {
            let coordinates = walk.trail.map(\.coordinate.clLocationCoordinate2D)
            guard let fitted = MapViewCamera.fitting(coordinates, edgePadding: UIEdgeInsets(top: coveredTopHeight + 60, left: 40, bottom: coveredBottomHeight + 40, right: 40)) else { return }
            withAnimation {
                camera = fitted
            }
        } else if let coordinate = current.lastPosition?.coordinate.clLocationCoordinate2D {
            center(on: coordinate)
        }
    }

    /// Centers `coordinate` in the part of the map the panel and the
    /// status bar leave visible, by moving the camera's own center south
    /// by half the difference between the two. Plain `.center` has no edge padding of its own, and
    /// a single point is the case `.showcase` can't fit (see
    /// `MapViewCamera.fitting`).
    private func center(on coordinate: CLLocationCoordinate2D, zoom: Double = 16) {
        // MapLibre's world is 512 points wide at zoom 0.
        let metersPerPoint = 40_075_016.686 * cos(coordinate.latitude * .pi / 180) / (512 * pow(2, zoom))
        let latitudeShift = (coveredBottomHeight - coveredTopHeight) / 2 * metersPerPoint / 111_320
        withAnimation {
            camera = .center(CLLocationCoordinate2D(latitude: coordinate.latitude - latitudeShift, longitude: coordinate.longitude), zoom: zoom)
        }
    }

    private func fitCameraToAllPets() {
        let coordinates = viewModel.petsWithPosition.compactMap { $0.lastPosition?.coordinate.clLocationCoordinate2D }
        if coordinates.count == 1 {
            center(on: coordinates[0])
            return
        }
        guard let fitted = MapViewCamera.fitting(coordinates, edgePadding: UIEdgeInsets(top: coveredTopHeight + 60, left: 40, bottom: coveredBottomHeight + 40, right: 40)) else { return }
        withAnimation {
            camera = fitted
        }
    }
}

extension PetMapViewModel {
    /// One color per pet out at the same time, its route on the map and
    /// its dot in the panel, the app's own green first.
    static let walkPalette: [UIColor] = [UIColor(Color.appPrimaryDark), .systemOrange, .systemBlue, .systemPurple, .systemPink, .systemTeal]

    /// The color of `petID`'s walk, `nil` while it isn't out.
    func walkColor(forPetID petID: Int) -> UIColor? {
        activeWalks.firstIndex { $0.petID == petID }.map { Self.walkPalette[$0 % Self.walkPalette.count] }
    }
}
