import Foundation
import Observation
import VelovCore

enum Page: String, CaseIterable, Identifiable {
    case overview, trips, points, stations, account
    var id: String { rawValue }

    static let start = Page.stations

    var title: String {
        switch self {
        case .overview: "Vue d’ensemble"
        case .trips: "Trajets"
        case .points: "Points"
        case .stations: "Stations"
        case .account: "Compte"
        }
    }

    var tab: String { self == .overview ? "Accueil" : title }

    var icon: IconName {
        switch self {
        case .overview: .house
        case .trips: .personSimpleBike
        case .points: .starFour
        case .stations: .mapPin
        case .account: .userCircle
        }
    }
}

enum Resource<T> {
    case loading
    case ready(T)
    case failed(LoadFailure)

    var value: T? {
        if case .ready(let value) = self { return value }
        return nil
    }

    var failed: Bool {
        if case .failed = self { return true }
        return false
    }
}

enum SnapshotScreen: String {
    case overview, overviewMap, trips, tripSheet, rateCard, points, stations, stationSheet, stationSheetLong, bikeList, bikeSheet, account, accountEnd, accountEdit
    case bookingBanner, unlockConfirm, bookConfirm, unlockUncertain, liveActivityLock, liveActivityIsland, tripActivityLock, tripActivityIsland
    case tripEnded, tripEndedStars
    case ongoingBanner, profilePage, contactPage, journalPage, bikePage, logoutDialog, toggleDialog, choiceSheet
    case viaPick, viaChoices, viaChosen, viaReview, viaUncertain, inviteDialog, inviteCode, renewalToggle, renewalDialog, contactUncertain
    case stationsSearch, stationsEmptyFilter, locationError, locationTimeout, pageFailure, bikeListFailure, bikeOwnBooking, bigBalance, dockWhileBikes
    case stats, statsCharts, statsTipFirst, statsTipMiddle, statsTipLast, statsHeatmap, statsHeatTip, statsDonut, statsRecords, statsBike, statsEnd
    case login, loginError, guestFailed, guestStations, guestStationSheet, guestBikeSheet, bikePush
    case expiredSession, bookingWithoutAccount
    case ongoingLong
    case stationsFailure
    case tripDisputed
    case stationsStands, stationsElectrical, stationsUnknown
    case unlockReleased, unlockRefused, unlockFollowed, unlockChecked, bookRefused, bookUncertain
    case bookingExpired, bookingStations, ongoingTrips
    case bikeAvoid, bikeAvoidList
    case tripsFailure, accountFailureStations, accountFailureBike, noSubscription, tripsUnknown
    case favoriteUncertain, favoriteSlow, accountSlow, accountReturns, stationEmptied, stationsLate, bookingUsed, unlockRefuted
    case locationSlow, favoriteExpired, unlockEnded, unlockLate, unlockLateEnded
    case unlockClosed, statsRefreshFails, inviteRepriced, profileDiffers, tripsCancelled
    case secondCode, secondPoints, secondReady, secondShort, secondHeld, secondUnsure, secondRefused, secondFailed, secondSent, secondMaxed, secondBanners

    var asGuest: Bool { [.guestStations, .guestStationSheet, .guestBikeSheet].contains(self) }

    var signedOut: Bool { self == .login || self == .loginError || self == .guestFailed || asGuest }

    var isLiveActivity: Bool { [.liveActivityLock, .liveActivityIsland, .tripActivityLock, .tripActivityIsland].contains(self) }

    var withBooking: Bool { [.unlockClosed, .bookingBanner, .unlockConfirm, .unlockUncertain, .unlockReleased, .unlockRefused, .unlockFollowed, .unlockChecked, .unlockEnded, .unlockLate, .unlockLateEnded, .bikeOwnBooking, .bookingExpired, .bookingStations, .bookingUsed, .stationsLate].contains(self) || invites }

    var invites: Bool { [.secondCode, .secondPoints, .secondReady, .secondShort, .secondHeld, .secondUnsure, .secondRefused, .secondFailed, .secondSent, .secondMaxed].contains(self) }

    var riding: Bool { invites && self != .secondMaxed || [.secondBanners, .ongoingBanner, .ongoingTrips, .viaPick, .viaChoices, .viaChosen, .viaReview, .viaUncertain].contains(self) }

