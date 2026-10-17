import Combine
import SwiftUI

/// MyFan localization manager.
///
/// Concurrency: lookups may run from any thread, so `localizedString` is
/// nonisolated and reads `activeBundle` — a benign-race mirror only written
/// on language changes. The Published bundle drives SwiftUI refreshes on the
/// main actor.
class LocalizationManager: ObservableObject {
    nonisolated static let shared = LocalizationManager()

    /// New installs follow the macOS UI language (en/es/zh-Hans supported);
    /// users can still override it in Settings, which persists to the same key.
    nonisolated static var systemDefaultLanguage: String {
        defaultLanguage(forPreferred: Locale.preferredLanguages)
    }

    /// 所有中文变体（含繁体）都落到简体中文：比回退到英文更好读。
    nonisolated static func defaultLanguage(forPreferred preferred: [String]) -> String {
        guard let first = preferred.first else { return "en" }
        if first.hasPrefix("es") { return "es" }
        if first.hasPrefix("zh") { return "zh-Hans" }
        return "en"
    }

    @AppStorage("appLanguage") var language: String = LocalizationManager.systemDefaultLanguage {
        didSet {
            updateBundle()
        }
    }

    @Published var bundle: Bundle?

    private nonisolated(unsafe) var activeBundle: Bundle?

    var locale: Locale {
        Locale(identifier: language)
    }

    private nonisolated init() {
        let language =
            UserDefaults.standard.string(forKey: "appLanguage")
            ?? Self.systemDefaultLanguage
        activeBundle = Self.resolveBundle(for: language)
    }

    private func updateBundle() {
        let resolved = Self.resolveBundle(for: language)
        activeBundle = resolved
        bundle = resolved
    }

    /// SwiftPM's generated `Bundle.module` accessor only checks the main
    /// bundle root and the absolute `.build` path of the build machine, so a
    /// staged .app (resources in `Contents/Resources`) would abort at launch
    /// on every other Mac. Resolve the packaged locations first and keep
    /// `Bundle.module` only as the dev fallback (`swift run` / `swift test`).
    private nonisolated static let resourceBundle: Bundle = {
        let bundleName = "MyFan_MyFanApp.bundle"
        let candidates: [URL?] = [
            Bundle.main.resourceURL,  // staged app: MyFan.app/Contents/Resources
            Bundle.main.bundleURL,  // bare executable next to the bundle
        ]
        for candidate in candidates {
            let url = candidate?.appendingPathComponent(bundleName)
            if let url, FileManager.default.fileExists(atPath: url.path),
                let bundle = Bundle(url: url)
            {
                return bundle
            }
        }
        return Bundle.module
    }()

    /// Resources live in the SwiftPM module bundle; fall back to `Bundle.main`
    /// for safety when the module bundle lacks the requested localization.
    private nonisolated static func resolveBundle(for language: String) -> Bundle {
        for candidate in [resourceBundle, Bundle.main] {
            guard let localization = matchingLocalization(language, in: candidate.localizations) else { continue }
            if let path = candidate.path(forResource: localization, ofType: "lproj"),
                let bundle = Bundle(path: path)
            {
                return bundle
            }
        }
        return resourceBundle
    }

    /// Xcode 26 的 SwiftPM 会把 zh-Hans.lproj 小写成 zh-hans.lproj，而 Bundle 的
    /// 资源查找区分大小写，所以按不区分大小写匹配实际打包出的本地化名。
    nonisolated static func matchingLocalization(_ language: String, in available: [String]) -> String? {
        available.first { $0.caseInsensitiveCompare(language) == .orderedSame }
    }

    nonisolated func localizedString(_ key: String, arguments: CVarArg...) -> String {
        let selectedBundle = activeBundle ?? Self.resourceBundle
        let format = selectedBundle.localizedString(forKey: key, value: nil, table: "Localizable")

        if arguments.isEmpty {
            return format
        }

        return String(format: format, arguments: arguments)
    }
}
