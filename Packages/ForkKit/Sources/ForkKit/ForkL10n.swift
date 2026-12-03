import Foundation

public enum ForkL10n: Sendable {
    public static func string(_ key: String) -> String {
        Bundle.module.localizedString(forKey: key, value: nil, table: nil)
    }
}
