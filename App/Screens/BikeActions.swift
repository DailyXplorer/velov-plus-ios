import SwiftUI
import VelovCore

struct Place: Equatable {
    let stationNumber: Int
    let stationName: String
    let standNumber: Int
    let bikeNumber: Int
    let lat: Double?
    let lon: Double?

    init?(_ booking: Booking) {
        guard let bike = booking.bikeNumber, let stand = booking.standNumber else { return nil }
        self.init(stationNumber: booking.stationNumber, stationName: booking.stationName, standNumber: stand, bikeNumber: bike, lat: booking.lat, lon: booking.lon)
    }

    init(stationNumber: Int, stationName: String, standNumber: Int, bikeNumber: Int, lat: Double?, lon: Double?) {
        self.stationNumber = stationNumber; self.stationName = stationName; self.standNumber = standNumber
        self.bikeNumber = bikeNumber; self.lat = lat; self.lon = lon
    }

    func ride(_ trip: Trip?, now: Date = Date()) -> Ride {
        trip.map { Ride($0, now: now) } ?? Ride(tripId: nil, startedAt: now, station: stationName, bikeNumber: bikeNumber)
    }
}

enum BikeAction { case book, unlock }

@MainActor
func knownDistance(to place: Place) async -> Double? {
    guard let lat = place.lat, let lon = place.lon else { return nil }
    guard Locator.shared.allowed, let here = try? await Locator.shared.locate() else { return nil }
    return haversine(GeoPoint(lat: here.coordinate.latitude, lon: here.coordinate.longitude), GeoPoint(lat: lat, lon: lon))
}

struct BikeActionSheet: View {
    let place: Place
    let chosen: BikeAction
    let bookingId: String?
    let done: (BikeAction) -> Void
    let other: (() -> Void)?
    let points: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var refused: Outcome?
    @State private var last: BikeAction?
    @State private var notice: String?
    @State private var checking = false
    @State private var watching = false
    @State private var distance: Double?
    @State private var release: Release?
    @State private var second: SecondRider?
    @State private var maxed = false
    @State private var pause = SettledPause()

    init(place: Place, bookingId: String? = nil, action: BikeAction, done: @escaping (BikeAction) -> Void = { _ in }, other: (() -> Void)? = nil, points: @escaping () -> Void) {
        self.place = place
        self.bookingId = bookingId
        self.done = done
        self.other = other
        self.points = points
        chosen = action
    }

    private func key(_ action: BikeAction) -> String {
        action == .book ? OperationKey.book(place.bikeNumber) : OperationKey.unlock(place.bikeNumber)
    }

    private var held: (action: BikeAction, entry: Operations.Entry)? {
        if let entry = model.operations.get(key(.unlock)) { return (.unlock, entry) }
        if (last ?? chosen) == .book, let entry = model.operations.get(key(.book)) { return (.book, entry) }
        return nil
    }

    private var action: BikeAction { held?.action ?? last ?? chosen }
    private var sending: Bool { held?.entry.status == .sending }
    private var preparing: Bool { second?.working == true }
    private var busy: Bool { sending || checking || preparing }
    private var failure: Outcome? {
        if let held { return held.entry.outcome }
        return refused
    }
    private var uncertain: Bool { held?.entry.status == .uncertain }
    private var uncertainUnlockSince: Date? { held?.action == .unlock && uncertain ? held?.entry.at : nil }
    private var invited: Bool { action == .unlock && !uncertain && (maxed || model.dashboard?.ongoing?.isEmpty == false) }
    private var waiting: Bool { invited && second?.loading != false }
    private var pass: Pass? { invited ? second?.pass : nil }
    private var stopped: SecondRider? { held == nil && failure == nil && invited && second?.stops == true ? second : nil }
    private var checkShown: String? { uncertain ? key(action) : invited ? second.flatMap { $0.unsure != nil ? "invitation" : $0.failed ? "unread" : nil } : nil }
    private var booked: Bool { model.bookings.contains { $0.bikeNumber == place.bikeNumber } }

    private var otherBike: (() -> Void)? { failure.map { !uncertain && !$0.allowsSameBike } == true ? other : nil }

    private var title: String {
        if let stopped { return stopped.unsure == nil ? "Vous avez déjà un trajet en cours" : "Vérifiez votre invitation" }
        return switch (action, failure, uncertain) {
        case (.book, nil, _): "Réserver le vélo \(place.bikeNumber)\u{a0}?"
        case (.unlock, nil, _): "Déverrouiller le vélo \(place.bikeNumber)\u{a0}?"
        case (.book, _, true): "Vérifiez votre réservation"
        case (.unlock, _, true): "Vérifiez le déverrouillage"
        case (.book, _, false): "La réservation n’a pas abouti"
        case (.unlock, _, false): "Le déverrouillage n’a pas abouti"
        }
    }

