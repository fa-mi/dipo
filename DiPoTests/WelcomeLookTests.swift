import XCTest
@testable import DiPo

/// The welcome as the approved mock draws it (.mock/desain-referensi.html, A),
/// and the splash as ChatGPT drew it (ADR-010). Build 187 shrank DiPo into his
/// ring and screen-blended him, which washed him out. Reads the sources, like
/// ScrollWidthTests.
@MainActor
final class WelcomeLookTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// DiPo is drawn plainly, his face filling the ring.
    func testDiPoIsNotBlendedAway() throws {
        let hero = try source("DiPo/WelcomeHero.swift")
        XCTAssertFalse(hero.contains(".blendMode("))
        XCTAssertTrue(hero.contains("Image(\"DiPoMascot\")"))
    }

    /// Every thing is on the screen, or in its band, by its centre.
    func testTheThingsSitWhereTheMockHasThem() {
        for t in FloatingThings.welcome + FloatingThings.welcomeBand {
            XCTAssertTrue((0...1).contains(t.x) && (0...1).contains(t.y), t.emoji)
        }
        XCTAssertEqual(FloatingThings.welcome.count, 10)
        XCTAssertEqual(FloatingThings.welcomeTop.count, 6)
        XCTAssertEqual(Set(FloatingThings.welcomeBand.map(\.emoji)),
                       Set(FloatingThings.welcome.suffix(4).map(\.emoji)),
                       "the band is the mock's bottom row")
        // A short screen keeps the first row only.
        XCTAssertTrue(FloatingThings.welcome.filter(\.tallOnly).allSatisfy { $0.y > 0.2 })
    }

    /// Smaller than the mock and whole on the screen: in build 189 the things
    /// ran off the edges and the splash read as zoomed in. Checked on an SE,
    /// a 6.1-inch phone and a Pro Max.
    func testTheThingsAreWholeOnTheScreen() {
        for width: CGFloat in [375, 393, 440] {
            let screen = CGSize(width: width, height: width * 2.17)
            for t in FloatingThings.welcome {
                let at = FloatingThings.placed(t, in: screen)
                XCTAssertLessThanOrEqual(at.side, t.size * FloatingThings.calm + 0.001, t.emoji)
                XCTAssertGreaterThanOrEqual(at.center.x - at.side / 2, FloatingThings.margin, "\(t.emoji) at \(width)")
                XCTAssertLessThanOrEqual(at.center.x + at.side / 2, width - FloatingThings.margin, "\(t.emoji) at \(width)")
            }
        }
        XCTAssertLessThan(FloatingThings.calm, 1)
    }

    /// The splash is ChatGPT's (ADR-010): its ground and curves, the mark,
    /// "DiPo", the tagline and the plan's pill, green for Free and gold for
    /// Royal. The welcome's picture stays on the welcome.
    func testTheSplashIsChatGPTs() throws {
        let auth = try source("AuthViews.swift")
        let splash = auth.components(separatedBy: "struct SplashView").last?
            .components(separatedBy: "// MARK: - Setup Flow").first ?? ""
        for part in ["SplashGround(isRoyal: isRoyal)", "SplashMark(isRoyal: false", "SplashMark(isRoyal: true",
                     "loc(\"auth.tagline\")", "loc(\"premium.plan.free\")", "loc(\"premium.plan.royal\")",
                     "PremiumManager.shared.plan == .royal"] {
            XCTAssertTrue(splash.contains(part), part)
        }
        for gone in ["WelcomeMascot(", "FloatingThings("] {
            XCTAssertFalse(splash.contains(gone), gone)
        }
    }

    /// The curves run edge to edge as drawn: the top one from the left edge
    /// to the top edge, the bottom one across the whole width, low on the left.
    func testTheSplashCurvesMeetTheEdges() {
        let screen = CGRect(x: 0, y: 0, width: 393, height: 852)
        let top = SplashCurve(edge: .top).path(in: screen).boundingRect
        XCTAssertEqual(top.minX, 0, accuracy: 0.5)
        XCTAssertEqual(top.minY, 0, accuracy: 0.5)
        XCTAssertEqual(top.maxX, 0.635 * 393, accuracy: 0.5)
        XCTAssertEqual(top.maxY, 0.233 * 852, accuracy: 0.5)
        let bottom = SplashCurve(edge: .bottom).path(in: screen).boundingRect
        XCTAssertEqual(bottom.width, 393, accuracy: 0.5)
        XCTAssertEqual(bottom.maxY, 0.94 * 852, accuracy: 0.5)
        XCTAssertGreaterThan(bottom.minY, 0.69 * 852)
        // The sheet beyond each curve is its corner, never the middle.
        XCTAssertTrue(SplashCurve(edge: .top, closed: true).path(in: screen).contains(CGPoint(x: 10, y: 10)))
        XCTAssertTrue(SplashCurve(edge: .bottom, closed: true).path(in: screen).contains(CGPoint(x: 380, y: 840)))
        for edge in [SplashCurve.Edge.top, .bottom] {
            XCTAssertFalse(SplashCurve(edge: edge, closed: true).path(in: screen).contains(CGPoint(x: 196, y: 426)))
            let curve = SplashCurve(edge: edge)
            XCTAssertLessThan(curve.peak, curve.end, "the line is brightest before it ends")
        }
    }
}