    var opensBikes: Bool { [.bikeList, .stationEmptied, .unlockRefuted, .bikePush, .bikeSheet, .bikeAvoid, .bikeAvoidList, .accountFailureBike, .bookConfirm, .bookRefused, .bookUncertain, .bikeListFailure, .bikeOwnBooking, .dockWhileBikes, .guestBikeSheet].contains(self) }

    var pushesBike: Bool { [.bikeSheet, .unlockRefuted, .bikeAvoid, .accountFailureBike, .bookConfirm, .bookRefused, .bookUncertain, .bikeOwnBooking, .guestBikeSheet].contains(self) }

    var opensUnlock: Bool { [.unlockClosed, .unlockConfirm, .unlockUncertain, .unlockReleased, .unlockRefused, .unlockEnded, .unlockLate, .unlockLateEnded].contains(self) || invites }

    var hurries: Bool { [.unlockRefuted, .inviteRepriced, .profileDiffers].contains(self) }

    var failsAccount: Bool { [.pageFailure, .bookingWithoutAccount, .tripsFailure, .accountFailureStations, .accountFailureBike, .bookingUsed].contains(self) }

    var sendsAtOnce: Bool { [.unlockClosed, .unlockUncertain, .unlockReleased, .unlockRefused, .unlockEnded, .unlockLate, .unlockLateEnded, .bookRefused, .bookUncertain,
                             .secondHeld, .secondUnsure, .secondRefused, .secondSent, .secondMaxed].contains(self) }
}

@MainActor
@Observable
final class AppModel {
    enum Phase {
        case launching
        case signedOut(String?)
        case guest
        case loading
        case ready(Dashboard)
        case failed(LoadFailure)
    }

    let service: VelovService
    let snapshot: SnapshotScreen?
    var phase: Phase = .launching
    var page = Page.start
    var stations: Resource<StationData> = .loading
    var bookings: [Booking] = []
    var stationsPending = false
    var sheet: ActiveSheet?
    var paths: [Page: [Route]] = [:]
    var tops: [Page: Int] = [:]
    var unsaved: Page?
    var leaving: Leave?
    var ratedHere: Set<String> = []
    var contactRequest: ContactRequest?
    var standsWanted = false
    var stationWanted: Int?
    var foreground = true
    private(set) var toasts = ToastSlot()
    private(set) var guestFavorites: [Int] = []
    private var docked: Set<String> = []
    private var openSheets = 0
    private var mapHeld = false
    private var endedQueue = EndedQueue()
    private var lateEnds = LateEnds()
    private var greeted = false
    @ObservationIgnored private let session = SessionGeneration(open: false)
    @ObservationIgnored private lazy var forgetter = Forgetter { [service] in await service.forgetSession() }
    @ObservationIgnored private let bookingsFlight = SingleFlight()
    private let dashboardLoad = LatestLoad()
    @ObservationIgnored let statsCache = StatsScreenCache()
    @ObservationIgnored private lazy var dockWatch: DockWatch = DockWatch(
        check: { [unowned self] in
            guard let result = await session.load({ try await service.tripCheck(history: false) }) else { throw CancellationError() }
            switch result {
            case .success(let answer):
                if outdated(answer.ongoing) { Task { await loadDashboard() } } else { rides.observed(answer.ongoing, past: answer.recent) }
                return answer
            case .failure(let error as VelovError) where error.code == .expired:
                expire()
                throw error
            case .failure(let error):
                throw error
            }
        },
        docked: { [unowned self] tripId, latest in tripDocked(tripId, latest: latest) },
        visible: { [unowned self] in foreground })
    let promoBacking: PromoBacking
    let operations: Operations
    @ObservationIgnored private let guestStore: GuestStore
    @ObservationIgnored private let refreshGate = RefreshGate()
    @ObservationIgnored private var stationsLoadedAt: Date?
    private let activities = BookingActivities()
    @ObservationIgnored private lazy var rides = TripActivities(host: TripActivityKit(bookings: activities))

