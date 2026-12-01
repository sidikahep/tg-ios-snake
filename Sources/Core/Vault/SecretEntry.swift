import Foundation

public enum SecretDestination: Equatable, Sendable {
    case messenger
    case lock
}

public enum SecretEntry {
    /// The record-tile gesture always opens the messenger until a password exists.
    public static func destination(hasPassword: Bool) -> SecretDestination {
        hasPassword ? .lock : .messenger
    }
}
