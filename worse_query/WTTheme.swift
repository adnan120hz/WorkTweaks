import SwiftUI

// MARK: - Flag theme (v7.0)
//
// The accent color, gradients and backgrounds follow the
// selected language's flag. The twenty palettes are deliberately
// VISIBLY DISTINCT even where the flags look similar:
//   en-US — blue accent (#0A84FF) + navy, red/white secondary
//   id    — red accent (#E7000B) + white, top-to-bottom gradient
//   zh    — deep red (#DE2910) + gold (#FFDE00), diagonal
//           gradient
//   vi    — bright red (#DA251D) + yellow (#FFFF00), horizontal
//           gradient red → warm orange-red
//   ru    — flag blue (#0039A6) + white/red tricolour;
//           the blue is visibly darker than the US accent
//           (#0A84FF), so the two never read as the same.
//   ar    — Saudi green (#006C35) + white, top-to-bottom
//           gradient; a darker green than the Brazilian
//           green, and it never gradients to yellow
//   pt-BR — green (#009C3B) + yellow (#FFDF00), diagonal
//           gradient green → yellow
//   es    — crimson red (#AA151B) + yellow (#F1BF00),
//           top-to-bottom gradient; a darker red than zh/vi
//   fr    — French blue (#0055A4) + red (#EF4135), diagonal
//           gradient blue → red; the blue is visibly
//           lighter/brighter than the Russian blue (#0039A6)
//           and darker than the US accent (#0A84FF).
//   eu    — red #C60B1E + green #009B48, diagonal gradient.
//   ms    — navy #010066 + yellow #FFCC00, top-to-bottom.
//   ms-BN — yellow #F7E017 + red #CE1126, horizontal.
//   en-SG — light red #EF3340 + white, diagonal.
//   fa    — bright green #239F40 + red #DA0001, top-to-bottom.
//   ro    — 3-stop horizontal blue → yellow → red.
//   ur    — darkest green #01411C + white, diagonal.
//   zh-HK — same red #DE2910 as zh-Hans, white secondary
//           (zh-Hans: gold) and top-to-bottom gradient
//           (zh-Hans: diagonal).
//   en-PG — red #CE1126 + black secondary, diagonal.
//   en-NG — 3-stop horizontal green → white → green.
//   ko-KP — red #ED1C27 → blue #024FA2 vertical gradient.
// zh vs vi differ in red, in second color (gold vs pure
// yellow), and in gradient direction and stops — so the
// two themes never read as the same.
//
// Per user order, NO flag graphics anywhere in the UI:
// no drawn flags, no flag emoji, no image assets. The
// flag theme lives ONLY in accent colors/gradients, and
// the language is shown by name text only. The Apple
// logo watermark and the faint flag background were
// removed in the same fix.

struct WTTheme {
    let language: WTLanguage
    let accent: Color
    let accentDeep: Color
    let secondary: Color
    let gradientColors: [Color]
    let gradientStart: UnitPoint
    let gradientEnd: UnitPoint

