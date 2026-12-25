import SwiftUI
import UIKit

/// The palette. Paper and ink by day, midnight by night, with verdigris as the only accent.
enum Palette {
    static let paper = dynamic(0xF6F1E6, 0x14161C)
    static let raised = dynamic(0xFCF9F2, 0x1D2029)
    static let sunk = dynamic(0xECE5D6, 0x0E1015)
    static let ink = dynamic(0x22242B, 0xECE7DB)
    static let inkSoft = dynamic(0x5F5C55, 0xA9A599)
    static let rule = dynamic(0xD9D0BD, 0x333844)
    static let accent = dynamic(0x1F6157, 0x86C9BA)
    static let onAccent = dynamic(0xFCF9F2, 0x10231F)
    static let caution = dynamic(0x8A3B22, 0xE59A7F)

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Each shelf is bound in its own cloth and stamped in its own foil.
extension Subject {
    var cloth: Color { Color(hex: clothHex) }
    var foil: Color { Color(hex: foilHex) }

    /// The cloth, lifted enough to read as text or a chart mark on either background.
    var tint: Color {
        let c = tintHex
        return Palette.dynamic(c.0, c.1)
    }

    private var clothHex: UInt32 {
        switch self {
        case .psychology: 0x5B3A4E
        case .business: 0x2C3E50
        case .growth: 0x3F5A3C
        case .finance: 0x1F4D46
        case .communication: 0x9A4A2F
        case .philosophy: 0x26304F
        case .wisdom: 0x7A2E2B
        case .science: 0x16324A
        case .history: 0x6B4B2A
        case .biography: 0x4A4238
        case .strategy: 0x2E2B2F
        case .literature: 0x5A2440
        }
    }

    private var foilHex: UInt32 {
        switch self {
        case .psychology: 0xE9C7C0
        case .business: 0xD8C49A
        case .growth: 0xE3DDB4
        case .finance: 0xDDC98F
        case .communication: 0xF5DDBF
        case .philosophy: 0xE4CF9E
        case .wisdom: 0xF0CF9C
        case .science: 0xB9D9E2
        case .history: 0xF0DDB6
        case .biography: 0xE2D2B4
        case .strategy: 0xD9A98A
        case .literature: 0xEBC3CB
        }
    }

    private var tintHex: (UInt32, UInt32) {
        switch self {
        case .psychology: (0x7A4A68, 0xC99BB6)
        case .business: (0x3B5B7A, 0x9AB8D4)
        case .growth: (0x4B7046, 0x9FC799)
        case .finance: (0x24685D, 0x7CC2B4)
        case .communication: (0xA9502F, 0xE6A285)
        case .philosophy: (0x3E4F86, 0xA5B2E0)
        case .wisdom: (0x96383A, 0xE09A94)
        case .science: (0x23608A, 0x8AC0E0)
        case .history: (0x81592F, 0xD6B183)
        case .biography: (0x6A5E4D, 0xC4B69F)
        case .strategy: (0x5A5560, 0xB7B0BD)
        case .literature: (0x8B3563, 0xDF9ABD)
        }
    }
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 40
    /// Distance from the screen edge to content.
    static let margin: CGFloat = 22
}

enum Motion {
    static let settle = Animation.spring(response: 0.45, dampingFraction: 0.86)
    static let quick = Animation.snappy(duration: 0.25)
    static let slow = Animation.smooth(duration: 0.9)
}

extension Font {
    /// New York, for anything literary: titles, quotations, numerals worth looking at.
    static func literary(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        .system(style, design: .serif, weight: weight)
    }
}

enum Haptics {
    @MainActor static func tap() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    @MainActor static func mark() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7) }
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
