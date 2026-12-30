import Foundation
import Observation

@MainActor
@Observable
public final class SecondRider {
    public enum Prepared: Equatable, Sendable {
        case ready, stopped
        case refused(Outcome)
        case blocked(String)
    }

    public struct Calls {
        public var status: @MainActor () async -> Result<InvitationStatus, Error>?
        public var obtain: @MainActor (Int) async throws -> PromoResult
        public var convert: @MainActor (String) async throws -> InvitationResult
        public var run: @MainActor (String, [String: String], () async throws -> Outcome) async -> Operations.Run
        public var spent: @MainActor () -> Void

        public init(status: @escaping @MainActor () async -> Result<InvitationStatus, Error>?, obtain: @escaping @MainActor (Int) async throws -> PromoResult,
                    convert: @escaping @MainActor (String) async throws -> InvitationResult,
                    run: @escaping @MainActor (String, [String: String], () async throws -> Outcome) async -> Operations.Run, spent: @escaping @MainActor () -> Void) {
            self.status = status; self.obtain = obtain; self.convert = convert; self.run = run; self.spent = spent
        }
    }

    @ObservationIgnored private let calls: Calls
    @ObservationIgnored private let promos: PromoBacking
    private let operations: Operations
    private let digest: String
    private var status: InvitationStatus?
    private var codes: [SavedPromo]?
    public private(set) var failed = false
    public private(set) var working = false
    private var reading = false
    private var refused: Set<String> = []
    private var noPurchase = false

    private var inviteKey: String { OperationKey.invite(digest) }
    private var ticketKey: String { OperationKey.ticket(digest) }
    private var storageKey: String { PromoStore.key(digest: digest) }

    public init?(operations: Operations, promos: PromoBacking, calls: Calls) {
        guard let digest = operations.digest else { return nil }
        self.operations = operations
        self.promos = promos
        self.calls = calls
        self.digest = digest
    }

    public var loading: Bool { reading || status == nil && !failed }

    public var pass: Pass? {
        let offer = status.flatMap { Pass($0, codes: codes, unconfirmed: operations.get(inviteKey)?.status == .uncertain, refused: refused) }
        if noPurchase, case .points? = offer { return .closed }
        return offer
    }

    public var unsure: Outcome? {
        guard status?.riding == true, let held = operations.get(ticketKey), held.status == .uncertain else { return nil }
        return held.outcome ?? noAnswer(Messages.ticketNoAnswer)
    }

    public var stops: Bool { !working && (failed || unsure != nil || pass?.canConfirm == false) }

    public func load() async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        switch await calls.status() {
        case nil:
            break
        case .failure?:
            status = nil
            failed = true
        case .success(let next)?:
            _ = await operations.settleHeld(ticketKey) { held in
                guard next.ticket else { return .unchanged }
                if let used = held["code"] { forget(used) }
                return .applied
            }
            readCodes()
            status = next
            failed = false
        }
    }

    public func prepare(_ pass: Pass) async -> Prepared {
        working = true
        defer { working = false }
        switch pass {
        case .ready: return .ready
        case .code(let code): return await convert(code, kept: true)
        case .points(let cost): return noPurchase ? .stopped : await obtain(cost)
        case .short, .held, .closed: return .stopped
        }
    }

    private func readCodes() { codes = try? PromoStore.read(promos, key: storageKey) }
    private func forget(_ code: String) { _ = try? PromoStore.remove(promos, key: storageKey, code: code) }

    private func obtain(_ cost: Int) async -> Prepared {
        do {
            if let saved = try PromoStore.prepare(promos, key: storageKey).first(where: { !refused.contains($0.code) }) { return await convert(saved.code, kept: true, offered: true) }
        } catch {
            return .blocked("Ce téléphone ne peut pas enregistrer votre invitation. Vos points n’ont pas été utilisés.")
        }
        var code: String?
        var kept = true
        let run = await calls.run(inviteKey, ["cost": String(cost)]) {
            await attempt {
                let answer = try await calls.obtain(cost)
                code = answer.promoCode
                if let code { kept = (try? PromoStore.save(promos, key: storageKey, code: code)) != nil }
                return answer.outcome
            }
        }
        readCodes()
        guard case .finished(let outcome) = run else { return stop(run, inviteKey) }
        if outcome.ok || outcome.isUncertain { calls.spent() }
        guard outcome.ok, let code else { return .refused(outcome) }
        return await convert(code, kept: kept, offered: true)
    }

    private func convert(_ code: String, kept: Bool, offered: Bool = false) async -> Prepared {
        let run = await calls.run(ticketKey, ["code": code]) {
            await attempt {
                if kept, let saved = try? PromoStore.read(promos, key: storageKey), !saved.contains(where: { $0.code == code }) {
                    return .refusal("local.invitation.gone", "Cette invitation a déjà été utilisée. Réessayez.")
                }
                let answer = try await calls.convert(code)
                if answer.outcome.ok, answer.converted { forget(code) }
                if let refusal = refusedInvitation(answer.outcome) {
                    refused.insert(code)
                    if refusal == .other { noPurchase = true }
                    _ = try? PromoStore.postpone(promos, key: storageKey, code: code)
                }
                return answer.outcome
            }
        }
        readCodes()
        if case .finished(let outcome) = run, outcome.ok {
            status?.ready = true
            status?.ticket = true
            return .ready
        }
        if offered, case .finished(let outcome) = run, !outcome.isUncertain { noPurchase = true }
        if run != .superseded, !kept { return .blocked("Notez votre code \(code)\u{a0}: ce téléphone ne peut pas le garder.") }
        guard case .finished(let outcome) = run else { return stop(run, ticketKey) }
        return .refused(outcome)
    }

    private func stop(_ run: Operations.Run, _ key: String) -> Prepared {
        switch run {
        case .unsaved: .blocked(Messages.unsaved)
        case .busy: operations.get(key) == nil ? .blocked(Messages.busy) : .stopped
        case .superseded, .finished: .stopped
        }
    }
}
