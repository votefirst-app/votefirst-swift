#if canImport(SwiftUI)
import SwiftUI
import XCTest
@testable import VoteFirstKit
@testable import VoteFirstUI

/// The theme block the demo project actually serves.
private let served = Data("""
{"dark":{"background":"#26282C","text":"#E9EAEE","text_secondary":"#B5B7BD","accent":"#3871E1",
"card_background":"#212326","border":"#33353B"},
"light":{"background":"#E9EAEE","text":"#000000","text_secondary":"#5F6269","accent":"#3871E1",
"card_background":"#FFFFFF","border":"#DDDFE4"},"font":"'Inter', sans-serif","radius":"8px"}
""".utf8)

final class ThemeTests: XCTestCase {
    private func boardTheme() throws -> BoardTheme {
        try JSONDecoder().decode(BoardTheme.self, from: served)
    }

    func testTheDefaultIsThePlatformCarryingTheProjectsAccent() throws {
        let palette = Palette.resolve(theme: Theme(), board: try boardTheme(), scheme: .dark)

        XCTAssertEqual(palette.accent, Color(hex: "#3871E1"), "the one board colour a phone would also have chosen")
        XCTAssertEqual(palette.background, Palette.fallback.background)
        XCTAssertEqual(palette.card, Palette.fallback.card)
        XCTAssertEqual(palette.cornerRadius, Palette.fallback.cornerRadius)
        XCTAssertTrue(palette.followsSystem, "so a list is left to paint its own surface")
    }

    func testAskingForTheBoardResolvesBothSchemes() throws {
        let board = try boardTheme()
        var theme = Theme()
        theme.appearance = .board

        let dark = Palette.resolve(theme: theme, board: board, scheme: .dark)
        let light = Palette.resolve(theme: theme, board: board, scheme: .light)

        XCTAssertEqual(dark.background, Color(hex: "#26282C"))
        XCTAssertEqual(light.background, Color(hex: "#E9EAEE"))
        XCTAssertEqual(dark.card, Color(hex: "#212326"))
        XCTAssertEqual(light.card, Color(hex: "#FFFFFF"))
        XCTAssertNotEqual(dark.background, light.background)
        XCTAssertEqual(dark.accent, light.accent, "this board uses one accent for both")
        XCTAssertEqual(dark.cornerRadius, 8)
        XCTAssertFalse(dark.followsSystem)
    }

    func testAHostOverrideWins() throws {
        var theme = Theme()
        theme.appearance = .board
        theme.accent = .pink
        theme.cornerRadius = 2

        let palette = Palette.resolve(theme: theme, board: try boardTheme(), scheme: .dark)

        XCTAssertEqual(palette.accent, .pink)
        XCTAssertEqual(palette.cornerRadius, 2)
        XCTAssertEqual(palette.background, Color(hex: "#26282C"), "what was not overridden still comes from the board")
    }

    func testOneOverriddenSurfaceIsEnoughToStopFollowingTheSystem() throws {
        var theme = Theme()
        theme.background = .black

        let palette = Palette.resolve(theme: theme, board: try boardTheme(), scheme: .dark)

        XCTAssertEqual(palette.background, .black)
        XCTAssertFalse(palette.followsSystem, "a list that painted its own would cover it")
    }

    func testABoardWithNoThemeFallsBackToTheSystem() {
        let palette = Palette.resolve(theme: Theme(), board: nil, scheme: .light)
        XCTAssertEqual(palette, .fallback)
    }

    func testAnUnreadableColourDoesNotReplaceAGoodOne() {
        let broken = BoardTheme(
            dark: ThemePalette(background: "not a colour", text: "", textSecondary: "#zzzzzz",
                               accent: "#3871E1", cardBackground: "#212326", border: "#33353B"),
            light: ThemePalette(background: "#FFFFFF", text: "#000000", textSecondary: "#5F6269",
                                accent: "#3871E1", cardBackground: "#FFFFFF", border: "#DDDFE4"),
            font: nil, radius: nil
        )
        var theme = Theme()
        theme.appearance = .board

        let palette = Palette.resolve(theme: theme, board: broken, scheme: .dark)
        XCTAssertEqual(palette.background, Palette.fallback.background)
        XCTAssertEqual(palette.accent, Color(hex: "#3871E1"))
        XCTAssertEqual(palette.cornerRadius, Palette.fallback.cornerRadius)
    }
}

final class HexTests: XCTestCase {
    func testTheShapesTheBoardCanHold() {
        XCTAssertEqual(Color(hex: "#FFF"), Color(hex: "#FFFFFF"))
        XCTAssertEqual(Color(hex: "3871E1"), Color(hex: "#3871E1"))
        XCTAssertEqual(Color(hex: "  #3871E1  "), Color(hex: "#3871E1"))
        XCTAssertNotNil(Color(hex: "#3871E180"))
    }

    func testWhatIsNotAColour() {
        XCTAssertNil(Color(hex: nil))
        XCTAssertNil(Color(hex: ""))
        XCTAssertNil(Color(hex: "#12345"))
        XCTAssertNil(Color(hex: "#GGGGGG"))
        XCTAssertNil(Color(hex: "rebeccapurple"))
    }

    func testTheRadiusIsReadTheWayCSSWritesIt() {
        XCTAssertEqual(CGFloat(pixels: "8px"), 8)
        XCTAssertEqual(CGFloat(pixels: "12.5px"), 12.5)
        XCTAssertEqual(CGFloat(pixels: "0px"), 0)
        XCTAssertNil(CGFloat(pixels: nil))
        XCTAssertNil(CGFloat(pixels: "none"))
    }
}

final class SetupTests: XCTestCase {
    @MainActor
    func testASecretKeyLeavesNoClientAndSaysWhy() {
        // The debug assertion is the point, so the check runs against the client and the recorded error rather than through start.
        XCTAssertThrowsError(try VoteFirstClient(project: "demo", key: "vf_sk_live"))

        VoteFirst.start(project: "demo-product", key: "vf_pk_ok")
        XCTAssertNotNil(VoteFirst.client)
        XCTAssertNil(VoteFirst.setupError)
    }

    @MainActor
    func testOneKeyIsTheWholeOfIt() {
        VoteFirst.start("vf_pk_ok")

        XCTAssertNotNil(VoteFirst.client)
        XCTAssertNil(VoteFirst.setupError)
    }

    func testAnActionBeforeTheKeyArrivesSaysWhichCallIsMissing() {
        let message = VoteFirstError.notStarted.errorDescription ?? ""

        XCTAssertTrue(message.contains("VoteFirst.start"), message)
    }

    @MainActor
    func testConfigurationStartsOutOfTheWay() {
        let config = Configuration()
        XCTAssertNil(config.supportEmail)
        XCTAssertNil(config.termsURL)
    }
}
#endif
