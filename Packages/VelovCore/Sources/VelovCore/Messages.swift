import Foundation

public enum Messages {
    public static let maxBikes = "trips.exception.invalid.customer.maxBikesRented"
    public static let releaseCodes: [String: String] = [
        "trips.exception.bookings.already.reserved": "Ce vélo est réservé par un autre usager. Choisissez-en un autre.",
        maxBikes: "Vous avez déjà un trajet en cours. Terminez-le avant de prendre un autre vélo.",
        "kiwi.exception.customer.rent.time.limit": "Il faut attendre un peu entre deux trajets. Réessayez dans quelques minutes.",
        "kiwi.exception.customer.insuffisant.right": "Votre abonnement n’est pas valide en ce moment.",
        "kiwi.exception.customer.paymentmode.not.valid": "Veuillez mettre à jour votre mode de paiement.",
        "kiwi.exception.no.release.bike": "Un problème technique empêche de libérer ce vélo.",
        "trips.exception.invalid.customer.credit": "Le crédit de votre compte ne suffit pas pour prendre un vélo."
    ]
    public static let releaseStates: [String: String] = [
        "ABORT": "Le déverrouillage a été annulé.",
        "NOK": "Le vélo n’a pas pu être déverrouillé.",
        "TIME_OUT": "La borne n’a pas répondu à temps.",
        "NOT_CONNECTED": "Aucun vélo n’est accroché à cette borne."
    ]
    public static let bookingCodes: [String: String] = [
        "booking.exception.bike.already.reserved": "Ce vélo est déjà réservé par un autre usager.",
        "bookings.exception.not.authorized": "Vous avez déjà une réservation en cours, ou moins de 10 points."
    ]
    public static let accountCodes: [String: String] = [
        "accounts.exception.validation.failed": "Vélo’v a refusé ces coordonnées : vérifiez le numéro de téléphone et l’adresse.",
        "accounts.exception.notacceptable.account.phone.invalid": "Ce numéro de téléphone n’est pas valide.",
        "rewards.exception.insufficient.rewards": "Votre solde de points ne suffit pas.",
        "rewards.exception.locked.account": "Votre compte Vélo’v doit être actif pour obtenir une invitation.",
        "rewards.exception.no.valid.subscription": "Vous devez avoir un abonnement en cours de validité pour obtenir une invitation."
    ]
    public static let rewardReasons: [String: String] = [
        "RATE_BIKE": "Vélo évalué", "START_STATION_FULL": "Départ d’une station pleine", "END_STATION_EMPTY": "Arrivée dans une station vide",
        "TRIP_BONUS": "Bonus de trajet", "START_TRIP_OVERFLOW": "Départ en station virtuelle", "REDUCTION": "Réduction sur un trajet",
        "BIKE_BOOKING": "Réservation d’un vélo", "PROMOCODE": "Invitation d’un proche"
    ]
    public static let tripStatuses: [String: String] = [
        "REQUESTED": "Demandé", "STARTED": "En cours", "PAUSED": "En pause", "FINISHED": "Terminé", "AUTO_FINISHED": "Terminé automatiquement",
        "REJECTED": "Refusé", "TIMEOUT": "Expiré", "ERROR": "En erreur", "WARNING": "Avertissement", "REVERSED": "Annulé"
    ]

