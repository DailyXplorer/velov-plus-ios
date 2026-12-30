import Foundation

private let paris = TimeZone(identifier: "Europe/Paris")!
private let notAboutTheCode = [401, 403, 408, 429]
private let refusedMessage = "Vélo’v n’a pas accepté cette invitation. Elle reste enregistrée."

private func offerOf(_ plan: JSON) -> Int { plan["periods"]?.array?.last?["offerId"]?.int ?? 0 }
private func isInvitation(_ plan: JSON) -> Bool { offerOf(plan) == Guesses.invitationOffer }
private func usable(_ plan: JSON) -> Bool { plan["id"]?.string != nil && hasPeriods(plan) }

func hasPeriods(_ plan: JSON) -> Bool { plan["isLocked"]?.bool != true && plan["periods"]?.array?.isEmpty == false }

func invitationsLast(_ plans: [JSON]) -> JSON? { plans.first { !isInvitation($0) } ?? plans.first }

func mainPlan(_ plans: [JSON]) -> String? { invitationsLast(plans.filter(usable))?["id"]?.string }

func mayBeSpent(_ plan: JSON) -> Bool { usable(plan) && Guesses.singleRideOffers.contains(offerOf(plan)) }

struct SecondRidePlan: Equatable, Sendable {
    var subscriptionId: String?
    var pending: Bool
    var ready: Bool
    var ticket: Bool
}

func secondRide(current: [JSON], future: [JSON], ongoing: [String?], finished: [String?]) -> SecondRidePlan {
    let main = mainPlan(current)
    let busy = Set(ongoing.compactMap { $0 ?? main })
    let spent = Set(finished.compactMap { $0 })
    let free = current.filter { plan in
        guard usable(plan), let id = plan["id"]?.string else { return false }
        return !busy.contains(id) && !(mayBeSpent(plan) && spent.contains(id))
    }
    let pending = future.contains { usable($0) && isInvitation($0) }
    return SecondRidePlan(subscriptionId: mainPlan(free), pending: pending, ready: !free.isEmpty || pending, ticket: free.contains(where: isInvitation) || pending)
}

private func validFrom(_ now: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = paris
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return formatter.string(from: now)
}

extension Writes {
    public static func quoteInvitation(_ auth: WriteAuth, code: String, now: Date = Date(), http: HTTPTransport) async throws -> Outcome? {
        let offer = Guesses.invitationOffer
        let url = URL(string: "\(Cyclocity.base)/offers/\(offer)/supplements/badges/\(Guesses.invitationBadge)/packages")!
        let body = orderedJSON([("supplements", Data("[]".utf8)), ("promocode", code), ("subscriptionStart", validFrom(now)), ("birthDate", nil), ("paymentMethod", "CB"),
                                ("deliveryType", nil), ("bikeModelId", nil), ("renewal", false)])
        let response = try await http.send(makeRequest(url, method: "POST", headers: [
            "Authorization": "Taknv1 \(auth.token)", "Identity": auth.identity, "Content-Type": "application/json"], body: body, timeout: 10))
        let reply = ErrorReply(response)
        if (400..<500).contains(response.status), !notAboutTheCode.contains(response.status), let refusal = reply.code {
            var outcome = Outcome.refusal("local.invitation.code", refusedMessage)
            outcome.detail = [refusal, reply.detail].compactMap { $0 }.joined(separator: " · ")
            return outcome
        }
        guard response.ok, let quoted = reply.value?["offerId"]?.number, let price = reply.value?["finalPrice"]?.number else { throw ShapeError("invitation quote \(response.status)") }
        if quoted == Double(offer), price == 0 { return nil }
        var outcome = Outcome.refusal("local.invitation.price", "Vélo’v demande un paiement pour cette invitation. Rien n’a été payé et elle reste enregistrée.")
        outcome.detail = "offre \(quoted) · prix \(price)"
        return outcome
    }

    public static func postInvitation(_ auth: WriteAuth, code: String, now: Date = Date(), http: HTTPTransport) async throws -> Outcome {
        let parameters = orderedJSON([
            ("platform", "MOBILE"), ("badgeType", Guesses.invitationBadgeType), ("badgeId", "<[Format : java.lang.Long]>\(Guesses.invitationBadge)"),
            ("offerId", "<[Format : java.lang.Long]>\(Guesses.invitationOffer)"), ("startDate", "<[Format : java.util.Date]>\(Int((now.timeIntervalSince1970 * 1000).rounded()))"),
            ("promocode", code), ("browserJavaEnabled", true), ("browserTimeZone", -paris.secondsFromGMT(for: now) / 60), ("browserColorDepth", 32),
            ("browserScreenWidth", 390), ("browserScreenHeight", 844)])
        let (answer, value) = try await accountCall(URL(string: "\(accountURL(auth.accountId))/processes")!, method: "POST",
                                                    headers: ["Content-Type": Guesses.processMediaType, "Accept": Guesses.processMediaType],
                                                    body: orderedJSON([("type", Guesses.ticketProcess), ("parameters", parameters)]), auth: auth,
                                                    failed: refusedMessage, unsure: Messages.ticketNoAnswer, http: http)
        guard answer.ok else { return answer }
        if value?["inError"]?.bool == true {
            var refused = Outcome.refusal("local.invitation.refused", refusedMessage)
            refused.detail = value?["error"]?["message"]?.string
            return refused
        }
        if value?["toResume"]?.bool == true {
            return .refusal("local.invitation.resume", "Vélo’v demande une étape de plus, à faire dans l’app Vélo’v. Votre invitation reste enregistrée.")
        }
        if value?["inError"]?.bool == false { return answer }
        var unproven = answer
        unproven.ok = false
        unproven.message = "Vélo’v n’a pas confirmé l’invitation. Elle a peut-être été utilisée."
        return unproven
    }
}

private let listedAfter: [Double] = [0, 1, 2, 3]

func completeInvitation(_ outcome: Outcome, pause: (Double) async -> Void, listed: () async throws -> Bool) async -> InvitationResult {
    let waits = outcome.ok || outcome.isUncertain ? listedAfter : outcome.code == "local.invitation.refused" ? [0] : []
    for wait in waits {
        if wait > 0 { await pause(wait) }
        if (try? await listed()) == true { return InvitationResult(outcome: Outcome(ok: true, httpStatus: outcome.httpStatus), converted: true) }
    }
    guard outcome.ok else { return InvitationResult(outcome: outcome, converted: false) }
    var unlisted = outcome
    unlisted.ok = false
    unlisted.message = "Vélo’v n’a pas encore créé votre ticket. Votre invitation a peut-être été utilisée."
    return InvitationResult(outcome: unlisted, converted: false)
}
