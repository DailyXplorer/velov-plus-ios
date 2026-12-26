import Foundation

public enum ToastAction: Equatable, Sendable {
    case openSettings
}

public enum ToastTone: Equatable, Sendable {
    case notice, done
}

public func favoriteSaved(_ station: String, on: Bool) -> String {
    on ? "La station \(station) a été ajoutée à vos favoris." : "La station \(station) a été retirée de vos favoris."
}

public struct Toast: Equatable, Sendable, Identifiable {
    public let id: Int
    public let message: String
    public let action: ToastAction?
    public let tone: ToastTone
}

public struct ToastSlot: Equatable, Sendable {
    public private(set) var current: Toast?
    private var issued = 0

    public init() {}

    @discardableResult
    public mutating func show(_ message: String, action: ToastAction? = nil, tone: ToastTone = .notice) -> Toast {
        issued += 1
        let toast = Toast(id: issued, message: message, action: action, tone: tone)
        current = toast
        return toast
    }

    public mutating func dismiss(_ id: Int) {
        if current?.id == id { current = nil }
    }
}
