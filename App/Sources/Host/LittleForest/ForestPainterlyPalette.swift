import CoreGraphics
import SwiftUI

// MARK: - Time of Day & Painterly Color Tokens (Ghibli Gouache Palette)

enum ForestTimeOfDay: String, CaseIterable, Hashable, Sendable {
    case morning
    case day
    case sunset
    case night

    static func resolve(_ preference: ForestSkyAtmosphere) -> ForestTimeOfDay {
        switch preference {
        case .morning: return .morning
        case .day: return .day
        case .sunset: return .sunset
        case .night: return .night
        case .auto:
            let hour = Calendar.current.component(.hour, from: Date())
            switch hour {
            case 6..<9: return .morning
            case 9..<17: return .day
            case 17..<19: return .sunset
            default: return .night
            }
        }
    }

    var isLanternLit: Bool { self == .sunset || self == .night }
}

struct ForestRGBA: Sendable, Hashable {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
    let a: CGFloat

    init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(hex: UInt32, alpha: CGFloat = 1.0) {
        self.r = CGFloat((hex >> 16) & 0xFF) / 255.0
        self.g = CGFloat((hex >> 8) & 0xFF) / 255.0
        self.b = CGFloat(hex & 0xFF) / 255.0
        self.a = alpha
    }

    var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
    }

    func withAlpha(_ alpha: CGFloat) -> ForestRGBA {
        ForestRGBA(r: r, g: g, b: b, a: alpha)
    }

    func blended(with other: ForestRGBA, factor t: CGFloat) -> ForestRGBA {
        let clamped = max(0, min(1, t))
        return ForestRGBA(
            r: r + (other.r - r) * clamped,
            g: g + (other.g - g) * clamped,
            b: b + (other.b - b) * clamped,
            a: a + (other.a - a) * clamped
        )
    }
}

struct ForestPainterlyPalette: Sendable {
    let timeOfDay: ForestTimeOfDay

    // Sky 4-stop gradient (top -> horizon)
    let skyStops: [(CGFloat, ForestRGBA)]
    let sunOuterGlow: [(CGFloat, ForestRGBA)]
    let sunInnerGlow: [(CGFloat, ForestRGBA)]
    let sunDisc: ForestRGBA

    // Cloud gouache gradient + wispy streaks
    let cloudHighlight: ForestRGBA
    let cloudGradient: [(CGFloat, ForestRGBA)]
    let cloudWisps: [ForestRGBA]
    let cloudAlphaScale: CGFloat

    // 3 atmospheric perspective mountain layers (top -> hazy bottom)
    let farMountain: (ForestRGBA, ForestRGBA)
    let midMountain: (ForestRGBA, ForestRGBA)
    let nearMountain: (ForestRGBA, ForestRGBA)
    let farWoodTones: [ForestRGBA]
    let midHillTones: (ForestRGBA, ForestRGBA)
    let midWoodTones: [ForestRGBA]
    let cottageWall: ForestRGBA
    let cottageRoof: ForestRGBA
    let mistTint: ForestRGBA

    // Meadow 5-stop sunlit grass gradient + painterly brushwork + grass blades + wildflowers
    let meadowGradient: [(CGFloat, ForestRGBA)]
    let meadowBrushStrokes: [ForestRGBA]
    let meadowGrassBlades: [ForestRGBA]
    let foregroundGrassBlades: [ForestRGBA]
    let wildflowerPetals: [ForestRGBA]
    let wildflowerStem: ForestRGBA
    let wildflowerLeaf: ForestRGBA
    let wildflowerCenter: ForestRGBA
    let wildflowerCenterWarm: ForestRGBA

    // Courtyard architectural surfaces (softened to harmonize with gouache meadow)
    let fenceRail: ForestRGBA
    let fencePostFill: ForestRGBA
    let fencePostStroke: ForestRGBA
    let plazaOuterFill: ForestRGBA
    let plazaOuterStroke: ForestRGBA
    let plazaFlagA: ForestRGBA
    let plazaFlagB: ForestRGBA
    let plazaFlagStroke: ForestRGBA
    let plazaInnerFill: ForestRGBA
    let plazaInnerStroke: ForestRGBA
    let plazaHalo: ForestRGBA
    let stoneShadow: ForestRGBA
    let stoneFill: ForestRGBA
    let stoneStroke: ForestRGBA
    let emptyBedFill: ForestRGBA
    let emptyBedStroke: ForestRGBA
    let emptyBedPebble: ForestRGBA
    let pondRimFill: ForestRGBA
    let pondRimStroke: ForestRGBA
    let pondPebble: ForestRGBA
    let pondWaterTop: ForestRGBA
    let pondWaterBot: ForestRGBA
    let streamBankFill: ForestRGBA
    let streamWaterTop: ForestRGBA
    let streamWaterBot: ForestRGBA
    let streamHighlight: ForestRGBA
    let bridgeWoodTop: ForestRGBA
    let bridgeWoodSide: ForestRGBA
    let bridgeStroke: ForestRGBA
    let groundShadow: ForestRGBA
    let dappledShadowTint: ForestRGBA
    let dappledShadowAlpha: CGFloat
    let birdStroke: ForestRGBA
    let pollenTint: ForestRGBA
    let seedTextColor: ForestRGBA
    let minimapFill: ForestRGBA
    let minimapStroke: ForestRGBA
    let minimapZoneColors: [ForestRGBA]
    let minimapPrimaryTree: ForestRGBA
    let minimapSecondaryTree: ForestRGBA

