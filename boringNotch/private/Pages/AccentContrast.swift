//
//  AccentContrast.swift
//  boringNotch
//
//  The user's accent as text on a primary page button (PageButtonStyle).
//  The island is black and the accent can be any custom colour, so it is
//  lifted toward white only as far as it takes to reach 6:1 on its own
//  16 % fill over a page tile, the lightest place a button sits: AA's
//  4.5:1 with room for the glass behind the island. System blue is lifted
//  25 % (6.1:1); black, navy or pure blue up to 65 %.
//

import Foundation

enum AccentContrast {
    struct RGB: Equatable {
        var r: Double
        var g: Double
        var b: Double
    }

    static let white = RGB(r: 1, g: 1, b: 1)
    /// `PageTokens.tileFill` (white 3.5 %) over the black island.
    static let tileOverBlack = RGB(r: 0.035, g: 0.035, b: 0.035)
    static let fillOpacity = 0.16
    static let targetRatio = 6.0

    /// The accent, mixed toward white in 5 % steps until it passes.
    static func lifted(_ accent: RGB) -> RGB {
        for step in 0...20 {
            let color = mix(accent, white, Double(step) / 20)
            if ratio(color, buttonFill(color)) >= targetRatio { return color }
        }
        return white
    }

    static let black = RGB(r: 0, g: 0, b: 0)
    /// Text tinted from content (the artwork's colour), on the island.
    static let textTarget = 5.0

    /// A content colour as text on the bare island: mixed toward white in
    /// 5 % steps until it reaches 5:1 on black, AA with room for glass.
    static func liftedForText(_ color: RGB) -> RGB {
        for step in 0...20 {
            let lifted = mix(color, white, Double(step) / 20)
            if ratio(lifted, black) >= textTarget { return lifted }
        }
        return white
    }

    static func buttonFill(_ accent: RGB) -> RGB {
        mix(tileOverBlack, accent, fillOpacity)
    }

    /// WCAG 2.x contrast ratio.
    static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static func luminance(_ c: RGB) -> Double {
        func channel(_ v: Double) -> Double {
            v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
    }

    private static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        RGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
    }
}