    var body: some View {
        if let release { ReleaseSheet(release: release) { dismiss() } } else { confirmation }
    }

    private var confirmation: some View {
        let far = action == .unlock && failure == nil && stopped == nil && (distance ?? 0) > Rules.releaseDistance
        return ConfirmScaffold(title: title, closeDisabled: busy, stacked: otherBike != nil, close: { dismiss() }) {
            if let failure {
                VStack(alignment: .leading, spacing: Space.label) {
                    FormError(message(failure))
                    if !waiting, let pass, pass.canConfirm { Text(pass.note) }
                }
            } else if let stopped {
                stop(stopped)
            } else if action == .book {
                Text("Vous gardez ce vélo pendant \(Rules.bookingMinutes)\u{a0}minutes en échange de \(Rules.bookingPoints)\u{a0}points.")
            } else {
                VStack(alignment: .leading, spacing: Space.label) {
                    Text(verbatim: "\(place.stationName) · Borne \(place.standNumber)").typo(.body(.lead, medium: true))
                    Text(verbatim: "Vous aurez ensuite \(Release.seconds)\u{a0}secondes pour appuyer sur le bouton de la borne \(place.standNumber) et retirer le vélo.")
                    if waiting { Text(Pass.code("").note).ghost() } else if let pass { Text(pass.note) }
                }
            }
        } extra: {
            if far {
                HStack(alignment: .top, spacing: Space.label) {
                    Icon(.warning, .bold, size: 16).padding(.top, 1)
                    Text("Vous semblez être à plus de \(Int(Rules.releaseDistance))\u{a0}m de la station. Si quelqu’un d’autre prend le vélo, le trajet vous sera facturé.")
                        .typo(.body(.small)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Palette.formError)
            }
            if let stopped, !stopped.failed, stopped.unsure == nil, stopped.pass == .held { TextLink(title: "Vérifier mes points", action: points) }
            if let notice { FormError(notice) } else if uncertain || stopped?.unsure != nil { Note(text: "La vérification peut prendre jusqu’à 2\u{a0}minutes.") }
        } actions: {
            if uncertain {
                PillButton("Fermer", variant: .ghost, fullWidth: true) { dismiss() }.disabled(busy)
                PillButton("Vérifier", pending: checking || watching, fullWidth: true) { verify(action, asked: true) }
            } else if let stopped {
                PillButton("Fermer", variant: .ghost, fullWidth: true) { dismiss() }
                if stopped.failed || stopped.unsure != nil {
                    PillButton(stopped.failed ? "Réessayer" : "Vérifier", pending: stopped.loading, fullWidth: true) { Task { await stopped.load() } }
                }
            } else if let otherBike {
                PillButton("Choisir un autre vélo", fullWidth: true) { otherBike() }.disabled(busy)
                PillButton("Réessayer", variant: .ghost, pending: sending || preparing || waiting, fullWidth: true) { send() }
            } else if failure != nil {
                PillButton("Fermer", variant: .ghost, fullWidth: true) { dismiss() }.disabled(busy)
                PillButton("Réessayer", pending: sending || preparing || waiting, fullWidth: true) { send() }
            } else {
                PillButton("Annuler", variant: .ghost, fullWidth: true) { dismiss() }.disabled(busy)
                PillButton("Confirmer", pending: sending || preparing || waiting, fullWidth: true) { send() }
            }
        }
        .settles($pause, shown: checkShown)
        .onChange(of: booked, initial: true) { _, now in
            if now, held?.action == .book, held?.entry.status == .uncertain {
                model.operations.clear(key(.book))
                confirmBooking(late: true)
                dismiss()
            }
        }
        .task {
            distance = model.snapshot == nil ? await knownDistance(to: place) : 640
            guard model.snapshot?.sendsAtOnce == true else { return }
            while waiting { try? await Task.sleep(for: .milliseconds(100)) }
            send()
        }
        .task(id: invited) {
            guard invited else { return }
            if second == nil { second = model.secondRider() }
            await second?.load()
        }
        .task(id: uncertainUnlockSince) {
            guard let since = uncertainUnlockSince, model.snapshot == nil || model.snapshot == .unlockFollowed else { return }
            await follow(since: since)
        }
    }

    @ViewBuilder
    private func stop(_ second: SecondRider) -> some View {
        if let unsure = second.unsure {
            FormError(unsure.message ?? Messages.ticketNoAnswer)
        } else if second.failed {
            FormError("Vos invitations n’ont pas pu être lues.")
        } else if let pass = second.pass {
            Text(pass.stop)
        }
    }

    private func message(_ failure: Outcome) -> String {
        let message = failure.message ?? (uncertain ? Messages.noReply : "Vélo’v n’a pas accepté la demande.")
        return uncertain && action == .unlock ? "\(message) Regardez si le vélo est libéré à la borne \(place.standNumber) avant de recommencer." : message
    }

    private func confirmBooking(late: Bool = false) {
        let time = late ? "" : " pendant \(Rules.bookingMinutes)\u{a0}minutes"
        model.confirmToast("Le vélo \(place.bikeNumber) vous est réservé\(time) à la borne \(place.standNumber).")
    }

    private func started(_ trip: Trip?, sentAt: Date, late: Bool = false) {
        model.unlocked(bookingId: bookingId, ride: place.ride(trip), sentAt: sentAt)
        done(.unlock)
        release = late ? nil : Release(stationName: place.stationName, standNumber: place.standNumber, bikeNumber: place.bikeNumber, sentAt: sentAt, tripListed: trip != nil)
        guard release == nil else { return }
        model.confirmToast("Votre trajet avec le vélo \(place.bikeNumber) a commencé.")
        dismiss()
    }

    private func ended(_ trip: Trip) {
        model.unlocked(bookingId: bookingId, over: trip)
        done(.unlock)
        model.confirmToast("Votre trajet avec le vélo \(place.bikeNumber) est terminé.")
        dismiss()
    }

    private func follow(since: Date) async {
        let key = key(.unlock)
        if Date().timeIntervalSince(since) < Reconcile.dockWindow {
            watching = true
            var trip: Trip?
            let settled = await model.operations.settleHeld(key) { _ in
                trip = try await TechnicalJournal.$operation.withValue(key) { try await model.service.watchUnlock(bikeNumber: place.bikeNumber) }
                return trip == nil ? .unknown : .applied
            }
            watching = false
            if case .done? = settled, let trip {
                Haptics.success()
                return started(trip, sentAt: since, late: true)
            }
            try? await Task.sleep(for: .seconds(max(0, since.addingTimeInterval(Reconcile.dockWindow).timeIntervalSinceNow)))
        }
        if !Task.isCancelled { verify(.unlock, asked: false) }
    }

    private func prepared() async -> Bool {
        guard let second, let pass else { return true }
        switch await second.prepare(pass) {
        case .ready: return true
        case .stopped: return false
        case .blocked(let message): notice = message
        case .refused(let outcome):
            Haptics.result(outcome)
            if !outcome.isUncertain {
                refused = outcome
                await second.load()
            }
        }
        return false
    }

    private func send() {
        guard !busy, !waiting, !pause.holds(at: Date()) else { return }
        let action = action
        let key = key(action)
        let model = model
        let place = place
        Haptics.confirm()
        last = action
        refused = nil
        notice = nil
        if invited, let second, second.failed {
            Task { await second.load() }
            return
        }
        let extra = pass != nil
        Task {
            guard await prepared() else { return }
            let sentAt = Date()
            var booking: Booking?
            var departure = Departure.unseen
            let intent = ["station": String(place.stationNumber), "stand": String(place.standNumber), "bike": String(place.bikeNumber)]
            let result = await model.runOnce(key, meta: intent) {
                await attempt {
                    switch action {
                    case .book:
                        let answer = try await model.service.book(stationNumber: place.stationNumber, bikeNumber: place.bikeNumber)
                        booking = answer.booking
                        return answer.outcome
                    case .unlock:
                        let answer = try await model.service.unlock(stationNumber: place.stationNumber, standNumber: place.standNumber, bikeNumber: place.bikeNumber, second: extra)
                        if answer.outcome.ok {
                            let service = model.service
                            departure = await VelovCore.departure(ongoing: answer.ongoing, bike: place.bikeNumber, sentAt: sentAt) { try await service.tripCheck(history: true) }
                        }
                        return answer.outcome
                    }
                }
            }
            let outcome: Outcome
            switch result {
            case .superseded: return
            case .unsaved: notice = Messages.unsaved; return
            case .busy: if model.operations.get(key) == nil { notice = Messages.busy }; return
            case .finished(let answer): outcome = answer
            }
            Haptics.result(outcome)
            if outcome.ok {
                guard action == .book else {
                    switch departure {
                    case .unseen: return started(nil, sentAt: sentAt)
                    case .riding(let trip): return started(trip, sentAt: sentAt)
                    case .over(let trip): return ended(trip)
                    }
                }
                model.booked(booking)
                confirmBooking()
                done(.book)
                dismiss()
            } else if !outcome.isUncertain {
                if action == .unlock, outcome.code == Messages.maxBikes, !extra, !maxed {
                    maxed = true
                    await second?.load()
                    return
                }
                refused = outcome
                if extra { await second?.load() }
            } else if action == .unlock {
                model.unlockUnsure(bike: place.bikeNumber, sentAt: sentAt)
            } else if model.snapshot == nil {
                verify(action, asked: false)
            }
        }
    }

    private func verify(_ action: BikeAction, asked: Bool) {
        let key = key(action)
        guard !checking, let held = model.operations.get(key) else { return }
        checking = true
        notice = nil
        let model = model
        let place = place
        let bookingId = bookingId
        Task {
            defer { checking = false }
            var trip: Trip?
            var over: Trip?
            let settled = await model.operations.settleHeld(key) { _ in
                try await TechnicalJournal.$operation.withValue(key) {
                    switch action {
                    case .book:
                        return try await bookingCheck(model.service.bookings(), bike: place.bikeNumber, sentAt: held.sentAt ?? held.at, now: Date()) { try await model.service.tripCheck(history: true) }
                    case .unlock:
                        let answer = try await model.service.tripCheck(history: true)
                        trip = answer.ongoing?.first { $0.bikeNumber == place.bikeNumber }
                        over = finishedRide(answer, bike: place.bikeNumber, sentAt: held.sentAt ?? held.at)
                        let bookings = bookingId == nil ? nil : try? await model.service.bookings()
                        return unlockCheck(answer, bike: place.bikeNumber, since: held.at, sentAt: held.sentAt, now: Date(), booking: bookingId, bookings: bookings)
                    }
                }
            }
            switch settled {
            case .done?:
                Haptics.success()
                guard action == .book else { return if trip == nil, let over { ended(over) } else { started(trip, sentAt: held.sentAt ?? held.at, late: true) } }
                await model.loadBookings(force: true)
                done(.book)
                confirmBooking(late: true)
                dismiss()
            case .refused(let answer)?:
                Haptics.refused()
                last = action
                refused = answer
                await model.loadBookings(force: true)
            case .uncertain?:
                if asked { notice = Messages.unverified }
            case nil:
                break
            }
        }
    }
}

struct ReleaseSheet: View {
    let release: Release
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    private let size: CGFloat = 168
    private let line: CGFloat = 8

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = release.secondsLeft(at: context.date)
            let title = left > 0 ? "Le vélo est déverrouillé" : "Le délai est dépassé"
            VStack(alignment: .leading, spacing: 0) {
                SheetHeading(title: title, close: close)
                VStack(spacing: Space.actions) {
                    ring(left)
                    VStack(spacing: Space.label) {
                        step(left).typo(.body(.input)).foregroundStyle(Palette.ink)
                        Text(release.stationName).typo(.body(.base)).foregroundStyle(Palette.inkSoft)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, Space.actions)
                PillButton(left > 0 ? "J’ai mon vélo" : "J’ai compris", fullWidth: true, action: close).padding(.top, Space.actions)
            }
            .onChange(of: left > 0, initial: true) { AccessibilityNotification.Announcement(title).post() }
        }
        .padding(Layout.dialog)
        .velovSheet(.fit)
    }

    private func step(_ left: Int) -> Text {
        guard left > 0 else { return Text(verbatim: "Si le vélo \(release.bikeNumber) est resté accroché, relancez le déverrouillage.") }
        return Text("Appuyez sur le bouton de la ") + Text(verbatim: "borne\u{a0}\(release.standNumber)").fontWeight(.semibold) + Text(verbatim: ", puis retirez le vélo \(release.bikeNumber).")
    }

    private func ring(_ left: Int) -> some View {
        ZStack {
            Circle().stroke(Palette.mist, lineWidth: line)
            Circle().trim(from: 0, to: CGFloat(left) / CGFloat(Release.seconds))
                .stroke(Palette.red, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(still ? nil : .linear(duration: 1), value: left)
            VStack(spacing: 0) {
                Text(verbatim: "\(left)").typo(.title(.display)).foregroundStyle(Palette.ink)
                Text(left > 1 ? "secondes" : "seconde").typo(.body(.small)).foregroundStyle(Palette.inkSoft)
            }
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(left > 1 ? "Il reste \(left) secondes" : "Il reste \(left) seconde")
        .accessibilityAddTraits([.isStaticText, .updatesFrequently])
    }
}
