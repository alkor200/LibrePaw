import SwiftUI
import UIKit
import LibrePawKit

/// Destinations reachable from `PetDetailView`, pushed via `NavigationLink(value:)`.
///
/// Deliberately value-based rather than the eager `NavigationLink { Destination() }`
/// closure form: `PetDetailView.body` re-evaluates frequently (live WebSocket
/// position updates), and an eager destination closure gets re-invoked on every
/// such re-render, which tears down and rebuilds anything already pushed on top
/// of it, the push visually "snaps back" to this screen. Routing through a
/// `Hashable` value keeps the pushed destination stable across those re-renders.
private enum PetDetailRoute: Hashable {
    case findPet
    case trail
    case excursions
    case statistics
    case homes
    case sharePet
}

/// A single pet, as the map's panel shows it once tapped on the list or the
/// map, Find My style: who it is and where, Find and Directions as tiles,
/// and everything else about it as rows below, each pushed full screen
/// over the map and the panel. The map right behind it already shows where it is, so there's no
/// separate "View on Map" or speed/last update tiles here.
struct PetDetailView: View {
    let petRepository: PetRepository
    let locationService: LocationService
    /// While the pet is out, its walk so far and its route's color, from
    /// the map, which already keeps track of them.
    let walk: PetMapViewModel.ActiveWalk?
    let walkColor: Color?
    @State private var viewModel: PetDetailViewModel
    @State private var isShowingEditPet = false
    @State private var isShowingNavigationChoice = false
    @Environment(AppNavigation.self) private var navigation
    /// Shown in place of whatever `PetAnnotationView` would otherwise fetch,
    /// right after a successful edit, see its doc comment for why the fetch
    /// alone can't be relied on to notice the change.
    @State private var justSavedPhoto: UIImage?
    /// Briefly `true` after a long press copied the location line, for its
    /// "Copied" confirmation and haptic.
    @State private var didCopyLocation = false

