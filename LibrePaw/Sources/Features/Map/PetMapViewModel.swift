import Foundation
import LibrePawKit

@Observable
@MainActor
final class PetMapViewModel {
    private(set) var pets: [Pet] = []
    private(set) var errorMessage: String?
    /// Every pet currently out on an excursion, with its route so far,
    /// ordered like `pets`.
    private(set) var activeWalks: [ActiveWalk] = []
    private let petRepository: PetRepository
    private var liveUpdatesTask: Task<Void, Never>?
    private var activeWalksTask: Task<Void, Never>?

    /// How often the map asks again which pets are out, a walk starting or
    /// ending shows up within this. The route itself grows with every live
    /// position in between, see ``apply(_:)``.
    static let activeWalksRefreshInterval: Duration = .seconds(60)
    /// How far back an excursion still going on is looked for.
    private static let activeWalksLookback: TimeInterval = 24 * 3_600

    /// A pet out on an excursion right now, as the map shows it: its route
    /// so far as a line, and how far and how long in a card above.
    struct ActiveWalk: Identifiable, Equatable {
        let petID: Int
        let petName: String
        let startTime: Date
        /// Oldest first, from the excursion's start up to the latest live
        /// position.
        fileprivate(set) var trail: [PetPosition]

        var id: Int { petID }

        /// Along the route, the same way an excursion's own distance is
        /// measured (see `TraccarPetRepository`).
        var distanceMeters: Double {
            zip(trail, trail.dropFirst()).reduce(0) { $0 + $1.0.coordinate.distanceMeters(to: $1.1.coordinate) }
        }

        func duration(now: Date = .now) -> TimeInterval {
            max(0, now.timeIntervalSince(startTime))
        }
    }

    init(petRepository: PetRepository) {
        self.petRepository = petRepository
    }

    var petsWithPosition: [Pet] {
        pets.filter { $0.lastPosition != nil }
    }

    /// Subscribes to Traccar's live feed (see ADR-0013) until
    /// ``stopLiveUpdates()`` is called, retrying on its own after a failure
    /// (see ``LivePetFeed``), the error capsule clears with the next update.
    /// Also keeps ``activeWalks`` current meanwhile.
    func startLiveUpdates() {
        guard liveUpdatesTask == nil else { return }
        let petRepository = petRepository
        liveUpdatesTask = Task { [weak self] in
            await LivePetFeed.run(petRepository) { updatedPets in
                guard let self else { return false }
                self.apply(updatedPets)
                self.errorMessage = nil
                return true
            } onError: { error in
                self?.errorMessage = error.userFacingMessage
            }
        }
        activeWalksTask = Task { [weak self] in
            while !Task.isCancelled, let self {
                await self.refreshActiveWalks()
                // The pets arrive with the live feed's first update, until
                // then there's nothing to ask about, look again shortly.
                try? await Task.sleep(for: self.pets.isEmpty ? .seconds(2) : Self.activeWalksRefreshInterval)
            }
        }
    }

    func stopLiveUpdates() {
        liveUpdatesTask?.cancel()
        liveUpdatesTask = nil
        activeWalksTask?.cancel()
        activeWalksTask = nil
    }

    /// Takes a live update: the pets themselves, and each one's latest
    /// position onto its walk's route, if it's out and the position is new.
    func apply(_ updatedPets: [Pet]) {
        pets = updatedPets
        activeWalks = activeWalks.map { walk in
            var walk = walk
            if let position = updatedPets.first(where: { $0.id == walk.petID })?.lastPosition,
               position.recordedAt > (walk.trail.last?.recordedAt ?? walk.startTime) {
                walk.trail.append(position)
            }
            return walk
        }
    }

    /// Asks which pets are out on an excursion right now and loads each
    /// one's route so far. Best-effort, a pet whose excursions can't be
    /// loaded (no home set, an account not allowed to see them) simply
    /// shows no route.
    ///
    /// A load that fails keeps the route already shown for that pet. Out
    /// on a walk the phone's connection comes and goes, and dropping the
    /// route on every failed load made it vanish again and again on a
    /// long walk (confirmed live).
    func refreshActiveWalks(now: Date = .now) async {
        let petRepository = petRepository
        let from = now.addingTimeInterval(-Self.activeWalksLookback)
        var walks: [ActiveWalk] = []
        for pet in petsWithPosition {
            do {
                guard let excursion = try await petRepository.fetchExcursions(forPetID: pet.id, from: from, to: now)
                    .last(where: \.isOngoing) else { continue }
                let trail = try await petRepository.fetchTrail(forPetID: pet.id, from: excursion.startTime, to: now)
                walks.append(ActiveWalk(
                    petID: pet.id,
                    petName: pet.name,
                    startTime: excursion.startTime,
                    trail: trail.sorted { $0.recordedAt < $1.recordedAt }
                ))
            } catch {
                if let shown = activeWalks.first(where: { $0.petID == pet.id }) {
                    walks.append(shown)
                }
            }
        }
        guard !Task.isCancelled else { return }
        activeWalks = walks
    }
}
