import XCTest
@testable import DiPo

/// Profile and Settings as ChatGPT drew them (ADR-046, fa-mi/dipo-mcp):
/// Profile keeps who you are and what DiPo has for you; Settings, behind the
/// gear, keeps the rest. Nothing that was on Profile went missing on the way.
/// Reads the sources, like MinimalListTests.
@MainActor
final class ProfileSettingsTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func code(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Every row Profile had is still offered, on the page the picture puts
    /// it on.
    func testEveryRowFoundItsPage() throws {
        let profile = try code("ProfileView.swift")
        let settings = try code("DiPo/SettingsView.swift")
        // The email is asked for on both: Profile's row, and Settings'
        // Contact Support when there is none yet.
        XCTAssertTrue(profile.contains("loc(\"profile.email_title\")"))
        let onProfile = ["loc(\"profile.account\")", "profile.account_apple",
                         "loc(\"profile.dipo_id_title\")", "loc(\"plus.wallet\")", "loc(\"profile.websync\")",
                         "loc(\"profile.backtap\")", "loc(\"interest.profile_title\")", "loc(\"cleanup.title\")",
                         "ProfilePlanCard(", "showPaywall = true"]
        let onSettings = ["loc(\"profile.appearance\")", "loc(\"profile.language\")", "loc(\"voice.lang_title\")",
                          "authVM.biometricLabel", "loc(\"notifpref.title\")", "loc(\"backup.export\")",
                          "loc(\"backup.import\")", "loc(\"backup.auto.restore\")", "loc(\"profile.support\")",
                          "loc(\"profile.logout\")", "loc(\"profile.reset_all\")", "loc(\"profile.delete\")"]
        for row in onProfile {
            XCTAssertTrue(profile.contains(row), "\(row) on Profile")
            XCTAssertFalse(settings.contains(row), "\(row) not also on Settings")
        }
        for row in onSettings {
            XCTAssertTrue(settings.contains(row), "\(row) on Settings")
            XCTAssertFalse(profile.contains(row), "\(row) not also on Profile")
        }
    }

    /// The gear opens Settings; the page's own title replaces the bar, as
    /// on Plan.
    func testTheGearOpensSettings() throws {
        let profile = try code("ProfileView.swift")
        XCTAssertTrue(profile.contains("SettingsView(authVM: authVM, signIn: signIn)"))
        XCTAssertTrue(profile.contains("Image(systemName: \"gearshape\")"))
        XCTAssertTrue(profile.contains(".toolbar(.hidden, for: .navigationBar)"))
    }

    /// Settings' title sits in the middle of the bar, as drawn: the editor
    /// role put it on the left on iOS 26.
    func testTheSettingsTitleIsCentred() throws {
        let settings = try code("DiPo/SettingsView.swift")
        let lines = settings.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        XCTAssertFalse(lines.contains { $0.contains(".toolbarRole(.editor)") })
        XCTAssertTrue(settings.contains(".navigationBarTitleDisplayMode(.inline)"))
    }

    /// Settings in the picture's order.
    func testSettingsInThePicturesOrder() throws {
        let settings = try code("DiPo/SettingsView.swift")
        let order = ["preferencesSection\n", "securitySection\n", "notificationsSection\n",
                     "backupSection\n", "supportSection\n", "leaveSection\n"]
        let places = order.compactMap { settings.range(of: $0)?.lowerBound }
        XCTAssertEqual(places.count, order.count)
        XCTAssertEqual(places, places.sorted())
    }

    /// The stand-in for a photo is the name's first letter, not the mascot.
    func testTheAvatarIsTheFirstLetter() throws {
        XCTAssertEqual(ProfileAvatar.initial(of: "rina"), "R")
        XCTAssertEqual(ProfileAvatar.initial(of: "  budi santoso"), "B")
        XCTAssertNil(ProfileAvatar.initial(of: "   "))
        XCTAssertNil(ProfileAvatar.initial(of: ""))
        XCTAssertFalse(try code("DiPo/ProfileHeader.swift").contains("DiPoMascot"))
        XCTAssertFalse(try code("ProfileView.swift").contains("DiPoMascot"))
    }

    /// The colours come from the plan's tint, so Free is green and Royal
    /// gold without a view checking the plan (ADR-045, ADR-046).
    func testTheHeaderTakesThePlansColour() throws {
        let header = try code("DiPo/ProfileHeader.swift")
        XCTAssertTrue(header.contains("@Environment(\\.brandTint)"))
        for frozen in ["Color(hex:", "#1DB87A", "#C9A24D"] {
            XCTAssertFalse(header.contains(frozen), "\(frozen): no colour of its own")
        }
    }

    /// The new words are in both tables.
    func testTheWordsAreInBothLanguages() {
        let keys = ["profile.your_dipo", "profile.account_apple", "profile.account_google",
                    "profile.connected", "profile.upgrade_title", "profile.upgrade_sub",
                    "profile.royal_sub", "profile.edit_name_hint", "settings.preferences",
                    "settings.security", "settings.appearance_sub", "settings.biometric_sub",
                    "backup.export_sub", "backup.import_sub"]
        for language in [LanguageManager.Language.english, .indonesian] {
            LanguageManager.shared.withLanguage(language) {
                for key in keys {
                    XCTAssertNotEqual(loc(key), key, "\(key) in \(language)")
                }
                XCTAssertTrue(loc("settings.biometric_sub").contains("%@"), "\(language)")
            }
        }
        LanguageManager.shared.withLanguage(.indonesian) {
            XCTAssertEqual(loc("profile.upgrade_title"), "Tingkatkan ke Royal")
            XCTAssertEqual(loc("settings.preferences"), "Preferensi")
        }
    }
}