    init(service: VelovService, snapshot: SnapshotScreen? = nil, promoBacking: PromoBacking, operationBacking: OperationBacking, guestStore: GuestStore) {
        self.service = service
        self.snapshot = snapshot
        self.promoBacking = promoBacking
        self.guestStore = guestStore
        operations = Operations(backing: operationBacking, session: session, now: snapshot?.hurries == true ? { SampleData.hurried } : Date.init)
        switch snapshot {
        case .trips?, .tripSheet?, .rateCard?, .bikePage?: page = .trips
        case .stats?, .statsRefreshFails?, .statsCharts?, .statsTipFirst?, .statsTipMiddle?, .statsTipLast?, .statsHeatmap?, .statsHeatTip?, .statsDonut?, .statsRecords?, .statsBike?, .statsEnd?: page = .trips
        case .points?, .toggleDialog?, .inviteDialog?, .inviteCode?, .inviteRepriced?: page = .points
        case .stations?, .stationSheet?, .stationSheetLong?, .bikeList?, .bikeSheet?, .bookConfirm?, .bookRefused?, .bookUncertain?, .stationsSearch?, .stationsEmptyFilter?, .locationError?, .locationTimeout?,
             .bikeListFailure?, .bikeAvoid?, .bikeAvoidList?, .bikeOwnBooking?, .dockWhileBikes?, .bikePush?: page = .stations
        case .stationsFailure?, .stationsStands?, .stationsElectrical?, .stationsUnknown?, .bookingStations?: page = .stations
        case .account?, .accountEnd?, .accountEdit?, .profilePage?, .contactPage?, .journalPage?, .logoutDialog?, .choiceSheet?, .renewalToggle?, .renewalDialog?,
             .contactUncertain?, .profileDiffers?: page = .account
        case .tripDisputed?, .ongoingTrips?, .tripsFailure?, .tripsUnknown?: page = .trips
        case .accountFailureStations?, .accountFailureBike?, .favoriteUncertain?, .favoriteSlow?, .accountSlow?, .stationEmptied?, .stationsLate?, .bookingUsed?, .unlockRefuted?, .locationSlow?, .favoriteExpired?: page = .stations
        case nil: break
        default: page = .overview
        }
        paths = Self.snapshotPaths(snapshot)
        if snapshot == .logoutDialog { sheet = .logout }
        if [.viaPick, .viaChoices, .viaChosen, .viaReview, .viaUncertain].contains(snapshot) { sheet = .via(tripId: SampleData.rideId) }
    }

    private static func snapshotPaths(_ snapshot: SnapshotScreen?) -> [Page: [Route]] {
        guard let snapshot, let first = SampleData.trips.first else { return [:] }
        switch snapshot {
        case .tripSheet, .rateCard: return [.trips: [.trip(TripRoute(trip: first))]]
        case .bikePage: return [.trips: [.trip(TripRoute(trip: first)), .bike(BikeRoute(number: first.bikeNumber ?? 20449, station: nil))]]
        case .accountEdit, .profilePage, .profileDiffers, .choiceSheet: return [.account: [.profile]]
        case .contactPage, .contactUncertain: return [.account: [.contact(nil)]]
        case .journalPage: return [.account: [.journal]]
        case .tripDisputed: return SampleData.trips.first(where: \.litigious).map { [.trips: [.trip(TripRoute(trip: $0))]] } ?? [:]
        default: return snapshot.showsStats ? [.trips: [.stats]] : [:]
        }
    }

    static func promoDirectory() -> URL {
        URL.applicationSupportDirectory.appending(path: "PromoCodes", directoryHint: .isDirectory)
    }

    var dashboard: Dashboard? {
        if case .ready(let data) = phase { return data }
        return nil
    }

    var isGuest: Bool {
        if case .guest = phase { return true }
        return false
    }

    var accountFailure: LoadFailure? {
        if case .failed(let failure) = phase { return failure }
        return nil
    }

    var overviewShowsMap: Bool { accountFailure != nil || mapHeld }
    var sheetOpen: Bool { sheet != nil || openSheets > 0 }

    var favorites: [Int] { isGuest ? guestFavorites : dashboard?.profile.favorites ?? [] }

