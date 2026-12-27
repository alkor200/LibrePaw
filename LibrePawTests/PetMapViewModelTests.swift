import Foundation
import Testing
import LibrePawKit
@testable import LibrePaw

@Suite("PetMapViewModel active walks")
@MainActor
struct PetMapViewModelTests {
    private let now = Date(timeIntervalSince1970: 1_795_000_000)

    private func position(_ id: Int, petID: Int, minutesAgo: Double, latitude: Double) -> PetPosition {
        PetPosition(id: id, petID: petID, coordinate: Coordinate(latitude: latitude, longitude: 13.4),
                    recordedAt: now.addingTimeInterval(-minutesAgo * 60), speedKilometersPerHour: 4,
                    address: nil, batteryLevelPercent: nil)
    }

    private func pet(_ id: Int, _ name: String, at position: PetPosition) -> Pet {
        Pet(id: id, name: name, species: "dog", status: .online, lastSeenAt: position.recordedAt, lastPosition: position)
    }

    private func excursion(_ id: Int, minutesAgo: Double, endedMinutesAgo: Double? = nil) -> Excursion {
        Excursion(id: id, startTime: now.addingTimeInterval(-minutesAgo * 60),
                  endTime: endedMinutesAgo.map { now.addingTimeInterval(-$0 * 60) },
                  startCoordinate: nil, endCoordinate: nil, distanceMeters: nil)
    }

    @Test("Only pets out on an excursion right now get a walk, each with its own route")
    func onlyPetsOutGetAWalk() async throws {
        var repository = FakePetRepository()
        repository.excursionsByPetID = [
            1: [excursion(1, minutesAgo: 30)],
            2: [excursion(2, minutesAgo: 120, endedMinutesAgo: 90)]
        ]
        // 0.001° of latitude is about 111 m.
        repository.trail = [position(10, petID: 1, minutesAgo: 30, latitude: 52.000), position(11, petID: 1, minutesAgo: 10, latitude: 52.001)]
        let viewModel = PetMapViewModel(petRepository: repository)
        viewModel.apply([
            pet(1, "Buddy", at: position(11, petID: 1, minutesAgo: 10, latitude: 52.001)),
            pet(2, "Whiskers", at: position(20, petID: 2, minutesAgo: 5, latitude: 52.1))
        ])

        await viewModel.refreshActiveWalks(now: now)

        let walk = try #require(viewModel.activeWalks.only)
        #expect(walk.petName == "Buddy")
        #expect(abs(walk.distanceMeters - 111) < 2)
        #expect(walk.duration(now: now) == 30 * 60)
    }

    @Test("Several pets out at once each get their walk")
    func severalPetsOut() async {
        var repository = FakePetRepository()
        repository.excursionsByPetID = [1: [excursion(1, minutesAgo: 30)], 2: [excursion(2, minutesAgo: 15)]]
        let viewModel = PetMapViewModel(petRepository: repository)
        viewModel.apply([
            pet(1, "Buddy", at: position(11, petID: 1, minutesAgo: 1, latitude: 52.0)),
            pet(2, "Whiskers", at: position(21, petID: 2, minutesAgo: 1, latitude: 52.1))
        ])

        await viewModel.refreshActiveWalks(now: now)

        #expect(viewModel.activeWalks.map(\.petName) == ["Buddy", "Whiskers"])
    }

    @Test("A live position extends the route, an old or repeated one doesn't")
    func livePositionsExtendTheRoute() async throws {
        var repository = FakePetRepository()
        repository.excursionsByPetID = [1: [excursion(1, minutesAgo: 30)]]
        repository.trail = [position(10, petID: 1, minutesAgo: 30, latitude: 52.000), position(11, petID: 1, minutesAgo: 10, latitude: 52.001)]
        let viewModel = PetMapViewModel(petRepository: repository)
        viewModel.apply([pet(1, "Buddy", at: position(11, petID: 1, minutesAgo: 10, latitude: 52.001))])
        await viewModel.refreshActiveWalks(now: now)

        viewModel.apply([pet(1, "Buddy", at: position(12, petID: 1, minutesAgo: 1, latitude: 52.002))])
        viewModel.apply([pet(1, "Buddy", at: position(12, petID: 1, minutesAgo: 1, latitude: 52.002))])

        let walk = try #require(viewModel.activeWalks.only)
        #expect(walk.trail.map(\.id) == [10, 11, 12])
        #expect(abs(walk.distanceMeters - 222) < 3)
    }

    @Test("A walk that has ended disappears with the next refresh")
    func endedWalkDisappears() async {
        var repository = FakePetRepository()
        repository.excursionsByPetID = [1: [excursion(1, minutesAgo: 30)]]
        let viewModel = PetMapViewModel(petRepository: repository)
        viewModel.apply([pet(1, "Buddy", at: position(11, petID: 1, minutesAgo: 1, latitude: 52.0))])
        await viewModel.refreshActiveWalks(now: now)
        #expect(viewModel.activeWalks.count == 1)

        repository.excursionsByPetID = [1: [excursion(1, minutesAgo: 30, endedMinutesAgo: 1)]]
        let refreshed = PetMapViewModel(petRepository: repository)
        refreshed.apply([pet(1, "Buddy", at: position(11, petID: 1, minutesAgo: 1, latitude: 52.0))])
        await refreshed.refreshActiveWalks(now: now)

        #expect(refreshed.activeWalks.isEmpty)
    }

    @Test("A failed refresh keeps the route already shown")
    func failedRefreshKeepsTheRoute() async throws {
        var repository = FakePetRepository()
        repository.excursionsByPetID = [1: [excursion(1, minutesAgo: 30)]]
        repository.excursionsErrorAfterFirstFetch = LibrePawError.network("offline")
        repository.trail = [position(10, petID: 1, minutesAgo: 30, latitude: 52.000), position(11, petID: 1, minutesAgo: 10, latitude: 52.001)]
        let viewModel = PetMapViewModel(petRepository: repository)
        viewModel.apply([pet(1, "Buddy", at: position(11, petID: 1, minutesAgo: 10, latitude: 52.001))])
        await viewModel.refreshActiveWalks(now: now)

        await viewModel.refreshActiveWalks(now: now)

        let walk = try #require(viewModel.activeWalks.only)
        #expect(walk.trail.count == 2)
    }
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}
