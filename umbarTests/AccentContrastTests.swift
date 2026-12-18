//
//  AccentContrastTests.swift
//  umbarTests
//
//  A primary page button's label is the user's accent; any custom colour
//  must still read at 4.5:1 (AA; the target is 6:1) on the button's own fill over a page tile.
//

import Testing

@Suite("AccentContrast", .timeLimit(.minutes(1)))
struct AccentContrastTests {
    typealias RGB = AccentContrast.RGB

    static let accents: [RGB] = [
        RGB(r: 0, g: 0, b: 0),                       // black custom accent
        RGB(r: 0, g: 0, b: 0.5),                     // navy
        RGB(r: 0, g: 0, b: 1),                       // pure blue
        RGB(r: 0x0A / 255, g: 0x84 / 255, b: 1),     // system blue, dark
        RGB(r: 0.5, g: 0, b: 0.5),                   // purple
        RGB(r: 1, g: 1, b: 0),                       // yellow, already light
    ]

    @Test(arguments: accents)
    func liftedAccentPassesOnItsFill(_ accent: RGB) {
        let text = AccentContrast.lifted(accent)
        #expect(AccentContrast.ratio(text, AccentContrast.buttonFill(text)) >= 4.5)
    }

    /// Şimdi's artist and times take the artwork's colour as text on black.
    @Test(arguments: accents)
    func contentTextPassesOnBlack(_ color: RGB) {
        let text = AccentContrast.liftedForText(color)
        #expect(AccentContrast.ratio(text, AccentContrast.black) >= 4.5)
    }

    @Test func aLightAccentIsLeftAlone() {
        let yellow = RGB(r: 1, g: 1, b: 0)
        #expect(AccentContrast.lifted(yellow) == yellow)
    }
}