    func start() async {
        guard case .launching = phase else { return }
        if snapshot == nil { rides.launched() }
        switch StartMode(hasSession: await service.hasSession(), guest: guestStore.isOn) {
        case .session:
            operations.use(account: await service.accountEmail())
            session.begin()
            phase = .loading
            refreshAll()
        case .guest:
            browse()
        case .signedOut:
            phase = .signedOut(nil)
        }
    }

    func continueAsGuest() async {
        guard await forgetter.forget() else {
            phase = .signedOut(Messages.guestFailed)
            return
        }
        guestStore.remember(true)
        browse()
    }

    private func browse() {
        guestFavorites = guestStore.favorites
        page = .stations
        phase = .guest
        Task { await loadStations() }
    }

    func leaveGuest() {
        guestStore.remember(false)
        sheet = nil
        paths = [:]
        page = .start
        phase = .signedOut(nil)
    }

    func showToast(_ message: String, action: ToastAction? = nil) {
        toasts.show(message, action: action)
    }

    func confirmToast(_ message: String) {
        toasts.show(message, tone: .done)
    }

    func showToast(_ failure: LocationFailure) {
        showToast(failure.message, action: failure.action)
    }

    func dismissToast(_ id: Int) {
        toasts.dismiss(id)
    }

    func setGuestFavorite(_ number: Int, _ on: Bool) {
        guestFavorites = guestStore.setFavorite(number, on)
    }

    func refreshAll() {
        Task { await loadDashboard() }
        Task { await loadStations() }
        Task { await loadBookings() }
    }

    func manualRefresh() async {
        guard refreshGate.allow(busy: refreshing || stationsPending) else { return }
        if isGuest { return await loadStations() }
        async let dashboard: Void = loadDashboard()
        async let stations: Void = loadStations()
        async let bookings: Void = loadBookings()
        _ = await (dashboard, stations, bookings)
    }

    var refreshing: Bool { dashboardLoad.running }

    func loadDashboard() async {
        await dashboardLoad.run({ [self] in await session.load { try await service.dashboard() } }) { [self] in showDashboard($0) }
    }

    private func showDashboard(_ result: Result<Dashboard, Error>) {
        switch result {
        case .success(let data):
            if let previous = dashboard?.profile.email, previous != data.profile.email { statsChanged() }
            operations.use(account: data.profile.email)
            mapHeld = overviewShowsMap && sheetOpen
            phase = .ready(data.shown(after: dashboard, docked: docked))
            watchTrips(data)
        case .failure(let error as VelovError) where error.code == .expired:
            expire()
        case .failure(let error):
            if dashboard == nil { phase = .failed(LoadFailure(error, "Votre compte est momentanément indisponible.")) } else { showToast(Messages.refreshFailed) }
        }
    }

    func loadStations() async {
        guard !stationsPending else { return }
        stationsPending = true
        defer { stationsPending = false }
        do {
            stations = .ready(try await service.stations())
            stationsLoadedAt = Date()
        }
        catch {
            if stations.value == nil { stations = .failed(LoadFailure(error, Messages.stationsUnavailable)) } else { showToast(Messages.refreshFailed) }
        }
    }

    func loadBookings(force: Bool = false) async {
        await bookingsFlight.run(force: force) { [self] in
            switch await session.load({ try await service.bookings() }) {
            case .success(let value)?:
                bookings = value
                if snapshot == nil { activities.sync(value) }
                if snapshot?.opensUnlock == true, let first = value.first { sheet = .unlock(first) }
            case .failure(let error as VelovError)? where error.code == .expired:
                expire()
            default:
                break
            }
        }
    }

    func inSession<T>(_ fetch: () async throws -> T) async -> Result<T, Error>? {
        await session.load(fetch)
    }

    func runOnce(_ key: String, meta: [String: String] = [:], _ send: () async throws -> Outcome) async -> Operations.Run {
        let run = await operations.runOnce(key, meta: meta, send)
        guard case .finished(let outcome) = run, outcome.httpStatus == 401 || outcome.code == "local.expired" else { return run }
        expire()
        return .superseded
    }

    func secondRider() -> SecondRider? {
        SecondRider(operations: operations, promos: promoBacking, calls: .init(
            status: { [self] in
                let result = await session.load { try await service.invitation() }
                if case .failure(let error as VelovError)? = result, error.code == .expired {
                    expire()
                    return nil
                }
                return result
            },
            obtain: { [service] in try await service.consumePromoCode(expectedCost: $0) },
            convert: { [service] in try await service.spendInvitation(code: $0) },
            run: { [self] key, meta, send in await runOnce(key, meta: meta, send) },
            spent: { [self] in
                statsChanged()
                Task { await loadDashboard() }
            }))
    }

