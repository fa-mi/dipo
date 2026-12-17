import XCTest
@testable import DiPo

/// Dates are written in the app's language, not the phone's. An Indonesian
/// app on an English iPhone said "Bulan ini: Saturday, Dec 5": the day and
/// month came from the phone, the words around them from the app.
///
/// `Date.formatted(...)`, `DateFormatter` and `DatePicker` all take the
/// phone's locale unless told otherwise, so each one is given
/// `LanguageManager.shared.currentLocale`.
@MainActor
final class AppLanguageDatesTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Saturday 5 December 2026, at noon UTC so it is the 5th in every
    /// time zone a runner might use.
    private let saturday = Date(timeIntervalSince1970: 1_796_472_000)

    private func written(in language: LanguageManager.Language) -> (day: String, month: String) {
        let saved = LanguageManager.shared.current
        defer { LanguageManager.shared.current = saved }
        LanguageManager.shared.current = language
        let locale = LanguageManager.shared.currentLocale
        let day = saturday.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale))
        let month = DateFormatterCache.template("MMMyyyy").string(from: saturday)
        return (day, month)
    }

    /// The same date reads in Indonesian when the app is in Indonesian and in
    /// English when it is in English, whatever the phone is set to.
    func testTheSameDateFollowsTheAppLanguage() {
        let id = written(in: .indonesian)
        XCTAssertTrue(id.day.contains("Sabtu"), id.day)
        XCTAssertTrue(id.day.contains("Des"), id.day)
        XCTAssertTrue(id.month.contains("Des"), id.month)

        let en = written(in: .english)
        XCTAssertTrue(en.day.contains("Saturday"), en.day)
        XCTAssertTrue(en.day.contains("Dec"), en.day)
        XCTAssertTrue(en.month.contains("Dec"), en.month)
    }

    /// Every place the app writes a date passes the app's locale. A new one
    /// that forgets fails here, with its file and line.
    func testEveryDateIsGivenTheAppLocale() throws {
        var misses: [String] = []
        var checked = 0
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        while let url = files?.nextObject() as? URL {
            guard url.pathExtension == "swift", !url.path.contains("/DiPoTests/") else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            let lines = text.components(separatedBy: "\n")

            func lineNumber(_ index: String.Index) -> Int {
                text[..<index].reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
            }
            func isComment(_ index: String.Index) -> Bool {
                lines[lineNumber(index) - 1].trimmingCharacters(in: .whitespaces).hasPrefix("//")
            }
            func miss(_ index: String.Index, _ why: String) {
                misses.append("\(url.lastPathComponent):\(lineNumber(index)): \(why)")
            }
            /// The text inside the parentheses that open at `open`.
            func group(from open: String.Index) -> Substring {
                var depth = 0
                var i = open
                while i < text.endIndex {
                    if text[i] == "(" { depth += 1 }
                    if text[i] == ")" { depth -= 1; if depth == 0 { return text[open...i] } }
                    i = text.index(after: i)
                }
                return text[open...]
            }
            func each(_ needle: String, _ body: (Range<String.Index>) -> Void) {
                var from = text.startIndex
                while let r = text.range(of: needle, range: from..<text.endIndex) {
                    if !isComment(r.lowerBound) { body(r) }
                    from = r.upperBound
                }
            }

            // `formatted(date:time:)` has no locale to pass.
            each("formatted(date:") { r in
                checked += 1
                miss(r.lowerBound, "use .formatted(Date.FormatStyle(date:time:).locale(LanguageManager.shared.currentLocale))")
            }
            // SwiftUI's Text(_:format:) can take the environment's locale over the style's.
            each("format: .dateTime") { r in
                checked += 1
                miss(r.lowerBound, "use Text(date.formatted(... .locale(LanguageManager.shared.currentLocale)))")
            }
            for needle in [".formatted(.dateTime", ".formatted(Date.FormatStyle"] {
                each(needle) { r in
                    checked += 1
                    let open = text.index(r.lowerBound, offsetBy: ".formatted".count)
                    if !group(from: open).contains(".locale(") { miss(r.lowerBound, "date format without .locale(...)") }
                }
            }
            // A picker reads the environment's locale; its modifier chain sets it.
            each("DatePicker(") { r in
                checked += 1
                let call = group(from: text.index(before: r.upperBound))
                let chain = text[call.endIndex...].prefix(600)
                    .components(separatedBy: "\n").dropFirst().prefix { $0.trimmingCharacters(in: .whitespaces).hasPrefix(".") }
                if !chain.contains(where: { $0.contains("\\.locale") }) {
                    miss(r.lowerBound, "DatePicker without .environment(\\.locale, LanguageManager.shared.currentLocale)")
                }
            }
            each("DateFormatter()") { r in
                guard !text[..<r.lowerBound].hasSuffix("ISO8601") else { return }
                checked += 1
                let at = lineNumber(r.lowerBound) - 1
                if !lines[at..<min(at + 8, lines.count)].contains(where: { $0.contains("locale") }) {
                    miss(r.lowerBound, "DateFormatter without a locale; DateFormatterCache has one")
                }
            }
        }
        XCTAssertGreaterThan(checked, 40, "the scan found too few dates to be looking in the right place")
        XCTAssertTrue(misses.isEmpty, misses.joined(separator: "\n"))
    }
}
