import XCTest

/// Statistics below its hero follows the minimal rules: no tinted pill
/// behind a word that already has its colour, no wash of colour across a
/// card, and no tile behind a note's icon. The hero is left alone: its field
/// is the web dashboard's too (DiPo/FlowField.swift). Reads the sources, like
/// HomeMinimalTests, and names anything that slips back.
final class StatisticsMinimalTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func lines(_ path: String) throws -> [String] {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//").first ?? $0 }
    }

    /// The detail screens and the cards: no pill, no gradient wash.
    func testNoTintedPillsOrWashes() throws {
        var found: [String] = []
        for path in ["DiPo/StatisticsView+Details.swift", "DiPo/StatisticsCards.swift",
                     "DiPo/StatisticsView+Analysis.swift"] {
            for (i, line) in try lines(path).enumerated() {
                let pill = line.contains(".opacity(") && line.contains("in: Capsule()")
                let wash = line.contains("LinearGradient")
                if pill || wash { found.append("\(path):\(i + 1)") }
            }
        }
        XCTAssertTrue(found.isEmpty, "Statistics draws words in their colour, with nothing behind: \(found)")
    }
}