    func checkPoints() {
        sheet = nil
        select(.points)
    }

    func statsChanged() {
        statsCache.clear { [service] in await service.forgetStats() }
    }

    func loadStats() async -> Result<Stats, Error>? {
        await statsCache.load(account: dashboard?.profile.email ?? "", session: session) { [service] in try await service.stats() }
    }

    func becameActive() {
        foreground = true
        if dashboard != nil || isGuest || accountFailure != nil, stations.failed || isStale(stationsLoadedAt) { Task { await loadStations() } }
        guard dashboard != nil || accountFailure != nil else { return }
        Task { await loadBookings() }
        guard dashboard != nil else { return }
        Task { await dockWatch.visibilityChanged() }
    }

    func resignedActive() {
        foreground = false
        Task { await dockWatch.visibilityChanged() }
    }

    private func outdated(_ ongoing: [Trip]?) -> Bool {
        guard let ongoing, !ongoing.isEmpty, let listed = dashboard?.ongoing else { return false }
        return Set(ongoing.map(\.id)).subtracting(docked) != Set(listed.map(\.id)).subtracting(docked)
    }

    private func watchTrips(_ data: Dashboard) {
        if snapshot == .tripEnded || snapshot == .tripEndedStars {
            if let trip = SampleData.trips.first { sheet = .ended(trip) }
            return
        }
        if snapshot == .dockWhileBikes, let trip = SampleData.trips.first {
            Task {
                try? await Task.sleep(for: .seconds(3))
                showEnded(trip)
            }
            return
        }
        guard snapshot == nil else { return }
        let ongoing = data.ongoing?.filter { !docked.contains($0.id) }
        if foreground { rides.observed(ongoing, past: data.trips ?? []) }
        for tripId in (ongoing ?? []).map(\.id) + rides.missing { dockWatch.follow(tripId) }
        dockWatch.accountRead()
        let late = lateEnds.shown(in: data.trips)
        if !late.isEmpty { statsChanged() }
        late.forEach(showEnded)
        guard !greeted else { return }
        switch greeting(trips: data.trips, ongoing: data.ongoing, store: UserDefaults.standard) {
        case .undecided: break
        case .nothing: greeted = true
        case .trip(let recent):
            greeted = true
            showEnded(recent)
        }
    }

    private func tripDocked(_ tripId: String, latest: Trip?) {
        docked.insert(tripId)
        statsChanged()
        let started = session.current
        Task {
            await loadDashboard()
            guard started == session.current else { return }
            if let trip = dashboard?.trips?.first(where: { $0.id == tripId }) ?? (latest?.id == tripId ? latest : nil) {
                showEnded(trip)
            } else {
                rides.lost(tripId)
                lateEnds.wait(tripId)
            }
            await loadBookings(force: true)
        }
    }

    private func showEnded(_ trip: Trip) {
        if snapshot == nil {
            rides.finished(trip)
            guard deservesSheet(trip, store: UserDefaults.standard) else { return }
        }
        if case .ended(let shown)? = sheet, shown.id == trip.id { return }
        if sheetOpen { endedQueue.add(trip) } else { sheet = .ended(trip) }
    }

    func closeEnded(_ trip: Trip) {
        if snapshot == nil { dismissTrip(UserDefaults.standard, trip.id) }
        if case .ended(let shown)? = sheet, shown.id == trip.id { sheet = nil }
        endedQueue.remove(trip.id)
    }

    func sheetAppeared() { openSheets += 1 }

    func sheetDisappeared() {
        openSheets = max(0, openSheets - 1)
        guard !sheetOpen else { return }
        mapHeld = false
        if let trip = endedQueue.next() { sheet = .ended(trip) }
    }

    func push(_ route: Route, on page: Page) {
        paths[page, default: []].append(route)
    }

    @discardableResult
    func select(_ target: Page) -> Bool {
        guard target != page else { return false }
        if unsaved == page, !operations.sending {
            leaving = .tab(target)
            return false
        }
        page = target
        return true
    }