    static func forTimeOfDay(_ tod: ForestTimeOfDay) -> ForestPainterlyPalette {
        switch tod {
        case .day:
            return ForestPainterlyPalette(
                timeOfDay: .day,
                skyStops: [
                    (0.00, ForestRGBA(hex: 0x479CD6)),
                    (0.32, ForestRGBA(hex: 0x7DC6EB)),
                    (0.70, ForestRGBA(hex: 0xBAE7F1)),
                    (1.00, ForestRGBA(hex: 0xFFF8D9)),
                ],
                sunOuterGlow: [
                    (0.00, ForestRGBA(hex: 0xFFFDDB, alpha: 0.78)),
                    (0.42, ForestRGBA(hex: 0xFFF9CD, alpha: 0.28)),
                    (1.00, ForestRGBA(hex: 0xFFEFBE, alpha: 0.00)),
                ],
                sunInnerGlow: [
                    (0.00, ForestRGBA(hex: 0xFFFFEE, alpha: 0.96)),
                    (0.26, ForestRGBA(hex: 0xFFFFE6, alpha: 0.78)),
                    (0.58, ForestRGBA(hex: 0xFFFEE5, alpha: 0.24)),
                    (1.00, ForestRGBA(hex: 0xFFEFBE, alpha: 0.00)),
                ],
                sunDisc: ForestRGBA(hex: 0xFFFFEE),
                cloudHighlight: ForestRGBA(hex: 0xFFFEF0),
                cloudGradient: [
                    (0.00, ForestRGBA(hex: 0xFFFFF4)),
                    (0.48, ForestRGBA(hex: 0xFFFDF0)),
                    (0.85, ForestRGBA(hex: 0xE5F3EE)),
                    (1.00, ForestRGBA(hex: 0xD0E8ED)),
                ],
                cloudWisps: [
                    ForestRGBA(hex: 0xFFFEF6, alpha: 0.67),
                    ForestRGBA(hex: 0xFFFEF6, alpha: 0.70),
                    ForestRGBA(hex: 0xFFF9E7, alpha: 0.61),
                    ForestRGBA(hex: 0xECF5F2, alpha: 0.64),
                ],
                cloudAlphaScale: 0.94,
                farMountain: (ForestRGBA(hex: 0x8CBFD4), ForestRGBA(hex: 0xE3EEE2)),
                midMountain: (ForestRGBA(hex: 0x70AEBC), ForestRGBA(hex: 0xD3E8D4)),
                nearMountain: (ForestRGBA(hex: 0x53969D), ForestRGBA(hex: 0xC4DEAB)),
                farWoodTones: [
                    ForestRGBA(hex: 0x76AE95), ForestRGBA(hex: 0x80B493),
                    ForestRGBA(hex: 0x90BD8D), ForestRGBA(hex: 0x6EA693),
                ],
                midHillTones: (ForestRGBA(hex: 0xC4D973), ForestRGBA(hex: 0xA3C965)),
                midWoodTones: [
                    ForestRGBA(hex: 0x498966), ForestRGBA(hex: 0x5A985F),
                    ForestRGBA(hex: 0x72AE61), ForestRGBA(hex: 0x93BF60),
                ],
                cottageWall: ForestRGBA(hex: 0xFFFBF2, alpha: 0.90),
                cottageRoof: ForestRGBA(hex: 0xDF7A66, alpha: 0.84),
                mistTint: ForestRGBA(hex: 0xFFFCEB, alpha: 0.34),
                meadowGradient: [
                    (0.00, ForestRGBA(hex: 0xCEDF66)),
                    (0.18, ForestRGBA(hex: 0xB3D34E)),
                    (0.50, ForestRGBA(hex: 0x8AB941)),
                    (0.79, ForestRGBA(hex: 0x609937)),
                    (1.00, ForestRGBA(hex: 0x357035)),
                ],
                meadowBrushStrokes: [
                    ForestRGBA(hex: 0xF6EE6C, alpha: 0.16),
                    ForestRGBA(hex: 0xEEF376, alpha: 0.20),
                    ForestRGBA(hex: 0x5C9137, alpha: 0.15),
                    ForestRGBA(hex: 0x427933, alpha: 0.14),
                    ForestRGBA(hex: 0x447722, alpha: 0.12),
                ],
                meadowGrassBlades: [
                    ForestRGBA(hex: 0x416C25, alpha: 0.52),
                    ForestRGBA(hex: 0x518627, alpha: 0.50),
                    ForestRGBA(hex: 0xEEF773, alpha: 0.55),
                    ForestRGBA(hex: 0xCBDC47, alpha: 0.70),
                    ForestRGBA(hex: 0x8CB832, alpha: 0.54),
                    ForestRGBA(hex: 0xF9EE81, alpha: 0.50),
                    ForestRGBA(hex: 0x285D29, alpha: 0.32),
                ],
                foregroundGrassBlades: [
                    ForestRGBA(hex: 0x2C662C, alpha: 0.90),
                    ForestRGBA(hex: 0x467C29, alpha: 0.90),
                    ForestRGBA(hex: 0x5B8C28, alpha: 0.88),
                    ForestRGBA(hex: 0x94AE2A, alpha: 0.86),
                    ForestRGBA(hex: 0x9CBA3E, alpha: 0.86),
                    ForestRGBA(hex: 0x284F2B, alpha: 0.88),
                    ForestRGBA(hex: 0x709F30, alpha: 0.88),
                ],
                wildflowerPetals: [
                    ForestRGBA(hex: 0xFFFDE3), ForestRGBA(hex: 0xFFFFFF),
                    ForestRGBA(hex: 0xFFF8DF), ForestRGBA(hex: 0xFFCF39),
                    ForestRGBA(hex: 0xFFDB42), ForestRGBA(hex: 0xFFFADC),
                    ForestRGBA(hex: 0xFFAC68),
                ],
                wildflowerStem: ForestRGBA(hex: 0x50782E),
                wildflowerLeaf: ForestRGBA(hex: 0x83AD32),
                wildflowerCenter: ForestRGBA(hex: 0xEFAC20),
                wildflowerCenterWarm: ForestRGBA(hex: 0xDF821C),
                fenceRail: ForestRGBA(hex: 0xFDF9EF, alpha: 0.92),
                fencePostFill: ForestRGBA(hex: 0xFFFCF4, alpha: 0.94),
                fencePostStroke: ForestRGBA(hex: 0xC6BCAA, alpha: 0.55),
                plazaOuterFill: ForestRGBA(hex: 0xF5EFE0, alpha: 0.86),
                plazaOuterStroke: ForestRGBA(hex: 0xD2C7B0, alpha: 0.45),
                plazaFlagA: ForestRGBA(hex: 0xFCF8EE, alpha: 0.92),
                plazaFlagB: ForestRGBA(hex: 0xF4EEE0, alpha: 0.88),
                plazaFlagStroke: ForestRGBA(hex: 0xCFC4AE, alpha: 0.42),
                plazaInnerFill: ForestRGBA(hex: 0xFFFDF5, alpha: 0.90),
                plazaInnerStroke: ForestRGBA(hex: 0xDDD3BE, alpha: 0.45),
                plazaHalo: ForestRGBA(hex: 0xFFFBE0, alpha: 0.46),
                stoneShadow: ForestRGBA(hex: 0x2B5E2E, alpha: 0.16),
                stoneFill: ForestRGBA(hex: 0xFCF8EC, alpha: 0.93),
                stoneStroke: ForestRGBA(hex: 0xCFC5B1, alpha: 0.48),
                emptyBedFill: ForestRGBA(hex: 0xDCEB9A, alpha: 0.34),
                emptyBedStroke: ForestRGBA(hex: 0x52883A, alpha: 0.42),
                emptyBedPebble: ForestRGBA(hex: 0xFAF6EB, alpha: 0.84),
                pondRimFill: ForestRGBA(hex: 0xF4EFE0, alpha: 0.90),
                pondRimStroke: ForestRGBA(hex: 0xC9BFA9, alpha: 0.48),
                pondPebble: ForestRGBA(hex: 0xE7E1D2, alpha: 0.92),
                pondWaterTop: ForestRGBA(hex: 0x6AD4E6),
                pondWaterBot: ForestRGBA(hex: 0x389DB8),
                streamBankFill: ForestRGBA(hex: 0xEFE7CE, alpha: 0.62),
                streamWaterTop: ForestRGBA(hex: 0x8CE2F2, alpha: 0.88),
                streamWaterBot: ForestRGBA(hex: 0x45A8C7, alpha: 0.92),
                streamHighlight: ForestRGBA(hex: 0xFFFFF2, alpha: 0.62),
                bridgeWoodTop: ForestRGBA(hex: 0xE8C796),
                bridgeWoodSide: ForestRGBA(hex: 0xBE915B),
                bridgeStroke: ForestRGBA(hex: 0x8D673D, alpha: 0.55),
                groundShadow: ForestRGBA(hex: 0x1A5236, alpha: 0.17),
                dappledShadowTint: ForestRGBA(hex: 0x185339),
                dappledShadowAlpha: 0.42,
                birdStroke: ForestRGBA(hex: 0x30586E, alpha: 0.86),
                pollenTint: ForestRGBA(hex: 0xFFFFC9),
                seedTextColor: ForestRGBA(hex: 0x1E5132),
                minimapFill: ForestRGBA(hex: 0xFFFEF8, alpha: 0.88),
                minimapStroke: ForestRGBA(hex: 0x6EA485, alpha: 0.52),
                minimapZoneColors: [
                    ForestRGBA(hex: 0x82CEEB, alpha: 0.28),
                    ForestRGBA(hex: 0xF5ECDA, alpha: 0.58),
                    ForestRGBA(hex: 0x9CD669, alpha: 0.40),
                    ForestRGBA(hex: 0xD6EA7A, alpha: 0.46),
                    ForestRGBA(hex: 0xF5B5B8, alpha: 0.44),
                ],
                minimapPrimaryTree: ForestRGBA(hex: 0xDE6289),
                minimapSecondaryTree: ForestRGBA(hex: 0x278556)
            )

        case .morning:
            return ForestPainterlyPalette(
                timeOfDay: .morning,
                skyStops: [
                    (0.00, ForestRGBA(hex: 0x6EAEE0)),
                    (0.32, ForestRGBA(hex: 0xA8DAF0)),
                    (0.70, ForestRGBA(hex: 0xDDF1EE)),
                    (1.00, ForestRGBA(hex: 0xFFEFD2)),
                ],
                sunOuterGlow: [
                    (0.00, ForestRGBA(hex: 0xFFF3D4, alpha: 0.82)),
                    (0.42, ForestRGBA(hex: 0xFFE5BA, alpha: 0.30)),
                    (1.00, ForestRGBA(hex: 0xFFE4B5, alpha: 0.00)),
                ],
                sunInnerGlow: [
                    (0.00, ForestRGBA(hex: 0xFFFDF0, alpha: 0.96)),
                    (0.28, ForestRGBA(hex: 0xFFF5D8, alpha: 0.78)),
                    (0.60, ForestRGBA(hex: 0xFFEBC2, alpha: 0.24)),
                    (1.00, ForestRGBA(hex: 0xFFE4B5, alpha: 0.00)),
                ],
                sunDisc: ForestRGBA(hex: 0xFFFDF2),
                cloudHighlight: ForestRGBA(hex: 0xFFFAF2),
                cloudGradient: [
                    (0.00, ForestRGBA(hex: 0xFFFEF8)),
                    (0.48, ForestRGBA(hex: 0xFFF5EB)),
                    (0.85, ForestRGBA(hex: 0xE8E6F0)),
                    (1.00, ForestRGBA(hex: 0xD4DEEB)),
                ],
                cloudWisps: [
                    ForestRGBA(hex: 0xFFFDF6, alpha: 0.68),
                    ForestRGBA(hex: 0xFFF2E2, alpha: 0.62),
                    ForestRGBA(hex: 0xEEF3F7, alpha: 0.62),
                ],
                cloudAlphaScale: 0.92,
                farMountain: (ForestRGBA(hex: 0x96BFD6), ForestRGBA(hex: 0xE8F0E8)),
                midMountain: (ForestRGBA(hex: 0x7AB0BE), ForestRGBA(hex: 0xD8EBD9)),
                nearMountain: (ForestRGBA(hex: 0x5E9E9E), ForestRGBA(hex: 0xCCE2B5)),
                farWoodTones: [
                    ForestRGBA(hex: 0x82B7A0), ForestRGBA(hex: 0x8DBC9D),
                    ForestRGBA(hex: 0x9BC497), ForestRGBA(hex: 0x78AE9E),
                ],
                midHillTones: (ForestRGBA(hex: 0xCFE082), ForestRGBA(hex: 0xB0D274)),
                midWoodTones: [
                    ForestRGBA(hex: 0x559472), ForestRGBA(hex: 0x67A36B),
                    ForestRGBA(hex: 0x7FB86E), ForestRGBA(hex: 0xA0C86D),
                ],
                cottageWall: ForestRGBA(hex: 0xFFF8EE, alpha: 0.90),
                cottageRoof: ForestRGBA(hex: 0xE28470, alpha: 0.84),
                mistTint: ForestRGBA(hex: 0xFFF6E4, alpha: 0.42),
                meadowGradient: [
                    (0.00, ForestRGBA(hex: 0xD8E47A)),
                    (0.18, ForestRGBA(hex: 0xBDD864)),
                    (0.50, ForestRGBA(hex: 0x94C052)),
                    (0.79, ForestRGBA(hex: 0x699E44)),
                    (1.00, ForestRGBA(hex: 0x3F763E)),
                ],
                meadowBrushStrokes: [
                    ForestRGBA(hex: 0xFFF3A8, alpha: 0.17),
                    ForestRGBA(hex: 0xF3F68A, alpha: 0.19),
                    ForestRGBA(hex: 0x669A48, alpha: 0.15),
                    ForestRGBA(hex: 0x4D8542, alpha: 0.14),
                ],
                meadowGrassBlades: [
                    ForestRGBA(hex: 0x4D7A33, alpha: 0.50),
                    ForestRGBA(hex: 0x5E9435, alpha: 0.48),
                    ForestRGBA(hex: 0xF4FA88, alpha: 0.56),
                    ForestRGBA(hex: 0xD5E25A, alpha: 0.68),
                    ForestRGBA(hex: 0x98C446, alpha: 0.54),
                    ForestRGBA(hex: 0xFFF49C, alpha: 0.52),
                ],
                foregroundGrassBlades: [
                    ForestRGBA(hex: 0x387038, alpha: 0.88),
                    ForestRGBA(hex: 0x548836, alpha: 0.88),
                    ForestRGBA(hex: 0x6B9A38, alpha: 0.86),
                    ForestRGBA(hex: 0xA0B83C, alpha: 0.86),
                    ForestRGBA(hex: 0xACC752, alpha: 0.85),
                ],
                wildflowerPetals: [
                    ForestRGBA(hex: 0xFFFDF0), ForestRGBA(hex: 0xFFFFFF),
                    ForestRGBA(hex: 0xFFEAF0), ForestRGBA(hex: 0xFFD958),
                    ForestRGBA(hex: 0xFFE678), ForestRGBA(hex: 0xFFB880),
                ],
                wildflowerStem: ForestRGBA(hex: 0x5A843B),
                wildflowerLeaf: ForestRGBA(hex: 0x8EB844),
                wildflowerCenter: ForestRGBA(hex: 0xF2B530),
                wildflowerCenterWarm: ForestRGBA(hex: 0xE28C2B),
                fenceRail: ForestRGBA(hex: 0xFFFBF2, alpha: 0.92),
                fencePostFill: ForestRGBA(hex: 0xFFFDF6, alpha: 0.94),
                fencePostStroke: ForestRGBA(hex: 0xCFC2AE, alpha: 0.52),
                plazaOuterFill: ForestRGBA(hex: 0xF8F1E3, alpha: 0.86),
                plazaOuterStroke: ForestRGBA(hex: 0xD8CBB6, alpha: 0.44),
                plazaFlagA: ForestRGBA(hex: 0xFFFBF2, alpha: 0.92),
                plazaFlagB: ForestRGBA(hex: 0xF7F0E2, alpha: 0.88),
                plazaFlagStroke: ForestRGBA(hex: 0xD5C9B4, alpha: 0.42),
                plazaInnerFill: ForestRGBA(hex: 0xFFFDF7, alpha: 0.90),
                plazaInnerStroke: ForestRGBA(hex: 0xE2D7C4, alpha: 0.44),
                plazaHalo: ForestRGBA(hex: 0xFFF6D6, alpha: 0.50),
                stoneShadow: ForestRGBA(hex: 0x35693B, alpha: 0.14),
                stoneFill: ForestRGBA(hex: 0xFFFBF0, alpha: 0.93),
                stoneStroke: ForestRGBA(hex: 0xD6CAB6, alpha: 0.46),
                emptyBedFill: ForestRGBA(hex: 0xE2F0A8, alpha: 0.36),
                emptyBedStroke: ForestRGBA(hex: 0x629648, alpha: 0.42),
                emptyBedPebble: ForestRGBA(hex: 0xFCF8EE, alpha: 0.85),
                pondRimFill: ForestRGBA(hex: 0xF7F1E3, alpha: 0.90),
                pondRimStroke: ForestRGBA(hex: 0xCFC4AE, alpha: 0.46),
                pondPebble: ForestRGBA(hex: 0xECE5D6, alpha: 0.92),
                pondWaterTop: ForestRGBA(hex: 0x7EDBE8),
                pondWaterBot: ForestRGBA(hex: 0x4CA9C2),
                streamBankFill: ForestRGBA(hex: 0xF5ECD4, alpha: 0.62),
                streamWaterTop: ForestRGBA(hex: 0x9EEAF4, alpha: 0.88),
                streamWaterBot: ForestRGBA(hex: 0x58B5D0, alpha: 0.92),
                streamHighlight: ForestRGBA(hex: 0xFFFFF5, alpha: 0.66),
                bridgeWoodTop: ForestRGBA(hex: 0xEED0A2),
                bridgeWoodSide: ForestRGBA(hex: 0xC69A66),
                bridgeStroke: ForestRGBA(hex: 0x967046, alpha: 0.52),
                groundShadow: ForestRGBA(hex: 0x225C42, alpha: 0.15),
                dappledShadowTint: ForestRGBA(hex: 0x225C42),
                dappledShadowAlpha: 0.36,
                birdStroke: ForestRGBA(hex: 0x42697E, alpha: 0.82),
                pollenTint: ForestRGBA(hex: 0xFFF6C2),
                seedTextColor: ForestRGBA(hex: 0x235638),
                minimapFill: ForestRGBA(hex: 0xFFFEF8, alpha: 0.88),
                minimapStroke: ForestRGBA(hex: 0x78AB8E, alpha: 0.52),
                minimapZoneColors: [
                    ForestRGBA(hex: 0x94D6EE, alpha: 0.28),
                    ForestRGBA(hex: 0xF8EFDC, alpha: 0.58),
                    ForestRGBA(hex: 0xACDC7A, alpha: 0.40),
                    ForestRGBA(hex: 0xE2EE8C, alpha: 0.46),
                    ForestRGBA(hex: 0xF7C2C4, alpha: 0.44),
                ],
                minimapPrimaryTree: ForestRGBA(hex: 0xE26A90),
                minimapSecondaryTree: ForestRGBA(hex: 0x2E8D5E)
            )

        case .sunset:
            return ForestPainterlyPalette(
                timeOfDay: .sunset,
                skyStops: [
                    (0.00, ForestRGBA(hex: 0x4C6FA8)),
                    (0.34, ForestRGBA(hex: 0xB68496)),
                    (0.70, ForestRGBA(hex: 0xF5A87A)),
                    (1.00, ForestRGBA(hex: 0xFFE4A8)),
                ],
                sunOuterGlow: [
                    (0.00, ForestRGBA(hex: 0xFFD48A, alpha: 0.84)),
                    (0.45, ForestRGBA(hex: 0xFFA96E, alpha: 0.34)),
                    (1.00, ForestRGBA(hex: 0xFF945E, alpha: 0.00)),
                ],
                sunInnerGlow: [
                    (0.00, ForestRGBA(hex: 0xFFF7DC, alpha: 0.96)),
                    (0.30, ForestRGBA(hex: 0xFFDC9C, alpha: 0.80)),
                    (0.62, ForestRGBA(hex: 0xFFB774, alpha: 0.28)),
                    (1.00, ForestRGBA(hex: 0xFF945E, alpha: 0.00)),
                ],
                sunDisc: ForestRGBA(hex: 0xFFF5D4),
                cloudHighlight: ForestRGBA(hex: 0xFFF2DC),
                cloudGradient: [
                    (0.00, ForestRGBA(hex: 0xFFF4DF)),
                    (0.46, ForestRGBA(hex: 0xFFD7B5)),
                    (0.84, ForestRGBA(hex: 0xE6A498)),
                    (1.00, ForestRGBA(hex: 0xB67F8C)),
                ],
                cloudWisps: [
                    ForestRGBA(hex: 0xFFECD0, alpha: 0.66),
                    ForestRGBA(hex: 0xFFD4B2, alpha: 0.62),
                    ForestRGBA(hex: 0xEBA89B, alpha: 0.56),
                ],
                cloudAlphaScale: 0.90,
                farMountain: (ForestRGBA(hex: 0x7C86A8), ForestRGBA(hex: 0xE8CCB8)),
                midMountain: (ForestRGBA(hex: 0x6F8096), ForestRGBA(hex: 0xD8BD9C)),
                nearMountain: (ForestRGBA(hex: 0x5E7F76), ForestRGBA(hex: 0xBDBE86)),
                farWoodTones: [
                    ForestRGBA(hex: 0x7B8D76), ForestRGBA(hex: 0x8A9874),
                    ForestRGBA(hex: 0x99A472), ForestRGBA(hex: 0x6E8376),
                ],
                midHillTones: (ForestRGBA(hex: 0xC6BC64), ForestRGBA(hex: 0x9CA752)),
                midWoodTones: [
                    ForestRGBA(hex: 0x4E7752), ForestRGBA(hex: 0x60864B),
                    ForestRGBA(hex: 0x78984C), ForestRGBA(hex: 0x98A94E),
                ],
                cottageWall: ForestRGBA(hex: 0xFFECD8, alpha: 0.90),
                cottageRoof: ForestRGBA(hex: 0xC96452, alpha: 0.86),
                mistTint: ForestRGBA(hex: 0xFFDFB2, alpha: 0.34),
                meadowGradient: [
                    (0.00, ForestRGBA(hex: 0xD6C864)),
                    (0.18, ForestRGBA(hex: 0xB8B64C)),
                    (0.50, ForestRGBA(hex: 0x8EA03E)),
                    (0.79, ForestRGBA(hex: 0x648436)),
                    (1.00, ForestRGBA(hex: 0x3B6032)),
                ],
                meadowBrushStrokes: [
                    ForestRGBA(hex: 0xFFD878, alpha: 0.17),
                    ForestRGBA(hex: 0xF5D972, alpha: 0.18),
                    ForestRGBA(hex: 0x6A7E32, alpha: 0.16),
                    ForestRGBA(hex: 0x4A6B2E, alpha: 0.15),
                ],
                meadowGrassBlades: [
                    ForestRGBA(hex: 0x4B6224, alpha: 0.54),
                    ForestRGBA(hex: 0x5E7A26, alpha: 0.52),
                    ForestRGBA(hex: 0xF6DC78, alpha: 0.56),
                    ForestRGBA(hex: 0xCFC24C, alpha: 0.68),
                    ForestRGBA(hex: 0x93A334, alpha: 0.54),
                    ForestRGBA(hex: 0xFFE394, alpha: 0.48),
                ],
                foregroundGrassBlades: [
                    ForestRGBA(hex: 0x34542A, alpha: 0.90),
                    ForestRGBA(hex: 0x4E6C28, alpha: 0.88),
                    ForestRGBA(hex: 0x667C2A, alpha: 0.88),
                    ForestRGBA(hex: 0x9A9A32, alpha: 0.85),
                    ForestRGBA(hex: 0xA8AA42, alpha: 0.85),
                ],
                wildflowerPetals: [
                    ForestRGBA(hex: 0xFFF2D6), ForestRGBA(hex: 0xFFF6E4),
                    ForestRGBA(hex: 0xFFD472), ForestRGBA(hex: 0xFFBC58),
                    ForestRGBA(hex: 0xFFA46A), ForestRGBA(hex: 0xFFE4A2),
                ],
                wildflowerStem: ForestRGBA(hex: 0x566E2B),
                wildflowerLeaf: ForestRGBA(hex: 0x829A32),
                wildflowerCenter: ForestRGBA(hex: 0xE89B22),
                wildflowerCenterWarm: ForestRGBA(hex: 0xD26E1A),
                fenceRail: ForestRGBA(hex: 0xFCEFD9, alpha: 0.92),
                fencePostFill: ForestRGBA(hex: 0xFFF5E6, alpha: 0.94),
                fencePostStroke: ForestRGBA(hex: 0xCCAFA0, alpha: 0.54),
                plazaOuterFill: ForestRGBA(hex: 0xF5E5CE, alpha: 0.86),
                plazaOuterStroke: ForestRGBA(hex: 0xD2B99C, alpha: 0.46),
                plazaFlagA: ForestRGBA(hex: 0xFDF0DE, alpha: 0.92),
                plazaFlagB: ForestRGBA(hex: 0xF5E4CC, alpha: 0.88),
                plazaFlagStroke: ForestRGBA(hex: 0xD2B89A, alpha: 0.44),
                plazaInnerFill: ForestRGBA(hex: 0xFFF5E6, alpha: 0.90),
                plazaInnerStroke: ForestRGBA(hex: 0xDEC6A8, alpha: 0.46),
                plazaHalo: ForestRGBA(hex: 0xFFE4A2, alpha: 0.52),
                stoneShadow: ForestRGBA(hex: 0x38522A, alpha: 0.18),
                stoneFill: ForestRGBA(hex: 0xFDF0DC, alpha: 0.93),
                stoneStroke: ForestRGBA(hex: 0xD2B99C, alpha: 0.48),
                emptyBedFill: ForestRGBA(hex: 0xEBE09A, alpha: 0.34),
                emptyBedStroke: ForestRGBA(hex: 0x708A3C, alpha: 0.45),
                emptyBedPebble: ForestRGBA(hex: 0xFCEFD8, alpha: 0.86),
                pondRimFill: ForestRGBA(hex: 0xF5E6CE, alpha: 0.90),
                pondRimStroke: ForestRGBA(hex: 0xCEB69A, alpha: 0.48),
                pondPebble: ForestRGBA(hex: 0xEADBC4, alpha: 0.92),
                pondWaterTop: ForestRGBA(hex: 0x7CC0D6),
                pondWaterBot: ForestRGBA(hex: 0x4A8EB0),
                streamBankFill: ForestRGBA(hex: 0xF0DFC0, alpha: 0.62),
                streamWaterTop: ForestRGBA(hex: 0x9CD0DE, alpha: 0.88),
                streamWaterBot: ForestRGBA(hex: 0x5696B6, alpha: 0.92),
                streamHighlight: ForestRGBA(hex: 0xFFEAC2, alpha: 0.65),
                bridgeWoodTop: ForestRGBA(hex: 0xE6BA86),
                bridgeWoodSide: ForestRGBA(hex: 0xB8824D),
                bridgeStroke: ForestRGBA(hex: 0x8A5C32, alpha: 0.56),
                groundShadow: ForestRGBA(hex: 0x264932, alpha: 0.18),
                dappledShadowTint: ForestRGBA(hex: 0x264932),
                dappledShadowAlpha: 0.44,
                birdStroke: ForestRGBA(hex: 0x524658, alpha: 0.84),
                pollenTint: ForestRGBA(hex: 0xFFE49E),
                seedTextColor: ForestRGBA(hex: 0x2D5230),
                minimapFill: ForestRGBA(hex: 0xFFFBF2, alpha: 0.88),
                minimapStroke: ForestRGBA(hex: 0xBD9D80, alpha: 0.52),
                minimapZoneColors: [
                    ForestRGBA(hex: 0x92BEDB, alpha: 0.28),
                    ForestRGBA(hex: 0xF8E7CD, alpha: 0.58),
                    ForestRGBA(hex: 0xA8C672, alpha: 0.42),
                    ForestRGBA(hex: 0xDBD278, alpha: 0.46),
                    ForestRGBA(hex: 0xEAA39B, alpha: 0.46),
                ],
                minimapPrimaryTree: ForestRGBA(hex: 0xE06288),
                minimapSecondaryTree: ForestRGBA(hex: 0x2E7D4E)
            )

        case .night:
            return ForestPainterlyPalette(
                timeOfDay: .night,
                skyStops: [
                    (0.00, ForestRGBA(hex: 0x0F1C38)),
                    (0.35, ForestRGBA(hex: 0x193058)),
                    (0.72, ForestRGBA(hex: 0x264975)),
                    (1.00, ForestRGBA(hex: 0x376186)),
                ],
                sunOuterGlow: [
                    (0.00, ForestRGBA(hex: 0xDCEBFF, alpha: 0.34)),
                    (0.45, ForestRGBA(hex: 0xA9CEFA, alpha: 0.14)),
                    (1.00, ForestRGBA(hex: 0x7BAEEB, alpha: 0.00)),
                ],
                sunInnerGlow: [
                    (0.00, ForestRGBA(hex: 0xFFFBE0, alpha: 0.48)),
                    (0.45, ForestRGBA(hex: 0xD8E8FF, alpha: 0.18)),
                    (1.00, ForestRGBA(hex: 0x92BBE8, alpha: 0.00)),
                ],
                sunDisc: ForestRGBA(hex: 0xFFF9D8),
                cloudHighlight: ForestRGBA(hex: 0xA4C4E6, alpha: 0.45),
                cloudGradient: [
                    (0.00, ForestRGBA(hex: 0x8CB0D8, alpha: 0.42)),
                    (0.50, ForestRGBA(hex: 0x6A90BC, alpha: 0.36)),
                    (1.00, ForestRGBA(hex: 0x45658F, alpha: 0.28)),
                ],
                cloudWisps: [
                    ForestRGBA(hex: 0x9BBCE0, alpha: 0.25),
                    ForestRGBA(hex: 0x749AC6, alpha: 0.22),
                ],
                cloudAlphaScale: 0.46,
                farMountain: (ForestRGBA(hex: 0x1E3754), ForestRGBA(hex: 0x2B4D6B)),
                midMountain: (ForestRGBA(hex: 0x1C3E52), ForestRGBA(hex: 0x2A5A63)),
                nearMountain: (ForestRGBA(hex: 0x1B464A), ForestRGBA(hex: 0x2B6157)),
                farWoodTones: [
                    ForestRGBA(hex: 0x1E4B4E), ForestRGBA(hex: 0x245654),
                    ForestRGBA(hex: 0x2A6058), ForestRGBA(hex: 0x1A4249),
                ],
                midHillTones: (ForestRGBA(hex: 0x295E56), ForestRGBA(hex: 0x21524C)),
                midWoodTones: [
                    ForestRGBA(hex: 0x17443F), ForestRGBA(hex: 0x1D5047),
                    ForestRGBA(hex: 0x255C4E), ForestRGBA(hex: 0x2E6954),
                ],
                cottageWall: ForestRGBA(hex: 0x9AB0CA, alpha: 0.80),
                cottageRoof: ForestRGBA(hex: 0x556284, alpha: 0.86),
                mistTint: ForestRGBA(hex: 0x9AC6F2, alpha: 0.14),
                meadowGradient: [
                    (0.00, ForestRGBA(hex: 0x2D645B)),
                    (0.20, ForestRGBA(hex: 0x245550)),
                    (0.52, ForestRGBA(hex: 0x1D4847)),
                    (0.80, ForestRGBA(hex: 0x173A3D)),
                    (1.00, ForestRGBA(hex: 0x112C32)),
                ],
                meadowBrushStrokes: [
                    ForestRGBA(hex: 0x7AC7BE, alpha: 0.10),
                    ForestRGBA(hex: 0x58A8A0, alpha: 0.12),
                    ForestRGBA(hex: 0x0F2E30, alpha: 0.18),
                    ForestRGBA(hex: 0x0D262B, alpha: 0.16),
                ],
                meadowGrassBlades: [
                    ForestRGBA(hex: 0x133838, alpha: 0.55),
                    ForestRGBA(hex: 0x1C4B48, alpha: 0.52),
                    ForestRGBA(hex: 0x4E8E84, alpha: 0.42),
                    ForestRGBA(hex: 0x3A7A70, alpha: 0.50),
                    ForestRGBA(hex: 0x6DB0A4, alpha: 0.34),
                    ForestRGBA(hex: 0x0D282C, alpha: 0.42),
                ],
                foregroundGrassBlades: [
                    ForestRGBA(hex: 0x0F2C30, alpha: 0.92),
                    ForestRGBA(hex: 0x163C3E, alpha: 0.90),
                    ForestRGBA(hex: 0x1F4E4C, alpha: 0.88),
                    ForestRGBA(hex: 0x2E655E, alpha: 0.85),
                ],
                wildflowerPetals: [
                    ForestRGBA(hex: 0xB8D8E6, alpha: 0.84), ForestRGBA(hex: 0xD2E8F2, alpha: 0.84),
                    ForestRGBA(hex: 0xCCE2C8, alpha: 0.80), ForestRGBA(hex: 0xDFD9A4, alpha: 0.82),
                ],
                wildflowerStem: ForestRGBA(hex: 0x204F48),
                wildflowerLeaf: ForestRGBA(hex: 0x2E685C),
                wildflowerCenter: ForestRGBA(hex: 0xD8C670),
                wildflowerCenterWarm: ForestRGBA(hex: 0xC6A856),
                fenceRail: ForestRGBA(hex: 0xBBD0E4, alpha: 0.82),
                fencePostFill: ForestRGBA(hex: 0xD0DFEE, alpha: 0.84),
                fencePostStroke: ForestRGBA(hex: 0x7A94B0, alpha: 0.48),
                plazaOuterFill: ForestRGBA(hex: 0x9CB4C8, alpha: 0.78),
                plazaOuterStroke: ForestRGBA(hex: 0x7690AA, alpha: 0.44),
                plazaFlagA: ForestRGBA(hex: 0xB8CCE0, alpha: 0.84),
                plazaFlagB: ForestRGBA(hex: 0xA8BED4, alpha: 0.82),
                plazaFlagStroke: ForestRGBA(hex: 0x7E98B4, alpha: 0.42),
                plazaInnerFill: ForestRGBA(hex: 0xC6D8E8, alpha: 0.82),
                plazaInnerStroke: ForestRGBA(hex: 0x92AAC2, alpha: 0.44),
                plazaHalo: ForestRGBA(hex: 0xFFE89E, alpha: 0.34),
                stoneShadow: ForestRGBA(hex: 0x0B242B, alpha: 0.28),
                stoneFill: ForestRGBA(hex: 0xBCCFE2, alpha: 0.86),
                stoneStroke: ForestRGBA(hex: 0x829BB6, alpha: 0.46),
                emptyBedFill: ForestRGBA(hex: 0x4E8E84, alpha: 0.24),
                emptyBedStroke: ForestRGBA(hex: 0x7AC4B6, alpha: 0.40),
                emptyBedPebble: ForestRGBA(hex: 0xB4CAE0, alpha: 0.74),
                pondRimFill: ForestRGBA(hex: 0xADC2D6, alpha: 0.84),
                pondRimStroke: ForestRGBA(hex: 0x7690AC, alpha: 0.46),
                pondPebble: ForestRGBA(hex: 0x9EB4C8, alpha: 0.86),
                pondWaterTop: ForestRGBA(hex: 0x265A86),
                pondWaterBot: ForestRGBA(hex: 0x163C62),
                streamBankFill: ForestRGBA(hex: 0x7A98AA, alpha: 0.44),
                streamWaterTop: ForestRGBA(hex: 0x2E6A96, alpha: 0.88),
                streamWaterBot: ForestRGBA(hex: 0x184266, alpha: 0.92),
                streamHighlight: ForestRGBA(hex: 0xCBE2FA, alpha: 0.42),
                bridgeWoodTop: ForestRGBA(hex: 0x7B8AA0),
                bridgeWoodSide: ForestRGBA(hex: 0x526278),
                bridgeStroke: ForestRGBA(hex: 0x364458, alpha: 0.56),
                groundShadow: ForestRGBA(hex: 0x0B242C, alpha: 0.26),
                dappledShadowTint: ForestRGBA(hex: 0x0B242C),
                dappledShadowAlpha: 0.50,
                birdStroke: ForestRGBA(hex: 0x8EB4D6, alpha: 0.45),
                pollenTint: ForestRGBA(hex: 0xFEF08A),
                seedTextColor: ForestRGBA(hex: 0xECF8F2),
                minimapFill: ForestRGBA(hex: 0x1E3354, alpha: 0.88),
                minimapStroke: ForestRGBA(hex: 0x7EAEDB, alpha: 0.52),
                minimapZoneColors: [
                    ForestRGBA(hex: 0x3A6B9E, alpha: 0.42),
                    ForestRGBA(hex: 0xA8C0D8, alpha: 0.46),
                    ForestRGBA(hex: 0x367A70, alpha: 0.50),
                    ForestRGBA(hex: 0x458A7A, alpha: 0.48),
                    ForestRGBA(hex: 0x8F5368, alpha: 0.50),
                ],
                minimapPrimaryTree: ForestRGBA(hex: 0xFF8FB0),
                minimapSecondaryTree: ForestRGBA(hex: 0x68E8A2)
            )
        }
    }

