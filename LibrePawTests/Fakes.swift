import Foundation
import LibrePawKit

/// Test double for ``AuthenticationService`` with a configurable login outcome.
final class FakeAuthenticationService: AuthenticationService, @unchecked Sendable {
    enum LoginResult {
        case success
        case failure(Error)
    }

    var loginResult: LoginResult

    init(loginResult: LoginResult = .success) {
        self.loginResult = loginResult
    }

    func restoreSession() throws -> StoredSession? { nil }

    func logIn(serverURL: URL, email: String, password: String) async throws -> StoredSession {
        switch loginResult {
        case .success:
            StoredSession(serverURL: serverURL, email: email, password: password)
        case .failure(let error):
            throw error
        }
    }

    func logOut() throws {}

    func makePetRepository(for session: StoredSession) -> PetRepository {
        FakePetRepository()
    }
}

struct FakePetRepository: PetRepository {
    /// Thrown from ``fetchPets()`` instead of returning, when set.
    var error: Error?
    /// Thrown from every ``fetchPets()`` call after the first, when set.
    var errorAfterFirstFetch: Error?
    private let fetchPetsCalls = CallCounter()
    /// Route fetches starting at one of these times fail, the start time
    /// being the only thing ``fetchTrail(forPetID:from:to:)`` gets to
    /// tell excursions apart by.
    var failingTrailStarts: Set<Date> = []
    /// Counts ``fetchTrail(forPetID:from:to:)`` calls.
    let trailCalls = CallCounter()
    /// Returned from ``fetchTrail(forPetID:from:to:)``.
    var trail: [PetPosition] = []
    /// Thrown from ``sharePet(forPetID:withEmail:)`` when set.
    var sharePetError: Error?
    /// Whether ``currentUserPermissions()`` reports a read-only account.
    var isReadOnly = false
    /// Thrown from ``lifetimeExcursionStats(forPetID:)`` when set.
    var lifetimeStatsError: Error?
    /// Returned from ``fetchExcursions(forPetID:from:to:)``.
    var excursions: [Excursion] = []
    /// Per pet instead of ``excursions``, for pets that have any here.
    var excursionsByPetID: [Int: [Excursion]] = [:]
    /// Thrown from ``fetchExcursions(forPetID:from:to:)`` when set.
    var excursionsError: Error?
    /// Thrown from every ``fetchExcursions(forPetID:from:to:)`` call after
    /// the first, when set.
    var excursionsErrorAfterFirstFetch: Error?
    private let fetchExcursionsCalls = CallCounter()
    /// Counts ``batteryCurve(forPetID:)`` calls.
    let batteryCurveCalls = CallCounter()
    /// How many ``currentUserPermissions()`` calls fail before one succeeds.
    var permissionFailuresBeforeSuccess = 0
    private let permissionCalls = CallCounter()

    func fetchPets() async throws -> [Pet] {
        if let error { throw error }
        if let errorAfterFirstFetch, fetchPetsCalls.next() > 1 { throw errorAfterFirstFetch }
        return []
    }
    func fetchTrail(forPetID petID: Int, from: Date, to: Date) async throws -> [PetPosition] {
        _ = trailCalls.next()
        if failingTrailStarts.contains(from) { throw LibrePawError.network("offline") }
        return trail
    }
    func fetchPhoto(for pet: Pet) async throws -> Data? { nil }
    func setPhoto(forPetID petID: Int, jpegData: Data) async throws {}
    func renamePet(forPetID petID: Int, name: String) async throws {}

    func livePetUpdates() -> AsyncThrowingStream<[Pet], Error> {
        AsyncThrowingStream { continuation in
            continuation.finish()
        }
    }

    func homeGeofences(forPetID petID: Int) async throws -> [HomeGeofence] { [] }
    func addHomeGeofence(forPetID petID: Int, name: String, center: Coordinate, radiusMeters: Double) async throws {}
    func updateHomeGeofence(_ homeID: Int, forPetID petID: Int, name: String, center: Coordinate, radiusMeters: Double) async throws {}
    func deleteHomeGeofence(_ homeID: Int) async throws {}
    func fetchExcursions(forPetID petID: Int, from: Date, to: Date) async throws -> [Excursion] {
        if let excursionsError { throw excursionsError }
        if let excursionsErrorAfterFirstFetch, fetchExcursionsCalls.next() > 1 { throw excursionsErrorAfterFirstFetch }
        return (excursionsByPetID[petID] ?? excursions).filter { $0.startTime >= from && $0.startTime <= to }
    }
    func resetExcursionsCache(forPetID petID: Int) async throws {}
    func lifetimeExcursionStats(forPetID petID: Int) async throws -> LifetimeStats {
        if let lifetimeStatsError { throw lifetimeStatsError }
        return .zero
    }
    func resetLifetimeStats(forPetID petID: Int) async throws {}
    func currentUserPermissions() async throws -> AccountPermissions {
        if permissionCalls.next() <= permissionFailuresBeforeSuccess { throw LibrePawError.network("offline") }
        return AccountPermissions(isAdministrator: false, canManageHomes: !isReadOnly, canManageDevice: !isReadOnly, canViewExcursions: true)
    }
    func sharePet(forPetID petID: Int, withEmail email: String) async throws {
        if let sharePetError { throw sharePetError }
    }
    func batteryCurve(forPetID petID: Int) async -> BatteryCurve {
        _ = batteryCurveCalls.next()
        return .generic
    }
    func endSession() async {}
}


final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    /// 1 for the first call, 2 for the second, ...
    func next() -> Int { lock.withLock { count += 1; return count } }
    var value: Int { lock.withLock { count } }
}
