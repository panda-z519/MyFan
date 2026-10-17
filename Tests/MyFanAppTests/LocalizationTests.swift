import XCTest

@testable import MyFanApp

final class LocalizationTests: XCTestCase {
    private static let languages = ["en", "es", "zh-Hans"]

    private static let resourcesURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Sources/MyFanApp/Resources")

    private func strings(_ language: String) throws -> [String: String] {
        let url = Self.resourcesURL.appendingPathComponent("\(language).lproj/Localizable.strings")
        let table = try XCTUnwrap(
            NSDictionary(contentsOf: url) as? [String: String],
            "\(language) Localizable.strings 无法解析")
        return table
    }

    /// 只比较格式说明符序列：缺失或错位的 %d/%@ 会在运行时崩溃或显示错值。
    private func specifiers(_ format: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: "%(?:\\d+\\$)?[@dDfiuxX%]")
        let range = NSRange(format.startIndex..., in: format)
        return regex.matches(in: format, range: range).compactMap {
            Range($0.range, in: format).map { String(format[$0]) }
        }
    }

    func testEveryLanguageHasTheSameKeys() throws {
        let reference = try strings("en")
        for language in Self.languages where language != "en" {
            let table = try strings(language)
            XCTAssertEqual(
                Set(reference.keys).subtracting(table.keys).sorted(), [],
                "\(language) 缺少这些键")
            XCTAssertEqual(
                Set(table.keys).subtracting(reference.keys).sorted(), [],
                "\(language) 多出这些键")
        }
    }

    func testFormatSpecifiersMatchEnglish() throws {
        let reference = try strings("en")
        for language in Self.languages where language != "en" {
            let table = try strings(language)
            for (key, english) in reference {
                guard let translated = table[key] else { continue }
                XCTAssertEqual(
                    specifiers(translated), specifiers(english),
                    "\(language) 的 \(key) 格式说明符与英文不一致")
            }
        }
    }

    func testLocalizationLookupIgnoresBuildToolCase() {
        XCTAssertEqual(LocalizationManager.matchingLocalization("zh-Hans", in: ["zh-hans", "en", "es"]), "zh-hans")
        XCTAssertEqual(LocalizationManager.matchingLocalization("zh-Hans", in: ["zh-Hans", "en"]), "zh-Hans")
        XCTAssertNil(LocalizationManager.matchingLocalization("fr", in: ["zh-Hans", "en"]))
    }

    func testSystemLanguageMapsToShippedLocalization() {
        XCTAssertEqual(LocalizationManager.defaultLanguage(forPreferred: ["zh-Hans-CN", "en-US"]), "zh-Hans")
        XCTAssertEqual(LocalizationManager.defaultLanguage(forPreferred: ["zh-Hant-TW"]), "zh-Hans")
        XCTAssertEqual(LocalizationManager.defaultLanguage(forPreferred: ["es-MX"]), "es")
        XCTAssertEqual(LocalizationManager.defaultLanguage(forPreferred: ["fr-FR", "zh-Hans"]), "en")
        XCTAssertEqual(LocalizationManager.defaultLanguage(forPreferred: []), "en")
    }
}