    static func forLanguage(_ language: WTLanguage) -> WTTheme {
        switch language {
        case .enUS:
            return WTTheme(
                language: .enUS,
                accent: Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255),
                accentDeep: Color(red: 0x0A / 255, green: 0x2A / 255, blue: 0x6B / 255),
                secondary: Color(red: 0xB2 / 255, green: 0x22 / 255, blue: 0x34 / 255),
                gradientColors: [
                    Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255),
                    Color(red: 0x0A / 255, green: 0x2A / 255, blue: 0x6B / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .id:
            return WTTheme(
                language: .id,
                accent: Color(red: 0xE7 / 255, green: 0x00 / 255, blue: 0x0B / 255),
                accentDeep: Color(red: 0xA8 / 255, green: 0x00 / 255, blue: 0x08 / 255),
                secondary: .white,
                gradientColors: [
                    Color(red: 0xE7 / 255, green: 0x00 / 255, blue: 0x0B / 255),
                    Color(red: 0xA8 / 255, green: 0x00 / 255, blue: 0x08 / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .zhHans:
            return WTTheme(
                language: .zhHans,
                accent: Color(red: 0xDE / 255, green: 0x29 / 255, blue: 0x10 / 255),
                accentDeep: Color(red: 0x7A / 255, green: 0x13 / 255, blue: 0x0A / 255),
                secondary: Color(red: 0xFF / 255, green: 0xDE / 255, blue: 0x00 / 255),
                gradientColors: [
                    Color(red: 0xDE / 255, green: 0x29 / 255, blue: 0x10 / 255),
                    Color(red: 0x7A / 255, green: 0x13 / 255, blue: 0x0A / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .vi:
            return WTTheme(
                language: .vi,
                accent: Color(red: 0xDA / 255, green: 0x25 / 255, blue: 0x1D / 255),
                accentDeep: Color(red: 0xFF / 255, green: 0x5A / 255, blue: 0x2A / 255),
                secondary: Color(red: 1, green: 1, blue: 0),
                gradientColors: [
                    Color(red: 0xDA / 255, green: 0x25 / 255, blue: 0x1D / 255),
                    Color(red: 0xFF / 255, green: 0x5A / 255, blue: 0x2A / 255),
                ],
                gradientStart: .leading,
                gradientEnd: .trailing
            )
        case .ru:
            return WTTheme(
                language: .ru,
                accent: Color(red: 0x00 / 255, green: 0x39 / 255, blue: 0xA6 / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x22 / 255, blue: 0x6E / 255),
                secondary: Color(red: 0xD5 / 255, green: 0x2B / 255, blue: 0x1E / 255),
                gradientColors: [
                    Color(red: 0x00 / 255, green: 0x39 / 255, blue: 0xA6 / 255),
                    Color(red: 0x00 / 255, green: 0x22 / 255, blue: 0x6E / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .ar:
            return WTTheme(
                language: .ar,
                accent: Color(red: 0x00 / 255, green: 0x6C / 255, blue: 0x35 / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x4D / 255, blue: 0x26 / 255),
                secondary: .white,
                gradientColors: [
                    Color(red: 0x00 / 255, green: 0x6C / 255, blue: 0x35 / 255),
                    Color(red: 0x00 / 255, green: 0x4D / 255, blue: 0x26 / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .ptBR:
            return WTTheme(
                language: .ptBR,
                accent: Color(red: 0x00 / 255, green: 0x9C / 255, blue: 0x3B / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x6B / 255, blue: 0x28 / 255),
                secondary: Color(red: 0xFF / 255, green: 0xDF / 255, blue: 0x00 / 255),
                gradientColors: [
                    Color(red: 0x00 / 255, green: 0x9C / 255, blue: 0x3B / 255),
                    Color(red: 0xFF / 255, green: 0xDF / 255, blue: 0x00 / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .es:
            return WTTheme(
                language: .es,
                accent: Color(red: 0xAA / 255, green: 0x15 / 255, blue: 0x1B / 255),
                accentDeep: Color(red: 0x7A / 255, green: 0x0E / 255, blue: 0x13 / 255),
                secondary: Color(red: 0xF1 / 255, green: 0xBF / 255, blue: 0x00 / 255),
                gradientColors: [
                    Color(red: 0xAA / 255, green: 0x15 / 255, blue: 0x1B / 255),
                    Color(red: 0x7A / 255, green: 0x0E / 255, blue: 0x13 / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .fr:
            return WTTheme(
                language: .fr,
                accent: Color(red: 0x00 / 255, green: 0x55 / 255, blue: 0xA4 / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x3D / 255, blue: 0x75 / 255),
                secondary: Color(red: 0xEF / 255, green: 0x41 / 255, blue: 0x35 / 255),
                gradientColors: [
                    Color(red: 0x00 / 255, green: 0x55 / 255, blue: 0xA4 / 255),
                    Color(red: 0xEF / 255, green: 0x41 / 255, blue: 0x35 / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .eu:
            return WTTheme(
                language: .eu,
                accent: Color(red: 0xC6 / 255, green: 0x0B / 255, blue: 0x1E / 255),
                accentDeep: Color(red: 0x7E / 255, green: 0x0A / 255, blue: 0x13 / 255),
                secondary: Color(red: 0x00 / 255, green: 0x9B / 255, blue: 0x48 / 255),
                gradientColors: [
                    Color(red: 0xC6 / 255, green: 0x0B / 255, blue: 0x1E / 255),
                    Color(red: 0x7E / 255, green: 0x0A / 255, blue: 0x13 / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .ms:
            return WTTheme(
                language: .ms,
                accent: Color(red: 0x01 / 255, green: 0x00 / 255, blue: 0x66 / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x00 / 255, blue: 0x33 / 255),
                secondary: Color(red: 0xFF / 255, green: 0xCC / 255, blue: 0x00 / 255),
                gradientColors: [
                    Color(red: 0x01 / 255, green: 0x00 / 255, blue: 0x66 / 255),
                    Color(red: 0x00 / 255, green: 0x00 / 255, blue: 0x33 / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .msBN:
            return WTTheme(
                language: .msBN,
                accent: Color(red: 0xF7 / 255, green: 0xE0 / 255, blue: 0x17 / 255),
                accentDeep: Color(red: 0xC9 / 255, green: 0xB4 / 255, blue: 0x00 / 255),
                secondary: Color(red: 0xCE / 255, green: 0x11 / 255, blue: 0x26 / 255),
                gradientColors: [
                    Color(red: 0xF7 / 255, green: 0xE0 / 255, blue: 0x17 / 255),
                    Color(red: 0xC9 / 255, green: 0xB4 / 255, blue: 0x00 / 255),
                ],
                gradientStart: .leading,
                gradientEnd: .trailing
            )
        case .enSG:
            return WTTheme(
                language: .enSG,
                accent: Color(red: 0xEF / 255, green: 0x33 / 255, blue: 0x40 / 255),
                accentDeep: Color(red: 0xB3 / 255, green: 0x12 / 255, blue: 0x1F / 255),
                secondary: .white,
                gradientColors: [
                    Color(red: 0xEF / 255, green: 0x33 / 255, blue: 0x40 / 255),
                    Color(red: 0xB3 / 255, green: 0x12 / 255, blue: 0x1F / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .fa:
            return WTTheme(
                language: .fa,
                accent: Color(red: 0x23 / 255, green: 0x9F / 255, blue: 0x40 / 255),
                accentDeep: Color(red: 0x14 / 255, green: 0x5C / 255, blue: 0x26 / 255),
                secondary: Color(red: 0xDA / 255, green: 0x00 / 255, blue: 0x01 / 255),
                gradientColors: [
                    Color(red: 0x23 / 255, green: 0x9F / 255, blue: 0x40 / 255),
                    Color(red: 0x14 / 255, green: 0x5C / 255, blue: 0x26 / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .ro:
            return WTTheme(
                language: .ro,
                accent: Color(red: 0x00 / 255, green: 0x2B / 255, blue: 0x7F / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x18 / 255, blue: 0x45 / 255),
                secondary: Color(red: 0xFC / 255, green: 0xD1 / 255, blue: 0x16 / 255),
                gradientColors: [
                    Color(red: 0x00 / 255, green: 0x2B / 255, blue: 0x7F / 255),
                    Color(red: 0xFC / 255, green: 0xD1 / 255, blue: 0x16 / 255),
                    Color(red: 0xCE / 255, green: 0x11 / 255, blue: 0x26 / 255),
                ],
                gradientStart: .leading,
                gradientEnd: .trailing
            )
        case .ur:
            return WTTheme(
                language: .ur,
                accent: Color(red: 0x01 / 255, green: 0x41 / 255, blue: 0x1C / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x22 / 255, blue: 0x0F / 255),
                secondary: .white,
                gradientColors: [
                    Color(red: 0x01 / 255, green: 0x41 / 255, blue: 0x1C / 255),
                    Color(red: 0x00 / 255, green: 0x22 / 255, blue: 0x0F / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .zhHK:
            return WTTheme(
                language: .zhHK,
                accent: Color(red: 0xDE / 255, green: 0x29 / 255, blue: 0x10 / 255),
                accentDeep: Color(red: 0x7A / 255, green: 0x13 / 255, blue: 0x0A / 255),
                secondary: .white,
                gradientColors: [
                    Color(red: 0xDE / 255, green: 0x29 / 255, blue: 0x10 / 255),
                    Color(red: 0x7A / 255, green: 0x13 / 255, blue: 0x0A / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .enPG:
            return WTTheme(
                language: .enPG,
                accent: Color(red: 0xCE / 255, green: 0x11 / 255, blue: 0x26 / 255),
                accentDeep: Color(red: 0x7A / 255, green: 0x0D / 255, blue: 0x16 / 255),
                secondary: .black,
                gradientColors: [
                    Color(red: 0xCE / 255, green: 0x11 / 255, blue: 0x26 / 255),
                    Color(red: 0x7A / 255, green: 0x0D / 255, blue: 0x16 / 255),
                ],
                gradientStart: .topLeading,
                gradientEnd: .bottomTrailing
            )
        case .enNG:
            return WTTheme(
                language: .enNG,
                accent: Color(red: 0x00 / 255, green: 0x87 / 255, blue: 0x51 / 255),
                accentDeep: Color(red: 0x00 / 255, green: 0x4D / 255, blue: 0x2D / 255),
                secondary: .white,
                gradientColors: [
                    Color(red: 0x00 / 255, green: 0x87 / 255, blue: 0x51 / 255),
                    .white,
                    Color(red: 0x00 / 255, green: 0x87 / 255, blue: 0x51 / 255),
                ],
                gradientStart: .leading,
                gradientEnd: .trailing
            )
        case .koKP:
            return WTTheme(
                language: .koKP,
                accent: Color(red: 0xED / 255, green: 0x1C / 255, blue: 0x27 / 255),
                accentDeep: Color(red: 0x9E / 255, green: 0x0F / 255, blue: 0x18 / 255),
                secondary: Color(red: 0x02 / 255, green: 0x4F / 255, blue: 0xA2 / 255),
                gradientColors: [
                    Color(red: 0xED / 255, green: 0x1C / 255, blue: 0x27 / 255),
                    Color(red: 0x02 / 255, green: 0x4F / 255, blue: 0xA2 / 255),
                ],
                gradientStart: .top,
                gradientEnd: .bottom
            )
        case .system:
            // System has no theme of its own: the theme
            // follows the resolved system language.
            // WTLangStore.theme passes the effective
            // language, so this case is a compile-safety
            // net only (exhaustive switch).
            return WTTheme.forLanguage(WTSystemLanguage.resolve())
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: gradientColors, startPoint: gradientStart, endPoint: gradientEnd)
    }
}
