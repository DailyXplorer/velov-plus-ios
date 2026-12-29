import Foundation

public struct ProfileDraft: Equatable, Sendable {
    public var firstName: String
    public var lastName: String
    public var address: String
    public var complement: String
    public var zipCode: String
    public var city: String
    public var country: String
    public var phone: String

    public init(_ profile: Profile) {
        firstName = formatName(profile.firstName); lastName = formatName(profile.lastName)
        address = profile.address ?? ""; complement = profile.addressComplement ?? ""; zipCode = profile.zipCode ?? ""
        city = profile.city ?? ""; country = profile.country ?? "FR"; phone = profile.phoneNumber ?? ""
    }

    public func rebased(from old: Profile, to new: Profile) -> ProfileDraft {
        let before = ProfileDraft(old)
        var next = ProfileDraft(new)
        for field in [\ProfileDraft.firstName, \.lastName, \.address, \.complement, \.zipCode, \.city, \.country, \.phone] where self[keyPath: field] != before[keyPath: field] {
            next[keyPath: field] = self[keyPath: field]
        }
        return next
    }

    public func dropping(_ sent: ProfileBody, for profile: Profile) -> ProfileDraft {
        let shown = ProfileDraft(profile)
        var next = self
        if sent.firstName != nil { next.firstName = shown.firstName }
        if sent.lastName != nil { next.lastName = shown.lastName }
        if sent.address != nil { next.address = shown.address; next.complement = shown.complement }
        if sent.zipCode != nil { next.zipCode = shown.zipCode }
        if sent.city != nil { next.city = shown.city }
        if sent.country != nil { next.country = shown.country }
        if sent.phoneNumber != nil { next.phone = shown.phone }
        return next
    }
}

public struct ProfileProblem: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

private func nameError(_ field: ProfileField) -> String {
    "Ce \(field == .firstName ? "prénom" : "nom") n’est pas valide. Utilisez uniquement des lettres, des espaces, des apostrophes et des traits d’union, avec \(Rules.nameMax)\u{a0}caractères au plus."
}

public func reviewProfile(_ profile: Profile, _ draft: ProfileDraft) -> Result<ProfileBody, ProfileProblem>? {
    var body = ProfileBody()
    let trim = { (value: String) in value.trimmingCharacters(in: .whitespacesAndNewlines) }
    let changed = { (value: String, before: String?) in value != (before ?? "") }
    for (key, value, before, empty) in [(\ProfileBody.firstName, draft.firstName, profile.firstName, "Saisissez votre prénom."),
                                        (\ProfileBody.lastName, draft.lastName, profile.lastName, "Saisissez votre nom.")] {
        let name = cleanName(value)
        if !changed(name, before) || name == formatName(before) { continue }
        if name.isEmpty { return .failure(ProfileProblem(empty)) }
        body[keyPath: key] = name
    }
    let address = trim(draft.address), complement = trim(draft.complement), zipCode = trim(draft.zipCode), city = trim(draft.city)
    if changed(address, profile.address) || changed(complement, profile.addressComplement) {
        if address.isEmpty { return .failure(ProfileProblem("Saisissez une adresse.")) }
        body.address = ProfileAddress(name: address, complement: complement)
    }
    if changed(zipCode, profile.zipCode) { body.zipCode = zipCode }
    if changed(city, profile.city) { body.city = city }
    if draft.country != ProfileDraft(profile).country { body.country = draft.country }
    let phone = normalizePhone(draft.phone, country: draft.country)
    if phone != (profile.phoneNumber ?? ""), trim(draft.phone) != (profile.phoneNumber ?? "") { body.phoneNumber = phone }
    switch body.problem() {
    case .empty?: return nil
    case nil: return .success(body)
    case .firstName?: return .failure(ProfileProblem(nameError(.firstName)))
    case .lastName?: return .failure(ProfileProblem(nameError(.lastName)))
    case .phoneNumber?: return .failure(ProfileProblem("Ce numéro de téléphone n’est pas valide. Exemple : 06 12 34 56 78."))
    case .zipCode?: return .failure(ProfileProblem("Ce code postal n’est pas valide."))
    case .city?: return .failure(ProfileProblem("Saisissez une ville."))
    case .address?: return .failure(ProfileProblem("L’adresse ne doit pas dépasser \(Rules.addressMax) caractères."))
    case .country?: return .failure(ProfileProblem("Ces coordonnées ne sont pas valides."))
    }
}