    func findStand() {
        guard select(.stations) || page == .stations else { return }
        standsWanted = true
    }

    func findBike(atStation number: Int) {
        sheet = nil
        guard select(.stations) || page == .stations else { return }
        stationWanted = number
    }

    func reselect(_ page: Page) {
        if unsaved == page, !operations.sending { return leave(.root(page)) }
        if paths[page]?.isEmpty == false, !operations.sending { paths[page] = [] }
        tops[page, default: 0] += 1
    }

    func leave(_ intent: Leave) {
        if unsaved != nil { leaving = intent } else { discard(intent) }
    }

    func discard(_ intent: Leave) {
        leaving = nil
        unsaved = nil
        switch intent {
        case .back(let page): if paths[page]?.isEmpty == false { paths[page]?.removeLast() }
        case .root(let page): reselect(page)
        case .tab(let target): page = target
        }
    }

    func booked(_ booking: Booking?) {
        if let booking {
            bookings.removeAll { $0.id == booking.id }
            bookings.append(booking)
            if snapshot == nil { activities.start(booking) }
        }
        statsChanged()
        Task { await loadBookings(force: true) }
    }

    func unlockUnsure(bike: Int, sentAt: Date) {
        guard snapshot == nil || snapshot == .unlockClosed else { return }
        dockWatch.follow(nil, bike: bike, sentAt: sentAt)
    }

    func unlocked(bookingId: String?, ride: Ride? = nil, over: Trip? = nil, sentAt: Date? = nil) {
        if let bookingId {
            bookings.removeAll { $0.id == bookingId }
            activities.end(bookingId: bookingId)
        }
        if let over, over.status == "FINISHED" { return tripDocked(over.id, latest: over) }
        if snapshot == nil, let ride {
            rides.unlocked(ride)
            dockWatch.follow(ride.tripId, bike: ride.bikeNumber, sentAt: sentAt)
        }
        statsChanged()
        Task {
            await loadBookings(force: true)
            await loadDashboard()
        }
    }

    func patch(_ change: (inout Dashboard) -> Void) {
        guard case .ready(var data) = phase else { return }
        change(&data)
        phase = .ready(data)
        dashboardLoad.changed()
    }

    func setFavorite(_ number: Int, _ on: Bool) {
        patch { data in
            data.profile.favorites.removeAll { $0 == number }
            if on { data.profile.favorites.append(number) }
        }
    }

    func setAutoSpend(_ value: Bool) {
        patch { $0.rewards.autoSpend = value }
    }

    func setRenewal(_ value: Bool?, allowed: Bool) {
        patch { data in
            guard var subscription = data.subscription.subscription else { return }
            subscription.autoRenewal = value
            subscription.autoRenewalAllowed = allowed
            data.subscription = .current(subscription)
        }
        Task { await loadDashboard() }
    }

    func signIn(email: String, code: String) async throws {
        endSession()
        await forgetter.settled()
        try await service.signIn(email: email, code: code)
        session.begin()
        guestStore.remember(false)
        sheet = nil
        endedQueue = EndedQueue()
        operations.use(account: await service.accountEmail())
        phase = .loading
        refreshAll()
    }

    private func endSession() {
        session.invalidate()
        dashboardLoad.reset()
        bookingsFlight.reset()
        statsChanged()
    }

    func logout() async {
        endSession()
        dockWatch.stop()
        guard let confirmed = await session.unchanged({ await service.logout() }) else { return }
        signOut(confirmed ? nil : Messages.remoteLogoutUnconfirmed)
    }

    func expire() {
        signOut(Messages.sessionExpired)
        Task { await forgetter.forget() }
    }

    private func signOut(_ notice: String?) {
        endSession()
        dockWatch.stop()
        bookings = []
        sheet = nil
        endedQueue = EndedQueue()
        lateEnds.clear()
        paths = [:]
        unsaved = nil
        leaving = nil
        contactRequest = nil
        standsWanted = false
        ratedHere = []
        docked = []
        greeted = false
        activities.endAll()
        rides.endAll()
        operations.use(account: nil)
        page = .start
        phase = .signedOut(notice)
    }
}
