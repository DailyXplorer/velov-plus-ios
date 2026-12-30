import Foundation

private let french = Locale(identifier: "fr_FR")

// Créés une seule fois : la lecture des stations met en forme plus de 400 noms d’affilée.
private let stationNumberPattern = /^\d+\s*[-–\/]\s*/
private let stationDistrictPattern = /^(?i)lyon\s*\(?\s*0?\d{1,2}\s*\)?\s*[-–]\s*/

public func stationTitle(_ name: String) -> String {
    let stripped = name.replacing(stationNumberPattern, with: "").replacing(stationDistrictPattern, with: "")
    var characters = Array(stripped.lowercased(with: french))
    let openers: Set<Character> = ["/", "(", "-", "’", "'"]
    for index in characters.indices where characters[index].isLetter {
        let before = index == 0 ? nil : characters[index - 1]
        if before == nil || before!.isWhitespace || openers.contains(before!) {
            characters[index] = Character(String(characters[index]).uppercased(with: french))
        }
    }
    for index in characters.indices.dropFirst().dropLast(2) where "DL".contains(characters[index]) {
        if characters[index - 1].isWhitespace, "'’".contains(characters[index + 1]), characters[index + 2].isLetter {
            characters[index] = Character(characters[index].lowercased())
        }
    }
    return String(characters)
}

// Un formateur coûte bien plus à créer qu’à utiliser, et les listes en demandent plusieurs par ligne à chaque affichage :
// chacun est donc gardé, un par style. Le verrou couvre aussi les appels hors du fil principal (Journal technique).
private final class NumberFormatters: @unchecked Sendable {
    enum Style: Hashable { case euros, decimal(minimum: Int, maximum: Int) }

    private var formatters: [Style: NumberFormatter] = [:]
    private let lock = NSLock()

    func string(_ value: Double, _ style: Style) -> String? {
        lock.withLock {
            let formatter = formatters[style] ?? make(style)
            formatters[style] = formatter
            return formatter.string(from: NSNumber(value: value))
        }
    }

    private func make(_ style: Style) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = french
        formatter.groupingSeparator = "\u{00A0}"
        formatter.currencyGroupingSeparator = "\u{00A0}"
        switch style {
        case .euros:
            formatter.numberStyle = .currency
            formatter.currencyCode = "EUR"
        case .decimal(let minimum, let maximum):
            formatter.numberStyle = .decimal
            formatter.maximumFractionDigits = maximum
            formatter.minimumFractionDigits = minimum
        }
        return formatter
    }
}

private let numberFormatters = NumberFormatters()

public func formatPrice(_ cents: Double) -> String {
    numberFormatters.string(cents / 100, .euros) ?? "\(cents / 100) €"
}

public func formatNumber(_ value: Double, maximumFractionDigits: Int = 3, minimumFractionDigits: Int = 0) -> String {
    numberFormatters.string(value, .decimal(minimum: minimumFractionDigits, maximum: maximumFractionDigits)) ?? String(value)
}

public func formatNumber(_ value: Int) -> String {
    formatNumber(Double(value))
}

public func formatMinutes(_ minutes: Double) -> String {
    let whole = Int(minutes.rounded())
    guard whole >= 60 else { return "\(whole)\u{00A0}min" }
    return "\(formatNumber(whole / 60))\u{00A0}h\u{00A0}\(whole % 60)\u{00A0}min"
}

public func frenchSpaced(_ text: String) -> String {
    text.replacingOccurrences(of: " (?=[?!:;%])", with: "\u{00A0}", options: .regularExpression)
}

public func capitalize(_ text: String) -> String {
    guard let first = text.first else { return text }
    return String(first).uppercased(with: french) + text.dropFirst()
}

private let particles: Set<String> = ["de", "du", "des", "la", "le"]

public func formatName(_ name: String) -> String {
    let words = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: french).split(whereSeparator: \.isWhitespace).map(String.init)
    return words.enumerated().map { index, word in
        if index > 0 && particles.contains(word) { return word }
        return word.split(separator: "-", omittingEmptySubsequences: false).enumerated().map { partIndex, part -> String in
            let characters = Array(part)
            if characters.count >= 3, characters[0] == "d", "’'".contains(characters[1]) {
                return (index > 0 || partIndex > 0 ? "d" : "D") + String(characters[1]) + capitalize(String(characters[2...]))
            }
            var pieces = [""]
            for character in part {
                pieces[pieces.count - 1].append(character)
                if "’'".contains(character) { pieces.append("") }
            }
            return pieces.map(capitalize).joined()
        }.joined(separator: "-")
    }.joined(separator: " ")
}

public func formatDistance(_ metres: Double) -> String {
    let rounded = max(10, Int((metres / 10).rounded()) * 10)
    if rounded < 1000 { return "\(rounded)\u{a0}m" }
    return "\(formatNumber(metres / 1000, maximumFractionDigits: metres < 10_000 ? 1 : 0))\u{a0}km"
}

public func outOfFive(_ value: Double) -> String {
    formatNumber(value / 20, maximumFractionDigits: 1, minimumFractionDigits: 1)
}

public func shortPlan(_ title: String?) -> String {
    guard let title else { return "Aucun" }
    let head = title.split(separator: /\s[–-]\s/, maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? title
    let short = head.replacing(/^(?i)V[ée]lo[’']v\s+/, with: "")
    return short.isEmpty ? title : short
}

public func formatPhone(_ raw: String) -> String {
    let compact = raw.filter { !" .-\u{00A0}\u{202F}".contains($0) }
    let pairs = { (digits: Substring) in stride(from: 0, to: digits.count, by: 2).map { String(digits.dropFirst($0).prefix(2)) } }
    if let match = compact.wholeMatch(of: /\+33([1-9])(\d{8})/) {
        return (["+33", String(match.1)] + pairs(match.2)).joined(separator: "\u{00A0}")
    }
    if compact.wholeMatch(of: /0[1-9]\d{8}/) != nil {
        return pairs(Substring(compact)).joined(separator: "\u{00A0}")
    }
    return raw.trimmingCharacters(in: .whitespaces)
}
