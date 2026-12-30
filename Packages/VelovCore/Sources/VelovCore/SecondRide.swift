import Foundation

public struct InvitationStatus: Equatable, Sendable {
    public var riding: Bool
    public var ready: Bool
    public var ticket: Bool
    public var cost: Int?
    public var balance: Int?
    public init(riding: Bool, ready: Bool = false, ticket: Bool = false, cost: Int?, balance: Int?) {
        self.riding = riding; self.ready = ready; self.ticket = ticket; self.cost = cost; self.balance = balance
    }
}

public struct InvitationResult: Equatable, Sendable {
    public var outcome: Outcome
    public var converted: Bool
    public init(outcome: Outcome, converted: Bool) { self.outcome = outcome; self.converted = converted }
}

public enum InvitationRefusal: Equatable, Sendable { case code, other }

public func refusedInvitation(_ outcome: Outcome) -> InvitationRefusal? {
    guard !outcome.ok, !outcome.isUncertain, let code = outcome.code else { return nil }
    switch code {
    case "local.invitation.code": return .code
    case "local.invitation.refused", "local.invitation.price": return .other
    default: return outcome.httpStatus >= 400 && ![401, 403, 429].contains(outcome.httpStatus) && !code.hasPrefix("local.") ? .other : nil
    }
}

public enum Pass: Equatable, Sendable {
    case ready(ticket: Bool)
    case code(String)
    case points(Int)
    case short(Int)
    case held, closed

    public init?(_ status: InvitationStatus, codes: [SavedPromo]?, unconfirmed: Bool, refused: Set<String> = []) {
        guard status.riding else { return nil }
        if status.ready {
            self = .ready(ticket: status.ticket)
        } else if let codes {
            if let first = codes.first(where: { !refused.contains($0.code) }) {
                self = .code(first.code)
            } else if unconfirmed {
                self = .held
            } else if let cost = status.cost, let balance = status.balance {
                self = balance >= cost ? .points(cost) : .short(cost - balance)
            } else {
                self = .closed
            }
        } else {
            self = .closed
        }
    }

    public var canConfirm: Bool {
        switch self {
        case .ready, .code, .points: true
        case .short, .held, .closed: false
        }
    }

    public var note: String {
        let uses = switch self {
        case .points(let cost): "utilisera une invitation à \(formatNumber(cost))\u{a0}points"
        case .ready(ticket: false): "sera votre second trajet"
        default: "utilisera votre invitation"
        }
        return "Vous avez déjà un trajet en cours\u{a0}: ce vélo \(uses)."
    }

    public var stop: String {
        switch self {
        case .short(let missing): "Il vous manque \(formatNumber(missing))\u{a0}\(missing > 1 ? "points" : "point") pour prendre un second vélo."
        case .held: "Votre dernière demande d’invitation n’a pas été confirmée. Vérifiez vos points avant de prendre un second vélo."
        default: "Les invitations sont momentanément indisponibles. Terminez votre trajet avant de prendre un autre vélo."
        }
    }
}