    /// 12-stop gouache foliage brightness ramp (index 0 = deep shade, index 11 = sunlit crown tip),
    /// tuned per tree species and gently modulated by time of day.
    static func foliageRamp(speciesId: String, timeOfDay: ForestTimeOfDay) -> [ForestRGBA] {
        let baseHexes: [UInt32]
        switch speciesId {
        case "apple":
            // Reference sunlit Ghibli orchard green ramp
            baseHexes = [
                0x123F37, 0x15513D, 0x1C613F, 0x29723C,
                0x388438, 0x529735, 0x70AA33, 0x8CBD35,
                0xACCF3D, 0xC9DF50, 0xE0EB69, 0xF4F58D,
            ]
        case "peach":
            // Fresh spring-meadow pastel jade to warm chartreuse
            baseHexes = [
                0x174A3E, 0x1E5E45, 0x28714A, 0x37854F,
                0x4A9853, 0x62AB57, 0x7EBC5E, 0x99CC67,
                0xB5DB72, 0xCFE682, 0xE3EF96, 0xF3F7AE,
            ]
        case "orange":
            // Deep glossy citrus emerald to bright sunlit lime
            baseHexes = [
                0x0E3B30, 0x134D35, 0x1A6037, 0x257438,
                0x358738, 0x4B9939, 0x65AC3C, 0x82BD41,
                0xA1CE4B, 0xBFDC5C, 0xD7E772, 0xECF08C,
            ]
        case "pear":
            // Crisp dew-washed celadon green
            baseHexes = [
                0x15463E, 0x1C5A48, 0x266E50, 0x358356,
                0x48985B, 0x5FAC60, 0x79BF67, 0x95CF71,
                0xB1DF7E, 0xCCE990, 0xE1F1A4, 0xF2F7B8,
            ]
        case "cherry":
            // Lush park green with gentle warm sunlit edge
            baseHexes = [
                0x16423A, 0x1D5541, 0x266945, 0x347C47,
                0x469049, 0x5DA34C, 0x77B552, 0x93C65D,
                0xB0D66B, 0xCBE37E, 0xE1EC94, 0xF3F3AA,
            ]
        case "starfruit":
            // Luminous teal-emerald to starlit lemon-green
            baseHexes = [
                0x0D3C42, 0x124F51, 0x18635E, 0x237969,
                0x338F72, 0x49A579, 0x65BA80, 0x84CD89,
                0xA5DD94, 0xC5E9A2, 0xDFF2B2, 0xF4F9C2,
            ]
        case "christmas":
            // Rich evergreen pine needle gouache ramp
            baseHexes = [
                0x0B2D24, 0x0F3B2D, 0x144B36, 0x1B5D3E,
                0x246F46, 0x30824E, 0x409457, 0x54A662,
                0x6BB770, 0x86C782, 0xA4D69A, 0xC6E5B6,
            ]
        case "kumquat":
            // Glossy auspicious citrus emerald to bright sunlit golden-jade
            baseHexes = [
                0x0D3828, 0x124B30, 0x185F36, 0x22743B,
                0x30883F, 0x459B43, 0x60AF49, 0x7EC251,
                0x9FD45D, 0xC0E26E, 0xDCEB84, 0xF4F39E,
            ]
        default:
            baseHexes = [
                0x123F37, 0x15513D, 0x1C613F, 0x29723C,
                0x388438, 0x529735, 0x70AA33, 0x8CBD35,
                0xACCF3D, 0xC9DF50, 0xE0EB69, 0xF4F58D,
            ]
        }

        let base = baseHexes.map { ForestRGBA(hex: $0) }
        switch timeOfDay {
        case .day:
            return base
        case .morning:
            let tint = ForestRGBA(hex: 0xFFF7DC)
            return base.enumerated().map { idx, c in
                let f = 0.04 + CGFloat(idx) / 11.0 * 0.09
                return c.blended(with: tint, factor: f)
            }
        case .sunset:
            let warmTip = ForestRGBA(hex: 0xFFB86C)
            let warmShade = ForestRGBA(hex: 0x3D3E48)
            return base.enumerated().map { idx, c in
                let t = CGFloat(idx) / 11.0
                if t > 0.45 {
                    return c.blended(with: warmTip, factor: (t - 0.45) * 0.34)
                }
                return c.blended(with: warmShade, factor: (0.45 - t) * 0.16)
            }
        case .night:
            let moonDeep = ForestRGBA(hex: 0x0D2436)
            let moonRim = ForestRGBA(hex: 0x568BA6)
            return base.enumerated().map { idx, c in
                let t = CGFloat(idx) / 11.0
                let darkened = c.blended(with: moonDeep, factor: 0.44 - t * 0.14)
                return darkened.blended(with: moonRim, factor: t * 0.24)
            }
        }
    }

    /// 5-ribbon wood cross-section colors (shadow -> sunlit edge) modulated by time of day.
    static func barkRibbons(timeOfDay: ForestTimeOfDay) -> [ForestRGBA] {
        let base = [
            ForestRGBA(hex: 0x402E28),
            ForestRGBA(hex: 0x5E3E2A),
            ForestRGBA(hex: 0x76492D),
            ForestRGBA(hex: 0x965E37),
            ForestRGBA(hex: 0xBC8147),
        ]
        switch timeOfDay {
        case .day:
            return base
        case .morning:
            return base.map { $0.blended(with: ForestRGBA(hex: 0xFFF2D6), factor: 0.06) }
        case .sunset:
            return base.enumerated().map { idx, c in
                c.blended(with: ForestRGBA(hex: 0xFFAB62), factor: CGFloat(idx) * 0.045)
            }
        case .night:
            return base.map { $0.blended(with: ForestRGBA(hex: 0x162C42), factor: 0.42) }
        }
    }
}
