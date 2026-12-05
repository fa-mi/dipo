import XCTest
@testable import DiPo

/// The splash and the welcome as the approved mock draws them
/// (.mock/desain-referensi.html, A). Build 187 shrank DiPo into his ring and
/// screen-blended him, which washed him out, and the splash had none of the
/// mock's picture. Reads the sources, like ScrollWidthTests.
@MainActor
final class WelcomeLookTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// ADR-005: the logo is the app icon, drawn plainly, where DiPo's face
    /// was. No mascot on the first screens.
    func testTheLogoIsTheAppIcon() throws {
        let hero = try source("DiPo/WelcomeHero.swift")
        let auth = try source("AuthViews.swift")
        XCTAssertFalse(hero.contains(".blendMode("))
        for text in [hero, auth] {
            XCTAssertFalse(text.contains("DiPoMascot"))
            XCTAssertFalse(text.contains("DiPoFace("))
            XCTAssertFalse(text.contains("WelcomeMascot("))
        }
        let welcome = auth.components(separatedBy: "struct SocialLoginView").last ?? ""
        XCTAssertTrue(welcome.contains("DiPoAppMark()"))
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

    /// The splash is the welcome's picture: its ground, its things, the logo.
    func testTheSplashIsTheWelcomesPicture() throws {
        let auth = try source("AuthViews.swift")
        let splash = auth.components(separatedBy: "struct SplashView").last?
            .components(separatedBy: "// MARK: - Setup Flow").first ?? ""
        for part in ["WelcomeGround()", "FloatingThings(things: FloatingThings.welcome)", "DiPoAppMark(size: 96)"] {
            XCTAssertTrue(splash.contains(part), part)
        }
    }
}