    init(
        viewModel: PetDetailViewModel,
        petRepository: PetRepository,
        locationService: LocationService,
        walk: PetMapViewModel.ActiveWalk?,
        walkColor: Color?
    ) {
        self.petRepository = petRepository
        self.locationService = locationService
        self.walk = walk
        self.walkColor = walkColor
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        PanelPage {
            header
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                locationLine
                if viewModel.pet.lastPosition != nil {
                    tiles
                }
                actionsCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .navigationDestination(for: PetDetailRoute.self) { route in
            switch route {
            case .findPet:
                FindPetView(viewModel: FindPetViewModel(pet: viewModel.pet, petRepository: petRepository, locationService: locationService))
            case .trail:
                TrailView(viewModel: TrailViewModel(pet: viewModel.pet, petRepository: petRepository), petRepository: petRepository)
            case .statistics:
                StatsView(viewModel: StatsViewModel(pet: viewModel.pet, petRepository: petRepository))
            case .excursions:
                ExcursionsView(
                    viewModel: ExcursionsViewModel(pet: viewModel.pet, petRepository: petRepository),
                    petRepository: petRepository
                )
            case .homes:
                HomesView(
                    viewModel: HomesViewModel(pet: viewModel.pet, petRepository: petRepository),
                    petRepository: petRepository,
                    locationService: locationService
                )
            case .sharePet:
                SharePetView(viewModel: SharePetViewModel(pet: viewModel.pet, petRepository: petRepository))
            }
        }
        .task {
            await viewModel.loadIfStale()
        }
        .task {
            viewModel.startLiveUpdates()
        }
        .onDisappear {
            viewModel.stopLiveUpdates()
        }
        .sheet(isPresented: $isShowingEditPet) {
            EditPetView(pet: viewModel.pet, petRepository: petRepository) { newName in
                try await viewModel.rename(to: newName)
            } onSavePhoto: { jpegData in
                try await viewModel.setPhoto(jpegData: jpegData)
                justSavedPhoto = UIImage(data: jpegData)
                navigation.photoGeneration += 1
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            // Tapped, centers the map on the pet again, after the map was
            // moved away from it.
            Button {
                navigation.mapFocusPet = viewModel.pet
            } label: {
                PetAnnotationView(pet: viewModel.pet, petRepository: petRepository, size: 56, overrideImage: justSavedPhoto)
                    .id(navigation.photoGeneration)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottomTrailing) {
                // Editing a device (its name or photo) needs Traccar's own
                // `deviceReadonly`/`readonly` to both be clear, hidden
                // rather than left tappable toward a save that would just
                // fail (see ADR-0023).
                if viewModel.permissions?.canManageDevice == true {
                    Button {
                        isShowingEditPet = true
                    } label: {
                        Image(systemName: "pencil.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .tint)
                            .background(Color.appSurface, in: Circle())
                            .font(.title3)
                    }
                    .offset(x: 4, y: 4)
                    .accessibilityLabel(Text("Edit"))
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(viewModel.pet.name)
                        .font(.title2.bold())
                        .foregroundStyle(.appText)
                        .lineLimit(1)
                    batteryGauge
                }
                PetActivityLine(pet: viewModel.pet, walk: walk, walkColor: walkColor)
                    .font(.subheadline)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                withAnimation(.panelSpring) { navigation.clearFocus() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.appSecondaryText)
                    .frame(width: 32, height: 32)
                    .background(.appText.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    /// "≈" for a level estimated from the voltage, see `BatteryCurve`.
    @ViewBuilder
    private var batteryGauge: some View {
        if let battery = viewModel.battery {
            BatteryGauge(percent: battery.percent, isEstimate: battery.isEstimate, height: 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Battery"))
                .accessibilityValue(Text((battery.isEstimate ? "≈ " : "") + Formatting.percent(battery.percent)))
        }
    }

    // MARK: - Location

    /// The address when Traccar has one, otherwise the coordinates, plus
    /// how far away from here. A long press copies the address or
    /// coordinates, e.g. to paste into another maps app or a message.
    @ViewBuilder
    private var locationLine: some View {
        if let position = viewModel.pet.lastPosition {
            // Traccar only reports an address when a geocoder is configured
            // server-side, fall back to coordinates so this is never empty.
            let place = position.address.flatMap { $0.isEmpty ? nil : $0 } ?? formattedCoordinate(position.coordinate)
            let distance = locationService.coordinate.map { Formatting.distance($0.distanceMeters(to: position.coordinate)) }
            HStack(alignment: .firstTextBaseline) {
                Label([place, distance].compactMap { $0 }.joined(separator: " · "), systemImage: "mappin.and.ellipse")
                    .lineLimit(2)
                Spacer(minLength: 0)
                if didCopyLocation {
                    Label("Copied", systemImage: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(.tint)
                        .transition(.opacity)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.appSecondaryText)
            .contentShape(Rectangle())
            .onLongPressGesture {
                UIPasteboard.general.string = place
                withAnimation { didCopyLocation = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    withAnimation { didCopyLocation = false }
                }
            }
            .sensoryFeedback(.success, trigger: didCopyLocation) { _, copied in copied }
            .accessibilityHint(Text("Long press to copy"))
        } else {
            Label("No location yet", systemImage: "mappin.slash")
                .font(.subheadline)
                .foregroundStyle(.appSecondaryText)
        }
    }

    private func formattedCoordinate(_ coordinate: Coordinate) -> String {
        String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
    }

    // MARK: - Tiles

    private var tiles: some View {
        HStack(spacing: 10) {
            NavigationLink(value: PetDetailRoute.findPet) {
                tile("Find", systemImage: "location.north.circle.fill")
            }
            .buttonStyle(.plain)

            Button {
                if !NavigationApp.openIfOnlyOneInstalled(for: viewModel.pet) {
                    isShowingNavigationChoice = true
                }
            } label: {
                tile("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
            }
            .buttonStyle(.plain)
            .confirmationDialog(
                "Navigate to \(viewModel.pet.name)",
                isPresented: $isShowingNavigationChoice,
                titleVisibility: .visible
            ) {
                ForEach(NavigationApp.installed) { app in
                    Button(app.label) {
                        app.openDirections(to: viewModel.pet)
                    }
                }
            }
        }
    }

    private func tile(_ title: LocalizedStringKey, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.appPrimaryDark)
                // Symbols differ in height, a fixed frame keeps every
                // tile's title on one line with the others.
                .frame(height: 28)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.appText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.appSurface.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Actions

    private var actionsCard: some View {
        VStack(spacing: 0) {
            // Trail and Excursions are both built from Traccar's reports
            // endpoint, hidden together rather than leading somewhere that
            // would just error, when the account has reports disabled (see
            // ADR-0023). Already shown while the permissions are still
            // loading, and only removed once they turn out to deny it,
            // rather than inserted once they arrive: that pushed every row
            // below them down a moment after the screen appeared, often
            // mid-tap, so taps on Homes or Trail right after opening the
            // screen silently did nothing. The rare account without
            // reports that taps in that first moment gets the destination's
            // own error instead.
            if viewModel.permissions?.canViewExcursions != false {
                NavigationLink(value: PetDetailRoute.trail) {
                    actionRow(systemImage: "point.topleft.down.curvedto.point.bottomright.up", title: "Trail")
                }

                Divider().padding(.leading, 44).overlay(Color.appBorder)

                NavigationLink(value: PetDetailRoute.excursions) {
                    actionRow(systemImage: "pawprint.fill", title: "Excursions")
                }

                Divider().padding(.leading, 44).overlay(Color.appBorder)

                NavigationLink(value: PetDetailRoute.statistics) {
                    actionRow(systemImage: "chart.bar.xaxis", title: "Statistics")
                }

                Divider().padding(.leading, 44).overlay(Color.appBorder)
            }

            // Anyone can manage homes now (see ADR-0017/ADR-0018's
            // follow-up), a non-admin's home is only ever visible to
            // themselves, which `HomesView` explains, but there's no
            // reason to hide the screen entirely over that limitation:
            // viewing works even with read-only access, `HomesView` itself
            // hides the add/edit/delete affordances (see ADR-0023).
            NavigationLink(value: PetDetailRoute.homes) {
                actionRow(systemImage: "house.fill", title: "\(viewModel.pet.name)'s Homes")
            }

            // Sharing stays admin-only: granting another Traccar account
            // access to a device requires an administrator server-side,
            // confirmed against a live server, there's no non-admin path
            // to make this work at all, so the entry point is hidden
            // rather than leading somewhere useless.
            if viewModel.permissions?.isAdministrator == true {
                Divider().padding(.leading, 44).overlay(Color.appBorder)

                NavigationLink(value: PetDetailRoute.sharePet) {
                    actionRow(systemImage: "person.badge.plus", title: "Share \(viewModel.pet.name)")
                }
            }
        }
        .buttonStyle(.plain)
        .background(.appSurface.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func actionRow(systemImage: String, title: LocalizedStringKey) -> some View {
        HStack {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
                .frame(width: 28)
            Text(title)
                .foregroundStyle(.appText)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.appSecondaryText)
        }
        .padding()
        .contentShape(Rectangle())
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PetDetailView(
            viewModel: PetDetailViewModel(pet: .previewOnline, petRepository: PreviewPetRepository()),
            petRepository: PreviewPetRepository(),
            locationService: LocationService(),
            walk: nil,
            walkColor: nil
        )
    }
    .environment(AppNavigation())
}
#endif
