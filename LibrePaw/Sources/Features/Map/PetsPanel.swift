import SwiftUI
import LibrePawKit

/// The map panel's Pets tab: every pet as a row, Find My style, and once
/// one is tapped, that pet's `PetDetailView` in its place, from where its
/// Trail, Excursions and so on are pushed full screen, over map and panel.
struct PetsPanel: View {
    let listViewModel: PetListViewModel
    let mapViewModel: PetMapViewModel
    let petRepository: PetRepository
    let locationService: LocationService
    @Environment(AppNavigation.self) private var navigation

    @ViewBuilder
    var body: some View {
        if let focusedPet {
            PetDetailView(
                viewModel: PetDetailViewModel(pet: focusedPet, petRepository: petRepository),
                petRepository: petRepository,
                locationService: locationService,
                walk: mapViewModel.activeWalks.first { $0.petID == focusedPet.id },
                walkColor: mapViewModel.walkColor(forPetID: focusedPet.id).map(Color.init)
            )
            // A fresh view model per pet, rather than the first one's
            // carrying over to the next.
            .id(focusedPet.id)
            .transition(.opacity)
        } else {
            list
                .transition(.opacity)
        }
    }

    private var pets: [Pet] {
        if case .loaded(let pets) = listViewModel.state { return pets }
        return []
    }

    private var focusedPet: Pet? {
        guard let id = navigation.focusedPetID else { return nil }
        return pets.first { $0.id == id }
    }

    // MARK: - List

    private var list: some View {
        PanelPage {
            PanelHeader(title: "Pets")
        } content: {
            listContent
        }
    }

    @ViewBuilder
    private var listContent: some View {
        switch listViewModel.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 24)

        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Load Pets", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await listViewModel.refresh() } }
            }

        case .loaded(let pets) where pets.isEmpty:
            ContentUnavailableView {
                Label("No Pets Yet", systemImage: "pawprint")
            } description: {
                Text("Pets you add as devices in Traccar will show up here.")
            }

        case .loaded(let pets):
            VStack(spacing: 0) {
                ForEach(pets) { pet in
                    Button {
                        withAnimation(.panelSpring) { navigation.focus(on: pet) }
                    } label: {
                        PetPanelRow(
                            pet: pet,
                            walk: mapViewModel.activeWalks.first { $0.petID == pet.id },
                            walkColor: mapViewModel.walkColor(forPetID: pet.id).map(Color.init),
                            petRepository: petRepository,
                            userCoordinate: locationService.coordinate
                        )
                    }
                    .buttonStyle(.plain)

                    if pet.id != pets.last?.id {
                        Divider()
                            .overlay(Color.appBorder)
                            .padding(.leading, 76)
                    }
                }
            }
            .padding(.bottom, 8)
        }
    }
}

// MARK: - Row

/// One pet in the panel's list: photo, name, what it's doing, and how far
/// away it is.
private struct PetPanelRow: View {
    let pet: Pet
    let walk: PetMapViewModel.ActiveWalk?
    let walkColor: Color?
    let petRepository: PetRepository
    let userCoordinate: Coordinate?
    @Environment(AppNavigation.self) private var navigation
    /// See `PetRepository.batteryCurve`, cached there, so cheap to ask for
    /// on every appearance.
    @State private var batteryCurve: BatteryCurve = .generic

    var body: some View {
        HStack(spacing: 12) {
            PetAnnotationView(pet: pet, petRepository: petRepository, size: 48)
                .id(navigation.photoGeneration)

            VStack(alignment: .leading, spacing: 2) {
                Text(pet.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.appText)
                    .lineLimit(1)
                PetActivityLine(pet: pet, walk: walk, walkColor: walkColor)
                    .font(.footnote)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                if let distance {
                    Text(Formatting.distance(distance))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.appSecondaryText)
                }
                if let battery = pet.lastPosition?.battery(using: batteryCurve) {
                    BatteryGauge(percent: battery.percent, isEstimate: battery.isEstimate, height: 11)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: pet.id) {
            guard pet.lastPosition?.batteryLevelPercent == nil, pet.lastPosition?.batteryVoltage != nil else { return }
            batteryCurve = await petRepository.batteryCurve(forPetID: pet.id)
        }
    }

    private var distance: Double? {
        guard let userCoordinate, let position = pet.lastPosition else { return nil }
        return userCoordinate.distanceMeters(to: position.coordinate)
    }
}

/// What a pet is up to, in a line: out on a walk (how long, how far, in
/// its route's color), online, or when it was last seen.
struct PetActivityLine: View {
    let pet: Pet
    let walk: PetMapViewModel.ActiveWalk?
    let walkColor: Color?

    var body: some View {
        if let walk {
            // The duration ticks on by itself, the distance with each new
            // position the map receives.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                HStack(spacing: 5) {
                    Circle()
                        .fill(walkColor ?? .appPrimaryDark)
                        .frame(width: 8, height: 8)
                    // One text, so a line too narrow for all of it shrinks
                    // a little, then cuts off at its end, not mid-duration.
                    Text(verbatim: localized("Out for %@", Formatting.duration(walk.duration(now: context.date)))
                        + " · " + Formatting.distance(walk.distanceMeters))
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(.appText)
            }
        } else {
            Text(statusText)
                .foregroundStyle(pet.status == .online ? pet.status.tintColor : .appSecondaryText)
        }
    }

    private var statusText: String {
        if pet.lastPosition == nil {
            return localized("No location yet")
        }
        switch pet.status {
        case .online:
            return localized("Online")
        case .offline, .unknown:
            if let lastSeenAt = pet.lastSeenAt {
                return Formatting.relative(lastSeenAt)
            }
            return pet.status.label
        }
    }
}