    public static let noReply = "Vélo’v ne répond pas."
    public static let unlockNoAnswer = "Vélo’v ne répond pas. Le vélo est peut-être déverrouillé."
    public static let bookingNoAnswer = "Vélo’v ne répond pas. Le vélo est peut-être réservé."
    public static let bookingUnconfirmed = "Vélo’v n’a pas confirmé la réservation. Le vélo est peut-être réservé."
    public static let changeNoAnswer = "Vélo’v ne répond pas. La modification a peut-être été prise en compte."
    public static let changeUnconfirmed = "Vélo’v n’a pas confirmé la modification. Elle a peut-être été prise en compte."
    public static let viaNoAnswer = "Vélo’v ne répond pas. Les 15 minutes ont peut-être été ajoutées."
    public static let viaUnconfirmed = "Vélo’v n’a pas confirmé les minutes supplémentaires. Les 15 minutes ont peut-être été ajoutées."
    public static let contactNoAnswer = "Vélo’v ne répond pas. Votre message a peut-être déjà été envoyé."
    public static let contactUnconfirmed = "Vélo’v n’a pas confirmé l’envoi. Votre message a peut-être déjà été envoyé."
    public static let promoNoAnswer = "Vélo’v ne répond pas. Vos points ont peut-être été débités."
    public static let ticketNoAnswer = "Vélo’v ne répond pas. Votre invitation a peut-être été utilisée."
    public static let notSent = "Vélo’v ne répond pas. Rien n’a été envoyé."
    public static let uncertain = "Le résultat est incertain : vérifiez avant de réessayer."
    public static let unverified = "Le résultat est incertain et n’a pas pu être vérifié. Vérifiez de nouveau avant de réessayer."
    public static let busy = "Une autre action est en cours. Attendez sa réponse avant de recommencer."
    public static let unsaved = "Ce téléphone ne peut pas suivre cette action. Rien n’a été envoyé."
    public static let lost = "L’app a été fermée avant la réponse. L’action a peut-être abouti."
    public static let notApplied = "Vélo’v n’a rien enregistré. Vous pouvez réessayer."
    public static let profileDiffers = "Vélo’v affiche des coordonnées différentes de celles envoyées. Vérifiez-les avant de recommencer."
    public static let noneOpen = "Aucune station ouverte ne correspond à ce filtre."
    public static let bookingLapsed = "Ce vélo n’est plus réservé, mais \(Rules.bookingPoints) points ont peut-être été débités. Vous pouvez réessayer."
    public static let ratingUnconfirmed = "Vélo’v ne répond pas. La note a peut-être été enregistrée."
    public static let ratingUncertain = "Vélo’v n’a pas confirmé la note. Elle a peut-être été enregistrée."
    public static let ratingRefused = "Vélo’v a refusé cette note."
    public static let bookingsUnreadable = "Vos réservations n’ont pas pu être lues."
    public static let releaseFailed = "Le déverrouillage n’a pas abouti."
    public static let bookingFailed = "La réservation de votre vélo n’a pas fonctionné."
    public static let sessionRefused = "Votre session n’est plus valide. Reconnectez-vous."
    public static let sessionExpired = "Votre session a expiré. Reconnectez-vous."
    public static let loginRefused = "Vélo’v a refusé la connexion."
    public static let otherDevice = "Votre compte est déjà connecté sur un autre appareil. Déconnectez-le avant de réessayer."
    public static let loginUnfinished = "La connexion n’a pas abouti. Réessayez."
    public static let loginLater = "La connexion n’a pas abouti. Réessayez dans un instant."
    public static let loginOffline = "La connexion n’a pas abouti. Vérifiez votre accès à Internet."
    public static let credentials = "L’adresse e-mail ou le code secret est incorrect."
    public static let remoteLogoutUnconfirmed = "La déconnexion est faite sur ce téléphone, mais Vélo’v ne l’a pas encore confirmée."
    public static let guestFailed = "Le mode sans compte n’a pas pu s’ouvrir. Réessayez."
    public static let missing = "Indisponible pour le moment"
    public static let stationsUnavailable = "Les stations sont momentanément indisponibles."
    public static let stationBikesUnavailable = "Les vélos de cette station sont momentanément indisponibles."
    public static let bikeUnavailable = "Ce vélo est momentanément indisponible."
    public static let refreshFailed = "L’actualisation n’a pas abouti. Réessayez dans un instant."
    public static let accountUnavailable = "Certaines informations Vélo’v ne sont pas disponibles pour le moment."
    public static let soon = "Bientôt disponible"
}

private func failure(_ outcome: Outcome, _ known: String?, failed: String, unsure: String) -> Outcome {
    guard !outcome.ok else { return outcome }
    var result = outcome
    result.message = known ?? (outcome.httpStatus == 401 ? Messages.sessionExpired : outcome.httpStatus == 403 ? Messages.sessionRefused
                               : outcome.isUncertain ? unsure : failed)
    return result
}

public func releaseOutcome(httpStatus: Int, code: String?, detail: String?, transactionState: String?) -> Outcome {
    failure(Outcome(ok: httpStatus == 200 && transactionState == "OK", httpStatus: httpStatus, transactionState: transactionState, code: code, detail: detail),
            code.flatMap { Messages.releaseCodes[$0] } ?? transactionState.flatMap { Messages.releaseStates[$0] },
            failed: Messages.releaseFailed, unsure: Messages.unlockNoAnswer)
}

public func bookingOutcome(httpStatus: Int, code: String?, detail: String?) -> Outcome {
    failure(Outcome(ok: (200..<300).contains(httpStatus), httpStatus: httpStatus, code: code, detail: detail), code.flatMap { Messages.bookingCodes[$0] },
            failed: Messages.bookingFailed, unsure: Messages.bookingNoAnswer)
}

public func accountOutcome(httpStatus: Int, readable: Bool, code: String?, detail: String?, failed: String, unsure: String, unconfirmed: String? = nil) -> Outcome {
    let answered = (200..<300).contains(httpStatus)
    return failure(Outcome(ok: answered && readable, httpStatus: httpStatus, code: code, detail: detail), code.flatMap { Messages.accountCodes[$0] },
                   failed: failed, unsure: answered ? unconfirmed ?? unsure : unsure)
}

public func ratingOutcome(_ outcome: Outcome) -> Outcome {
    guard !outcome.ok, outcome.code?.hasPrefix("local.") != true else { return outcome }
    var rated = outcome
    rated.message = outcome.httpStatus == 0 ? Messages.ratingUnconfirmed : outcome.isUncertain ? Messages.ratingUncertain : Messages.ratingRefused
    return rated
}
