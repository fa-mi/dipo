import XCTest
import SwiftUI
import UIKit
@testable import DiPo

/// DiPo's logo, the DP monogram (ADR-005 in fa-mi/dipo-mcp). The shape is
/// fixed; only its colour changes. Reads the sources and the icon files, like
/// ScrollWidthTests.
@MainActor
final class DiPoMonogramTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// On the grid of 100: the D runs 18 to 82 across and 13.5 to 86.5 down.
    func testTheMonogramSitsOnItsGrid() {
        let box = DiPoMonogram().path(in: CGRect(x: 0, y: 0, width: 100, height: 100)).boundingRect
        XCTAssertEqual(box.minX, 18, accuracy: 0.01)
        XCTAssertEqual(box.maxX, 82, accuracy: 0.01)
        XCTAssertEqual(box.minY, 13.5, accuracy: 0.01)
        XCTAssertEqual(box.maxY, 86.5, accuracy: 0.01)
    }

    /// Filled even-odd, the stem and both bowls are ink and both counters are
    /// holes. A bowl drawn round the wrong side would fail here.
    func testTheCountersAreHoles() {
        let path = DiPoMonogram().path(in: CGRect(x: 0, y: 0, width: 100, height: 100))
        let ink: [CGPoint] = [
            CGPoint(x: 22, y: 50),     // the stem
            CGPoint(x: 78, y: 50),     // the D's bowl, right
            CGPoint(x: 45.5, y: 18),   // the D's bowl, top
            CGPoint(x: 55, y: 45.5),   // the P's bowl
        ]
        let empty: [CGPoint] = [
            CGPoint(x: 50, y: 70),     // the D's counter
            CGPoint(x: 40, y: 45),     // the P's counter
            CGPoint(x: 90, y: 50),     // right of the D
            CGPoint(x: 10, y: 50),     // left of the stem
            CGPoint(x: 18.3, y: 13.8), // the rounded top-left corner
        ]
        for p in ink { XCTAssertTrue(path.contains(p, eoFill: true), "\(p) should be ink") }
        for p in empty { XCTAssertFalse(path.contains(p, eoFill: true), "\(p) should be empty") }
    }

    /// The mascot is gone from the first screens, the profile and the
    /// sign-in sheet. It stays only in Ask DiPo, until an ADR says otherwise.
    func testTheMascotIsRetiredWhereTheLogoIs() throws {
        for path in ["AuthViews.swift", "DiPo/WelcomeHero.swift", "DiPo/HomeCards.swift",
                     "ProfileView.swift", "DiPo/ProfileSignInSheet.swift"] {
            let text = try source(path)
            XCTAssertFalse(text.contains("DiPoMascot"), path)
            XCTAssertFalse(text.contains("DiPoFace("), path)
        }
        XCTAssertTrue(try source("DiPo/ProfileSignInSheet.swift").contains("DiPoAppMark(size: 84)"))
        XCTAssertTrue(try source("ProfileView.swift").contains("ProfileInitial(name:"))
    }

    // MARK: The app icon

    private func icon(_ file: String) throws -> CGImage {
        let url = root.appendingPathComponent("DiPo/Assets.xcassets/AppIcon.appiconset/\(file)")
        return try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage, file)
    }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }

    private func assertColour(_ got: (r: Int, g: Int, b: Int), _ hex: (Int, Int, Int), _ what: String) {
        XCTAssertEqual(Double(got.r), Double(hex.0), accuracy: 6, what)
        XCTAssertEqual(Double(got.g), Double(hex.1), accuracy: 6, what)
        XCTAssertEqual(Double(got.b), Double(hex.2), accuracy: 6, what)
    }

    /// 1024 square and opaque in all three appearances: App Store Connect
    /// refuses an icon with an alpha channel.
    func testTheIconIsOpaqueAndFullSize() throws {
        for file in ["App Icon 1.png", "App Icon.png", "App Icon 2.png"] {
            let image = try icon(file)
            XCTAssertEqual(image.width, 1024, file)
            XCTAssertEqual(image.height, 1024, file)
            XCTAssertTrue([.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo), file)
        }
    }

    /// The emerald monogram on the hero's ground, 72% of the side; the
    /// tinted icon is white on black, for iOS to tint.
    func testTheIconIsTheMonogram() throws {
        // The stem's middle, at 14 + 0.72 x 22 = 29.84% across, half way down.
        let stem = (Int(0.2984 * 1024), 512)
        for file in ["App Icon 1.png", "App Icon.png"] {
            let image = try icon(file)
            assertColour(pixel(image, 8, 8), (0x05, 0x10, 0x0D), "\(file) ground")
            assertColour(pixel(image, stem.0, stem.1), (0x1D, 0xB8, 0x7A), "\(file) stem")
        }
        let tinted = try icon("App Icon 2.png")
        assertColour(pixel(tinted, 8, 8), (0, 0, 0), "tinted ground")
        assertColour(pixel(tinted, stem.0, stem.1), (255, 255, 255), "tinted stem")
    }
}
