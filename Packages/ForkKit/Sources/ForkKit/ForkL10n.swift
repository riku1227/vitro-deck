import Foundation

public enum ForkL10n: Sendable {
    public static func string(_ key: String) -> String {
        let language = Bundle.main.preferredLocalizations.first
        let bundle = language.flatMap {
            Bundle.module.url(forResource: $0, withExtension: "lproj").flatMap(Bundle.init(url:))
        } ?? Bundle.module
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }
}
