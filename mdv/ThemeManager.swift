import AppKit
import SwiftUI

enum MDVFontFamily: Hashable {
    case system
    case custom(String)
}

extension Color {
    init(rgba: UInt32) {
        let red = Double((rgba >> 24) & 0xff) / 255.0
        let green = Double((rgba >> 16) & 0xff) / 255.0
        let blue = Double((rgba >> 8) & 0xff) / 255.0
        let alpha = Double(rgba & 0xff) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

/// A document theme. Affects only the markdown viewer pane and the sidebar tint —
/// the rest of the window chrome stays system-light/dark so the app still feels
/// native. Each theme owns the full palette, no light/dark inheritance: the user
/// picked it, that's the look.
struct MDVTheme: Identifiable, Hashable {
    var id: String
    var name: String
    /// Hint for SwiftUI defaults (find bar, toolbar text inside the viewer overlay,
    /// etc.) so primary/secondary system colors land on the right side of the contrast
    /// curve for this theme's background.
    var isDark: Bool

    var background: Color
    var secondaryBackground: Color   // code blocks, table-stripes
    var text: Color
    var secondaryText: Color
    var tertiaryText: Color
    var heading: Color
    var link: Color
    var strong: Color                // bold
    var border: Color
    var divider: Color
    var blockquoteBar: Color

    /// Subtle hue laid over the sidebar's vibrancy so the sidebar reflects the
    /// current theme without drowning out the system look. Kept at low opacity.
    var sidebarTint: Color
    var sidebarTintOpacity: Double

    // MARK: Typography

    /// Font family for body text, headings, blockquote, etc. Code blocks
    /// always use the system monospace regardless of this setting.
    var bodyFontFamily: MDVFontFamily = .system
    /// Default body size. SF Pro at 16pt is the macOS body baseline; reading
    /// themes that bundle a custom face often bump this (Sevilla → 17 to match
    /// Alegreya's x-height; Charcoal → 16.5 for half-pt SF Pro crispness).
    var baseFontSize: CGFloat = 16
    /// Extra leading between lines, in em-relative units. 0.30 puts total
    /// line height at ≈1.5×, which sits in the typography-designer comfort
    /// zone for both prose and technical reading. Reading themes push to
    /// 0.45–0.55 for serif body; operational themes can drop to 0.25.
    var paragraphLineSpacingEm: CGFloat = 0.30
    /// Horizontal padding around the rendered article when not max-width
    /// constrained, or when the window is narrower than `articleMaxWidth`.
    var articleHorizontalPadding: CGFloat = 40
    /// Max width for the article column; the LazyVStack centers when the
    /// window is wider. Default 1040pt gives technical notes and equations
    /// more room while still keeping prose from running edge-to-edge on a
    /// 27" display. Reading themes go narrower (Sevilla -> 620);
    /// utility/technical themes can override as needed.
    var articleMaxWidth: CGFloat? = 1040

    /// Whether SmartyPants-style typography (curly quotes, em/en-dashes,
    /// ellipsis) is appropriate for this theme. The user-facing toggle is
    /// AND-ed with this flag — themes that opt out always render straight
    /// punctuation, regardless of preference. Default `true`. Themes
    /// where smart punctuation actively works against the aesthetic or
    /// the audience override to `false`:
    /// - Phosphor: amber-on-black CRT homage. Smart quotes break the
    ///   typewriter / terminal vibe.
    var smartTypographyAllowed: Bool = true

    // MARK: Heading scale

    /// Heading sizes in em units (relative to body). The GitHub-style
    /// scale (2.0 / 1.5 / 1.25) reads as a "designed document"; we tone it
    /// down by default and let weight + spacing carry hierarchy. Themes
    /// can override either way.
    var h1SizeEm: CGFloat = 1.75
    var h2SizeEm: CGFloat = 1.4
    var h3SizeEm: CGFloat = 1.15

    /// Weight applied to h1–h6. Default `.semibold` matches the GitHub-style
    /// theme while avoiding the blocky feel of full bold headings in longer
    /// reading sessions.
    var headingFontWeight: Font.Weight = .semibold
    /// Weight applied to in-paragraph `**strong**` runs. Default `.semibold`
    /// matches the GitHub-style theme without overpowering nearby prose.
    var strongFontWeight: Font.Weight = .semibold

    /// H1 keeps a (per-theme-divider-color) rule for orientation. H2 rules
    /// stack visually with the H1 rule and produce "designed document" mass;
    /// off by default. Themes that genuinely want a rule under every
    /// section break can flip it on.
    var showH1Rule: Bool = true
    var showH2Rule: Bool = false

    // MARK: Per-element spacing

    /// Vertical margins around each block, in points. Defaults match
    /// `Theme.gitHub`'s 24/16. Themes that want a tighter operational
    /// rhythm (Charcoal) or more generous reading rhythm (Sevilla) can
    /// override piece-by-piece.
    var paragraphBottomSpacing: CGFloat = 16
    var h1TopSpacing: CGFloat = 24
    var h1BottomSpacing: CGFloat = 16
    var h2TopSpacing: CGFloat = 24
    var h2BottomSpacing: CGFloat = 16
    var h3TopSpacing: CGFloat = 24
    var h3BottomSpacing: CGFloat = 16

    // MARK: Interactive accent

    /// Color for in-viewer interactive affordances that aren't part of the
    /// markdown rendering itself (bookmark-hover stripe, current-block
    /// highlight, etc.). Defaults to the system accent so untouched themes
    /// look native; theme authors can swap in something that doesn't clash
    /// with the palette (Sevilla → terracotta, Charcoal → muted GitHub blue).
    var accent: Color = .accentColor
    /// Foreground used when a sidebar or inspector row is painted with `accent`.
    /// Bright accents need dark text while deep accents need a light
    /// foreground, so this is an independently editable palette slot.
    var selectedText: Color = .white

    // MARK: Code highlighting

    /// Per-theme syntax-highlighting palette. `nil` falls back to a sane
    /// GitHub-Light / One-Dark default picked off `isDark` — see `resolvedCodePalette`.
    var codePalette: CodePalette? = nil

    var resolvedCodePalette: CodePalette {
        codePalette ?? (isDark ? .oneDarkDefault : .githubLightDefault)
    }
}

/// Maps tree-sitter capture names to colors. Slots cover the common
/// `highlights.scm` capture vocabulary (`@keyword`, `@string`, …);
/// unmapped captures fall back to `plain`.
struct CodePalette: Hashable {
    /// Optional override for the code-block background. `nil` means
    /// inherit `MDVTheme.secondaryBackground`.
    let background: Color?

    let plain: Color
    let keyword: Color
    let string: Color
    let number: Color
    let comment: Color
    let type: Color
    let function: Color
    let attribute: Color
    let variable: Color
    let constant: Color
    let operatorColor: Color

    /// Reserved for the line-number gutter (Phase 3).
    let lineNumber: Color
    /// Reserved for the find-current-match line tint (Phase 3).
    let lineHighlight: Color

    /// Reserved for diff blocks (Phase 5).
    let diffAdd: Color
    let diffRemove: Color
    let diffAddBg: Color
    let diffRemoveBg: Color
}

struct MDVFontOption: Identifiable, Hashable {
    let id: String
    let name: String
    let family: MDVFontFamily
    let baseFontSizeAdjustment: CGFloat

    init(id: String, name: String, family: MDVFontFamily, baseFontSizeAdjustment: CGFloat = 0) {
        self.id = id
        self.name = name
        self.family = family
        self.baseFontSizeAdjustment = baseFontSizeAdjustment
    }

    static let themeDefaultID = "theme-default"

    static var all: [MDVFontOption] {
        [
            MDVFontOption(id: "system", name: "System", family: .system),
            MDVFontOption(id: "besley", name: "Besley", family: .custom("Besley")),
            MDVFontOption(
                id: "alegreya",
                name: "Alegreya",
                family: .custom("Alegreya"),
                baseFontSizeAdjustment: 1
            ),
            MDVFontOption(id: "et-book", name: "ET Book", family: .custom("ET Book")),
        ]
    }

    static func byID(_ id: String) -> MDVFontOption? {
        all.first { $0.id == id }
    }

    static func id(for family: MDVFontFamily) -> String? {
        all.first { $0.family == family }?.id
    }

    static func displayName(for family: MDVFontFamily) -> String {
        if let match = all.first(where: { $0.family == family }) {
            return match.name
        }
        switch family {
        case .system:
            return "System"
        case .custom(let name):
            return name
        }
    }
}

extension CodePalette {
    /// GitHub Light syntax — canonical reference for light themes. Used by
    /// any light theme that doesn't ship its own palette.
    static let githubLightDefault = CodePalette(
        background: nil,
        plain:        Color(rgba: 0x1F2328FF),
        keyword:      Color(rgba: 0xCF222EFF),  // red
        string:       Color(rgba: 0x0A3069FF),  // deep blue
        number:       Color(rgba: 0x0550AEFF),
        comment:      Color(rgba: 0x6E7781FF),  // grey, italic in render
        type:         Color(rgba: 0x953800FF),  // orange-brown
        function:     Color(rgba: 0x8250DFFF),  // purple
        attribute:    Color(rgba: 0x116329FF),  // green
        variable:     Color(rgba: 0x1F2328FF),
        constant:     Color(rgba: 0x0550AEFF),
        operatorColor:Color(rgba: 0xCF222EFF),
        lineNumber:   Color(rgba: 0x8C959FFF),
        lineHighlight:Color(rgba: 0xFFF8C5FF),
        diffAdd:      Color(rgba: 0x1A7F37FF),
        diffRemove:   Color(rgba: 0xCF222EFF),
        diffAddBg:    Color(rgba: 0xDAFBE1FF),
        diffRemoveBg: Color(rgba: 0xFFEBE9FF)
    )

    /// One Dark syntax — canonical reference for dark themes.
    static let oneDarkDefault = CodePalette(
        background: nil,
        plain:        Color(rgba: 0xABB2BFFF),
        keyword:      Color(rgba: 0xC678DDFF),  // purple
        string:       Color(rgba: 0x98C379FF),  // green
        number:       Color(rgba: 0xD19A66FF),  // orange
        comment:      Color(rgba: 0x7F848EFF),
        type:         Color(rgba: 0xE5C07BFF),  // yellow
        function:     Color(rgba: 0x61AFEFFF),  // blue
        attribute:    Color(rgba: 0xD19A66FF),
        variable:     Color(rgba: 0xE06C75FF),  // soft red
        constant:     Color(rgba: 0xD19A66FF),
        operatorColor:Color(rgba: 0xC678DDFF),
        lineNumber:   Color(rgba: 0x636D83FF),
        lineHighlight:Color(rgba: 0x3E4451FF),
        diffAdd:      Color(rgba: 0x98C379FF),
        diffRemove:   Color(rgba: 0xE06C75FF),
        diffAddBg:    Color(rgba: 0x1E3A2BFF),
        diffRemoveBg: Color(rgba: 0x3E1C20FF)
    )

    /// Sevilla — earth-tone palette tuned for the cream/terracotta reading
    /// theme. Lower-saturation than GitHub Light so code stops short of
    /// shouting; the azulejo-blue function color mirrors the theme's link.
    static let sevillaPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0x42372CFF),  // = body
        keyword:      Color(rgba: 0x8C2A1AFF),  // deep terracotta
        string:       Color(rgba: 0x5C4030FF),  // walnut
        number:       Color(rgba: 0x7A4A1FFF),  // umber
        comment:      Color(rgba: 0x968874FF),  // = tertiaryText, italic in render
        type:         Color(rgba: 0x7B5C3DFF),  // raw umber
        function:     Color(rgba: 0x2C5F8DFF),  // azulejo blue (= link)
        attribute:    Color(rgba: 0xB0623EFF),  // terracotta (= accent)
        variable:     Color(rgba: 0x42372CFF),
        constant:     Color(rgba: 0x7A4A1FFF),
        operatorColor:Color(rgba: 0x42372CFF),
        lineNumber:   Color(rgba: 0xC0B49AFF),
        lineHighlight:Color(rgba: 0xE6DEC2FF),
        diffAdd:      Color(rgba: 0x4F7138FF),
        diffRemove:   Color(rgba: 0x8C2A1AFF),
        diffAddBg:    Color(rgba: 0xE3E5C9FF),
        diffRemoveBg: Color(rgba: 0xF0DCD0FF)
    )

    /// Charcoal — GitHub-Dark-ish palette. Charcoal is the operational
    /// theme; we want vivid token semantics without compromising Charcoal's
    /// neutral grey-blue chrome. GitHub Dark's actual published palette
    /// reads cleanly against Charcoal's `#1B1B21` and stays well clear of
    /// the muted accent blue used elsewhere in the UI.
    static let charcoalPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0xC9D1D9FF),
        keyword:      Color(rgba: 0xFF7B72FF),  // GitHub Dark coral
        string:       Color(rgba: 0xA5D6FFFF),  // light blue
        number:       Color(rgba: 0x79C0FFFF),
        comment:      Color(rgba: 0x8B949EFF),
        type:         Color(rgba: 0xFFA657FF),  // orange
        function:     Color(rgba: 0xD2A8FFFF),  // purple
        attribute:    Color(rgba: 0x7EE787FF),  // green
        variable:     Color(rgba: 0xC9D1D9FF),
        constant:     Color(rgba: 0x79C0FFFF),
        operatorColor:Color(rgba: 0xFF7B72FF),
        lineNumber:   Color(rgba: 0x484F58FF),
        lineHighlight:Color(rgba: 0x2A2F37FF),
        diffAdd:      Color(rgba: 0x7EE787FF),
        diffRemove:   Color(rgba: 0xFF7B72FF),
        diffAddBg:    Color(rgba: 0x0E2B1AFF),
        diffRemoveBg: Color(rgba: 0x3D1416FF)
    )

    /// Solarized Light — Ethan Schoonover's canonical accent assignments.
    /// Green for keywords, cyan for strings, blue for functions, magenta
    /// for numbers. The palette this theme was made for.
    static let solarizedLightPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0x586E75FF),  // base01 (= body)
        keyword:      Color(rgba: 0x859900FF),  // green
        string:       Color(rgba: 0x2AA198FF),  // cyan
        number:       Color(rgba: 0xD33682FF),  // magenta
        comment:      Color(rgba: 0x93A1A1FF),  // base1
        type:         Color(rgba: 0xB58900FF),  // yellow
        function:     Color(rgba: 0x268BD2FF),  // blue
        attribute:    Color(rgba: 0xCB4B16FF),  // orange (= accent)
        variable:     Color(rgba: 0x586E75FF),
        constant:     Color(rgba: 0x6C71C4FF),  // violet
        operatorColor:Color(rgba: 0x859900FF),
        lineNumber:   Color(rgba: 0x93A1A1FF),
        lineHighlight:Color(rgba: 0xEEE8D5FF),  // base2
        diffAdd:      Color(rgba: 0x859900FF),
        diffRemove:   Color(rgba: 0xDC322FFF),  // red
        diffAddBg:    Color(rgba: 0xEAE9CDFF),
        diffRemoveBg: Color(rgba: 0xF0D8D2FF)
    )

    /// Solarized Dark — same Solarized accents on the dark base.
    static let solarizedDarkPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0x93A1A1FF),  // base1
        keyword:      Color(rgba: 0x859900FF),
        string:       Color(rgba: 0x2AA198FF),
        number:       Color(rgba: 0xD33682FF),
        comment:      Color(rgba: 0x586E75FF),  // base01 (darker for dark bg)
        type:         Color(rgba: 0xB58900FF),
        function:     Color(rgba: 0x268BD2FF),
        attribute:    Color(rgba: 0xCB4B16FF),
        variable:     Color(rgba: 0x93A1A1FF),
        constant:     Color(rgba: 0x6C71C4FF),
        operatorColor:Color(rgba: 0x859900FF),
        lineNumber:   Color(rgba: 0x586E75FF),
        lineHighlight:Color(rgba: 0x073642FF),  // base02
        diffAdd:      Color(rgba: 0x859900FF),
        diffRemove:   Color(rgba: 0xDC322FFF),
        diffAddBg:    Color(rgba: 0x0F2E1AFF),
        diffRemoveBg: Color(rgba: 0x3A1817FF)
    )

    /// Phosphor — monochrome amber with brightness-only differentiation.
    /// CRT vibe: never let green or red sneak in. Tokens read by *weight*
    /// of brightness, not hue.
    static let phosphorPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0xF5F5F5FF),  // = body
        keyword:      Color(rgba: 0xFFB84DFF),  // bright amber
        string:       Color(rgba: 0xFFD43BFF),  // yellow (= link)
        number:       Color(rgba: 0xFFAA00FF),
        comment:      Color(rgba: 0x888888FF),
        type:         Color(rgba: 0xFFD080FF),
        function:     Color(rgba: 0xFFA500FF),  // amber (= heading)
        attribute:    Color(rgba: 0xFFC966FF),
        variable:     Color(rgba: 0xF5F5F5FF),
        constant:     Color(rgba: 0xFFAA00FF),
        operatorColor:Color(rgba: 0xF5F5F5FF),
        lineNumber:   Color(rgba: 0x6E5A2EFF),
        lineHighlight:Color(rgba: 0x2A2210FF),
        diffAdd:      Color(rgba: 0xCFCFCFFF),
        diffRemove:   Color(rgba: 0x888888FF),
        diffAddBg:    Color(rgba: 0x1A1A1AFF),
        diffRemoveBg: Color(rgba: 0x141414FF)
    )

    /// Standard Erin Light — restrained palette tuned for the cream/dark-warm
    /// reading theme. Token differentiation stays low-saturation so code
    /// blocks remain calm inside the prose-oriented palette.
    static let standardErinLightPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0x2C2A26FF),  // = body
        keyword:      Color(rgba: 0x6A4A87FF),  // muted plum
        string:       Color(rgba: 0x2A6A52FF),  // forest teal
        number:       Color(rgba: 0x8A4A1FFF),  // umber
        comment:      Color(rgba: 0x8B8576FF),  // = tertiaryText, italic in render
        type:         Color(rgba: 0x5A5034FF),  // olive
        function:     Color(rgba: 0x1B4F8AFF),  // = link (deep blue)
        attribute:    Color(rgba: 0xB0623EFF),  // = accent (terracotta)
        variable:     Color(rgba: 0x2C2A26FF),
        constant:     Color(rgba: 0x8A4A1FFF),
        operatorColor:Color(rgba: 0x2C2A26FF),
        lineNumber:   Color(rgba: 0xC0B49AFF),
        lineHighlight:Color(rgba: 0xF0E9CFFF),
        diffAdd:      Color(rgba: 0x4F7138FF),
        diffRemove:   Color(rgba: 0x8C2A1AFF),
        diffAddBg:    Color(rgba: 0xE3E5C9FF),
        diffRemoveBg: Color(rgba: 0xF0DCD0FF)
    )

    /// Standard Erin Dark — warm-amber-on-navy palette tuned to match the cream
    /// body color. The palette stays in a warm-cream / dusty-amber band with a
    /// single muted-blue accent for functions so links/functions don't drift
    /// into the body color.
    static let standardErinDarkPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0xE5DCC5FF),  // = body
        keyword:      Color(rgba: 0xC99A4AFF),  // muted amber (= accent)
        string:       Color(rgba: 0xD2BD8AFF),  // wheat — distinct from amber via lower saturation
        number:       Color(rgba: 0xE8B270FF),  // soft cream-amber
        comment:      Color(rgba: 0x847C6AFF),  // = tertiaryText, italic in render
        type:         Color(rgba: 0xD2BD8AFF),
        function:     Color(rgba: 0xA8C3E0FF),  // dusty pale blue — only cool note in the palette
        attribute:    Color(rgba: 0xC9846AFF),  // warm peach
        variable:     Color(rgba: 0xE5DCC5FF),
        constant:     Color(rgba: 0xE8B270FF),
        operatorColor:Color(rgba: 0xE5DCC5FF),
        lineNumber:   Color(rgba: 0x52596CFF),
        lineHighlight:Color(rgba: 0x252D40FF),
        diffAdd:      Color(rgba: 0xC9C19AFF),  // brightness, not green
        diffRemove:   Color(rgba: 0x847C6AFF),  // brightness, not red
        diffAddBg:    Color(rgba: 0x222B1AFF),
        diffRemoveBg: Color(rgba: 0x2A211AFF)
    )

    /// Twilight — pastel palette matching the cool navy bg + mint heading
    /// + cream link. Low saturation throughout.
    static let twilightPalette = CodePalette(
        background: nil,
        plain:        Color(rgba: 0xB0B5BCFF),  // = body
        keyword:      Color(rgba: 0xF8B3B0FF),  // soft pink-cream
        string:       Color(rgba: 0xA6E3B0FF),  // soft mint (in same family as the heading)
        number:       Color(rgba: 0xFBD78DFF),  // warm cream
        comment:      Color(rgba: 0x5B6168FF),  // = tertiaryText
        type:         Color(rgba: 0xFFD580FF),  // cream (= link)
        function:     Color(rgba: 0xA8C9F0FF),  // soft pastel blue
        attribute:    Color(rgba: 0xC8B5E8FF),  // lilac
        variable:     Color(rgba: 0xB0B5BCFF),
        constant:     Color(rgba: 0xFBD78DFF),
        operatorColor:Color(rgba: 0xF8B3B0FF),
        lineNumber:   Color(rgba: 0x3F454CFF),
        lineHighlight:Color(rgba: 0x1A2129FF),
        diffAdd:      Color(rgba: 0xA6E3B0FF),
        diffRemove:   Color(rgba: 0xF8B3B0FF),
        diffAddBg:    Color(rgba: 0x122319FF),
        diffRemoveBg: Color(rgba: 0x271419FF)
    )
}

// MARK: - Catalog

extension MDVTheme {
    /// Themes are color palettes. Keep typography and article layout stable
    /// across theme changes so switching palettes never reflows the document.
    mutating func applySystemRenderingDefaults() {
        let reference = Self.highContrast
        bodyFontFamily = reference.bodyFontFamily
        baseFontSize = reference.baseFontSize
        paragraphLineSpacingEm = reference.paragraphLineSpacingEm
        articleHorizontalPadding = reference.articleHorizontalPadding
        articleMaxWidth = reference.articleMaxWidth
        smartTypographyAllowed = reference.smartTypographyAllowed
        h1SizeEm = reference.h1SizeEm
        h2SizeEm = reference.h2SizeEm
        h3SizeEm = reference.h3SizeEm
        headingFontWeight = reference.headingFontWeight
        strongFontWeight = reference.strongFontWeight
        showH1Rule = reference.showH1Rule
        showH2Rule = reference.showH2Rule
        paragraphBottomSpacing = reference.paragraphBottomSpacing
        h1TopSpacing = reference.h1TopSpacing
        h1BottomSpacing = reference.h1BottomSpacing
        h2TopSpacing = reference.h2TopSpacing
        h2BottomSpacing = reference.h2BottomSpacing
        h3TopSpacing = reference.h3TopSpacing
        h3BottomSpacing = reference.h3BottomSpacing
    }

    /// Approximation of GitHub's light/dark palette, hard-set to its light side.
    /// Acts as the sane default and the "I just want to read" choice.
    static let highContrast = MDVTheme(
        id: "high-contrast",
        name: "High Contrast",
        isDark: false,
        background: Color(rgba: 0xFFFFFFFF),
        secondaryBackground: Color(rgba: 0xF3F4F6FF),
        text: Color(rgba: 0x0A0A0AFF),
        secondaryText: Color(rgba: 0x4B5563FF),
        tertiaryText: Color(rgba: 0x6B7280FF),
        heading: Color(rgba: 0x000000FF),
        link: Color(rgba: 0x1D6FE0FF),
        strong: Color(rgba: 0x0A0A0AFF),              // tier 1 (= body); SF Pro semibold pops on white without needing the lift
        border: Color(rgba: 0xE5E7EBFF),
        divider: Color(rgba: 0xD1D5DBFF),
        blockquoteBar: Color(rgba: 0xD1D5DBFF),
        sidebarTint: Color(rgba: 0xFFFFFFFF),
        sidebarTintOpacity: 0.0,
        accent: Color(rgba: 0x1D6FE0FF),              // = link — High Contrast leans into system-blue territory
        selectedText: Color(rgba: 0xFFFFFFFF),
        codePalette: .githubLightDefault              // GitHub Light syntax: blue keywords, deep-blue strings, grey italic comments
    )

    /// "GitHub README, dark, all business" — compact, neutral, high density.
    /// Tuned for technical reading (READMEs, internal docs), not long-form
    /// prose. See TYPOGRAPHY.md → Charcoal section for the rationale.
    /// "GitHub README, dark, all business" — compact, neutral, high density.
    /// Tuned for technical reading (READMEs, internal docs), not long-form
    /// prose. See TYPOGRAPHY.md → Charcoal section for the rationale.
    static let charcoal = MDVTheme(
        id: "charcoal",
        name: "Charcoal",
        isDark: true,
        background: Color(rgba: 0x1B1B21FF),          // cooler, slightly darker than v1 (#1E1F25); per user spec rgb(0.105, 0.106, 0.128)
        secondaryBackground: Color(rgba: 0x25262CFF), // pulled closer to bg — inline-code pills no longer read like selected text. Was #2E303B.
        text: Color(rgba: 0xC7D1DBFF),                // muted cool-grey body — leaves headroom above
        secondaryText: Color(rgba: 0x8C99A8FF),
        tertiaryText: Color(rgba: 0x6E7785FF),
        heading: Color(rgba: 0xF5F7FCFF),             // not pure white — reserves max brightness
        link: Color(rgba: 0x5CA3FAFF),                // GitHub-style blue; less saturated than #6FB1FF
        strong: Color(rgba: 0xE8EDF5FF),              // tier 2 (body < strong < heading). Slightly dimmer than v1 #EBF0F7; the previous value sat too close to heading and made every `**bold**` mid-paragraph feel shouty.
        border: Color(rgba: 0x3B4252FF),
        divider: Color(rgba: 0x3B4252FF),
        blockquoteBar: Color(rgba: 0x3B4252FF),       // neutral grey rule, not accent-blue
        sidebarTint: Color(rgba: 0x1B1B21FF),
        sidebarTintOpacity: 0.18,
        baseFontSize: 16.5,                           // half-pt nudge for crisper SF Pro at this column width
        paragraphLineSpacingEm: 0.25,                 // ≈1.46× — operational, not literary
        articleHorizontalPadding: 48,                 // was 40 — per user spec; gives the page a real left/right margin
        articleMaxWidth: 920,                         // wider measure than reading themes — technical docs scan better wider
        h1SizeEm: 1.82,                               // = 30pt at 16.5 body
        h2SizeEm: 1.45,                               // = 24pt — per user spec
        h3SizeEm: 1.15,                               // = 19pt
        showH1Rule: true,                             // faded rule under H1 for orientation
        showH2Rule: false,                            // drop H2 rule
        // Operational rhythm — tighter spacing for technical docs.
        paragraphBottomSpacing: 11,
        h1TopSpacing: 0,
        h1BottomSpacing: 12,                          // was 14 — per user spec
        h2TopSpacing: 22,                             // was 26 — per user spec
        h2BottomSpacing: 13,                          // was 10 — per user spec
        h3TopSpacing: 18,
        h3BottomSpacing: 8,
        accent: Color(rgba: 0x2E7AEBFF),              // muted GitHub blue — calmer than system .accentColor for in-viewer affordances
        selectedText: Color(rgba: 0xFFFFFFFF),
        codePalette: .charcoalPalette                 // GitHub Dark — vivid token semantics against the cool grey-blue chrome
    )

    /// **Solarium Daylight** — Ethan Schoonover's canonical Solarized Light
    /// palette wearing **Besley** (Owen Earl / Indestructible Type, OFL),
    /// a slab-serif revival explicitly designed for sustained screen
    /// reading. The Solarized base3 / base01 / base02 / blue / orange
    /// values are unchanged from the original Solarized Light theme;
    /// what's new is the typeface and a typography pass that gives the
    /// slab serif room to breathe without going full long-form-reading
    /// like Sevilla.
    /// See TYPOGRAPHY.md → Solarium for each knob's rationale.
    static let solariumDaylight = MDVTheme(
        id: "solarium-daylight",
        name: "Solarium Daylight",
        isDark: false,
        background: Color(rgba: 0xFDF6E3FF),          // base3 (canonical)
        secondaryBackground: Color(rgba: 0xEEE8D5FF), // base2
        text: Color(rgba: 0x586E75FF),                // base01 — olive-grey body
        secondaryText: Color(rgba: 0x657B83FF),       // base00
        tertiaryText: Color(rgba: 0x93A1A1FF),        // base1
        heading: Color(rgba: 0x073642FF),             // base02
        link: Color(rgba: 0x268BD2FF),                // blue
        strong: Color(rgba: 0x586E75FF),              // tier 1 (= body) — Besley SemiBold has visual heft the original SF Pro lacked; no color lift needed
        border: Color(rgba: 0xDED7C2FF),
        divider: Color(rgba: 0xDED7C2FF),
        blockquoteBar: Color(rgba: 0xCB4B16FF),       // Solarized orange
        sidebarTint: Color(rgba: 0xFDF6E3FF),
        sidebarTintOpacity: 0.55,
        bodyFontFamily: .custom("Besley"),
        // baseFontSize stays at the cross-theme default 16pt — Besley's
        // x-height is generous enough that 16pt reads at the right "weight" for
        // sustained reading without bumping like Sevilla had to (17pt to
        // compensate for Alegreya's smaller x-height).
        paragraphLineSpacingEm: 0.20,                 // ≈1.36× total — tight. Slab serifs have strong horizontal strokes that anchor each line visually, so they can take leading well below the cross-theme 0.30 default without feeling crowded. Tighter than Charcoal's operational 0.25; the goal is "dense article", not "long-form reading."
        articleHorizontalPadding: 36,                 // slight pull-in from default 40 — gives the page presence without feeling cramped
        articleMaxWidth: 720,                         // ≈78–82ch at 16pt Besley — between Sevilla's 620 (75ch, prose-comfort) and the 860pt default (95ch+, scannable). Slab serifs scan slightly wider than humanist serifs.
        h1SizeEm: 1.55,                               // down from default 1.75 — Besley at heading sizes is visually dense already; the smaller scale reads as "article" not "magazine spread"
        h2SizeEm: 1.28,                               // down from default 1.4 — same reasoning
        h3SizeEm: 1.1,                                // down from default 1.15
        // headingFontWeight + strongFontWeight stay at the cross-theme
        // default `.semibold` — Besley SemiBold (weight 600, registered
        // separately) is what we want for both. SwiftUI's font matcher resolves
        // `.weight(.semibold)` against Besley's typographic-family table
        // (name ID 16 = "Besley") and picks SemiBold cleanly.
        accent: Color(rgba: 0xCB4B16FF),              // Solarized orange — matches blockquoteBar
        selectedText: Color(rgba: 0xFFFFFFFF),
        codePalette: .solarizedLightPalette           // canonical Schoonover accents
    )

    /// Long-form reading theme using bundled Alegreya (a Spanish-tradition
    /// serif designed by Juan Pablo del Peral, optimized for sustained text).
    /// Warm parchment background — pure white tires the eyes — with soft
    /// warm-brown text and azulejo-blue links. Tuned for sustained reading:
    /// 17pt body, 1.55× leading, ~620pt fixed-width column (≈70ch at this
    /// size), reduced heading scale, only H1 carries a (faded) rule.
    /// See TYPOGRAPHY.md for the rationale behind each number.
    static let sevilla = MDVTheme(
        id: "sevilla",
        name: "Sevilla",
        isDark: false,
        background: Color(rgba: 0xF4EFE3FF),          // desaturated warm cream — less yellow than parchment
        secondaryBackground: Color(rgba: 0xEAE5D6FF), // for code blocks / table stripes
        text: Color(rgba: 0x42372CFF),                // subtly lighter than the heading — counteracts Alegreya's natural heft and keeps body distinct from H*
        secondaryText: Color(rgba: 0x6A5C4DFF),
        tertiaryText: Color(rgba: 0x968874FF),
        heading: Color(rgba: 0x2D2118FF),             // darker cordovan — weight + size + this delta carry the hierarchy
        link: Color(rgba: 0x2C5F8DFF),                // muted azulejo blue
        strong: Color(rgba: 0x42372CFF),              // = body color; semibold weight alone provides emphasis (don't borrow heading darkness)
        border: Color(rgba: 0xE6DEC2FF),
        divider: Color(rgba: 0xE6DEC2FF),             // quieter rule for H1
        blockquoteBar: Color(rgba: 0xB0623EFF),       // terracotta
        sidebarTint: Color(rgba: 0xF4EFE3FF),
        sidebarTintOpacity: 0.55,
        bodyFontFamily: .custom("Alegreya"),
        baseFontSize: 17,
        paragraphLineSpacingEm: 0.55,                 // total ≈ 1.6× — Alegreya needs air
        articleHorizontalPadding: 30,                 // small breathing room when window is narrow
        articleMaxWidth: 620,                         // ≈75–78ch at 17pt Alegreya — upper end of the comfort zone
        h1SizeEm: 1.7,                                // down from 2.0 — let spacing carry hierarchy
        h2SizeEm: 1.25,                               // down from 1.5
        h3SizeEm: 1.1,                                // down from 1.25
        showH1Rule: true,                             // single faded rule under H1 for orientation
        showH2Rule: false,                            // remove H2 rule — too heavy in long-form
        // Reading rhythm — slightly more generous spacing than Charcoal's operational rhythm.
        paragraphBottomSpacing: 14,
        h1TopSpacing: 28,
        h1BottomSpacing: 18,
        h2TopSpacing: 32,
        h2BottomSpacing: 12,
        h3TopSpacing: 22,
        h3BottomSpacing: 8,
        accent: Color(rgba: 0xB0623EFF),              // terracotta — the warm accent for in-viewer affordances (bookmark-hover stripe etc.)
        selectedText: Color(rgba: 0xFFFFFFFF),
        codePalette: .sevillaPalette                  // earth-tones — calm, lower-saturation, function color borrows the link's azulejo blue
    )

    /// **Solarium Moonlight** — Solarized Dark wearing Besley. Same
    /// typography as Solarium Daylight; only the palette flips. base03 bg,
    /// base1 body, base2 heading; yellow accent + warm blockquote bar.
    /// **Strong drops from tier 2 to tier 1** vs the old Solarized Dark
    /// — Besley SemiBold has the heft to carry mid-paragraph emphasis on
    /// the muted base1 body without needing the brightness lift SF Pro
    /// semibold needed.
    static let solariumMoonlight = MDVTheme(
        id: "solarium-moonlight",
        name: "Solarium Moonlight",
        isDark: true,
        background: Color(rgba: 0x002B36FF),          // base03
        secondaryBackground: Color(rgba: 0x073642FF), // base02
        text: Color(rgba: 0x93A1A1FF),                // base1
        secondaryText: Color(rgba: 0x839496FF),       // base0
        tertiaryText: Color(rgba: 0x657B83FF),        // base00
        heading: Color(rgba: 0xEEE8D5FF),             // base2
        link: Color(rgba: 0x268BD2FF),                // blue
        strong: Color(rgba: 0x93A1A1FF),              // tier 1 (= body) — Besley SemiBold pops on its own; was #C5CDC2 (tier 2) for SF Pro
        border: Color(rgba: 0x0E4753FF),
        divider: Color(rgba: 0x0E4753FF),
        blockquoteBar: Color(rgba: 0xB58900FF),       // Solarized yellow
        sidebarTint: Color(rgba: 0x002B36FF),
        sidebarTintOpacity: 0.32,
        bodyFontFamily: .custom("Besley"),
        paragraphLineSpacingEm: 0.20,
        articleHorizontalPadding: 36,
        articleMaxWidth: 720,
        h1SizeEm: 1.55,
        h2SizeEm: 1.28,
        h3SizeEm: 1.1,
        accent: Color(rgba: 0xB58900FF),              // Solarized yellow
        selectedText: Color(rgba: 0x002B36FF),
        codePalette: .solarizedDarkPalette
    )

    /// Amber-on-black CRT vibe: pure black background, hi-vis amber for headings,
    /// yellow link.
    static let phosphor = MDVTheme(
        id: "phosphor",
        name: "Phosphor",
        isDark: true,
        background: Color(rgba: 0x000000FF),
        secondaryBackground: Color(rgba: 0x141414FF),
        text: Color(rgba: 0xF5F5F5FF),
        secondaryText: Color(rgba: 0xB8B8B8FF),
        tertiaryText: Color(rgba: 0x7A7A7AFF),
        heading: Color(rgba: 0xFFA500FF), // bright amber
        link: Color(rgba: 0xFFD43BFF),    // yellow
        strong: Color(rgba: 0xF5F5F5FF),  // tier 1 (= body); the amber heading is doing all the visual work, body bold doesn't need to compete
        border: Color(rgba: 0x2A2A2AFF),
        divider: Color(rgba: 0x2A2A2AFF),
        blockquoteBar: Color(rgba: 0xFFA500FF),
        sidebarTint: Color(rgba: 0x000000FF),
        sidebarTintOpacity: 0.30,
        smartTypographyAllowed: false,    // CRT terminals printed straight quotes — curling them breaks the era cue
        accent: Color(rgba: 0xFFA500FF),  // amber — leans into the CRT vibe
        selectedText: Color(rgba: 0x000000FF),
        codePalette: .phosphorPalette     // monochrome amber, brightness-only differentiation. No green or red.
    )

    /// Deep navy, mint heading, cream link — a calm low-light palette.
    static let twilight = MDVTheme(
        id: "twilight",
        name: "Twilight",
        isDark: true,
        background: Color(rgba: 0x0A0F14FF),
        secondaryBackground: Color(rgba: 0x121820FF),
        text: Color(rgba: 0xB0B5BCFF),
        secondaryText: Color(rgba: 0x8C9298FF),
        tertiaryText: Color(rgba: 0x5B6168FF),
        heading: Color(rgba: 0x6EBA7FFF), // mint green
        link: Color(rgba: 0xFFD580FF),    // cream/yellow
        strong: Color(rgba: 0xD8DEE9FF),  // tier 2 (between body cool-grey and the mint heading); leaves emphasis hue-neutral instead of borrowing mint
        border: Color(rgba: 0x1E252DFF),
        divider: Color(rgba: 0x1E252DFF),
        blockquoteBar: Color(rgba: 0x6EBA7FFF),
        sidebarTint: Color(rgba: 0x0A0F14FF),
        sidebarTintOpacity: 0.32,
        accent: Color(rgba: 0xFFD580FF),  // cream — the warm side of the palette, matches the link
        selectedText: Color(rgba: 0x0A0F14FF),
        codePalette: .twilightPalette     // pastels: pink-cream keywords, soft mint strings, lilac attributes — matches the navy/mint/cream palette
    )

    /// Light-mode Standard Erin palette: warm cream page, warm dark text, and a
    /// restrained terracotta accent. Typography is normalized by
    /// `applySystemRenderingDefaults()` so this behaves as a color palette.
    static let standardErinLight = MDVTheme(
        id: "standard-erin-light",
        name: "Standard Erin Light",
        isDark: false,
        background: Color(rgba: 0xFBF7E8FF),          // warm cream — gentler than pure white but still standard-density
        secondaryBackground: Color(rgba: 0xF0EAD3FF), // deeper cream for code blocks / table stripes
        text: Color(rgba: 0x2C2A26FF),                // warm dark — not pure black
        secondaryText: Color(rgba: 0x5C584FFF),
        tertiaryText: Color(rgba: 0x8B8576FF),
        heading: Color(rgba: 0x1A1814FF),
        link: Color(rgba: 0x1B4F8AFF),                // deep blue
        strong: Color(rgba: 0x2C2A26FF),
        border: Color(rgba: 0xE0D8BEFF),
        divider: Color(rgba: 0xE0D8BEFF),
        blockquoteBar: Color(rgba: 0xB0623EFF),       // terracotta accent
        sidebarTint: Color(rgba: 0xFBF7E8FF),
        sidebarTintOpacity: 0.55,
        accent: Color(rgba: 0xB0623EFF),              // terracotta
        selectedText: Color(rgba: 0xFFFFFFFF),
        codePalette: .standardErinLightPalette
    )

    /// Dark variant of Standard Erin: deep navy background with warm cream text.
    /// Typography is normalized by `applySystemRenderingDefaults()`.
    static let standardErinDark = MDVTheme(
        id: "standard-erin-dark",
        name: "Standard Erin Dark",
        isDark: true,
        background: Color(rgba: 0x1B2233FF),          // deep navy — not pure black
        secondaryBackground: Color(rgba: 0x252D40FF), // raised navy for code blocks / table stripes
        text: Color(rgba: 0xE5DCC5FF),                // warm cream — not pure white
        secondaryText: Color(rgba: 0xB0A88FFF),
        tertiaryText: Color(rgba: 0x847C6AFF),
        heading: Color(rgba: 0xF0E8CFFF),
        link: Color(rgba: 0xF5C97AFF),                // warm amber
        strong: Color(rgba: 0xE5DCC5FF),              // tier 1 (= body)
        border: Color(rgba: 0x2E3A50FF),
        divider: Color(rgba: 0x2E3A50FF),
        blockquoteBar: Color(rgba: 0xC99A4AFF),       // dusty amber accent
        sidebarTint: Color(rgba: 0x1B2233FF),
        sidebarTintOpacity: 0.32,
        accent: Color(rgba: 0xC99A4AFF),
        selectedText: Color(rgba: 0x1B2233FF),
        codePalette: .standardErinDarkPalette
    )

    static let all: [MDVTheme] = [
        .highContrast,
        .sevilla,
        .charcoal,
        .solariumDaylight,
        .solariumMoonlight,
        .phosphor,
        .twilight,
        .standardErinLight,
        .standardErinDark,
    ]

    static let `default`: MDVTheme = .highContrast

    static func byID(_ id: String) -> MDVTheme {
        all.first(where: { $0.id == id }) ?? .default
    }
}

// MARK: - ThemeManager

/// Codable representation of a user-created theme or an override to a built-in
/// theme. `Color` itself is not Codable, so palette values are stored as RGBA
/// integers and rebuilt into concrete sRGB colors on launch.
private struct StoredTheme: Codable {
    let id: String
    var name: String
    var isDark: Bool
    let isCustom: Bool
    let baseThemeID: String?

    var background: UInt32
    var secondaryBackground: UInt32
    var text: UInt32
    var secondaryText: UInt32
    var tertiaryText: UInt32
    var heading: UInt32
    var link: UInt32
    var strong: UInt32
    var border: UInt32
    var divider: UInt32
    var blockquoteBar: UInt32
    var sidebarTint: UInt32
    var sidebarTintOpacity: Double
    var accent: UInt32
    /// Optional so theme records saved before this field existed still decode.
    var selectedText: UInt32?

    init(theme: MDVTheme, isCustom: Bool, baseThemeID: String?) {
        id = theme.id
        name = theme.name
        self.isDark = theme.isDark
        self.isCustom = isCustom
        self.baseThemeID = baseThemeID
        background = theme.background.rgbaValue
        secondaryBackground = theme.secondaryBackground.rgbaValue
        text = theme.text.rgbaValue
        secondaryText = theme.secondaryText.rgbaValue
        tertiaryText = theme.tertiaryText.rgbaValue
        heading = theme.heading.rgbaValue
        link = theme.link.rgbaValue
        strong = theme.strong.rgbaValue
        border = theme.border.rgbaValue
        divider = theme.divider.rgbaValue
        blockquoteBar = theme.blockquoteBar.rgbaValue
        sidebarTint = theme.sidebarTint.rgbaValue
        sidebarTintOpacity = theme.sidebarTintOpacity
        accent = theme.accent.rgbaValue
        selectedText = theme.selectedText.rgbaValue
    }

    func applying(to base: MDVTheme) -> MDVTheme {
        var theme = base
        theme.id = id
        theme.name = name
        theme.isDark = isDark
        theme.background = Color(rgba: background)
        theme.secondaryBackground = Color(rgba: secondaryBackground)
        theme.text = Color(rgba: text)
        theme.secondaryText = Color(rgba: secondaryText)
        theme.tertiaryText = Color(rgba: tertiaryText)
        theme.heading = Color(rgba: heading)
        theme.link = Color(rgba: link)
        theme.strong = Color(rgba: strong)
        theme.border = Color(rgba: border)
        theme.divider = Color(rgba: divider)
        theme.blockquoteBar = Color(rgba: blockquoteBar)
        theme.sidebarTint = Color(rgba: sidebarTint)
        theme.sidebarTintOpacity = min(max(sidebarTintOpacity, 0), 1)
        theme.accent = Color(rgba: accent)
        if let selectedText {
            theme.selectedText = Color(rgba: selectedText)
        }
        return theme
    }
}

private extension Color {
    var rgbaValue: UInt32 {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .black
        func byte(_ component: CGFloat) -> UInt32 {
            UInt32((min(max(component, 0), 1) * 255).rounded())
        }
        return (byte(color.redComponent) << 24)
            | (byte(color.greenComponent) << 16)
            | (byte(color.blueComponent) << 8)
            | byte(color.alphaComponent)
    }
}

/// Owns the active theme, the editable theme catalog, and typography choices.
/// The selected ID remains an `@AppStorage` preference; custom themes and
/// built-in overrides are encoded as JSON in `UserDefaults`.
final class ThemeManager: ObservableObject {
    /// Sentinel selection meaning "follow the system appearance". Resolves
    /// to High Contrast in light mode, Twilight in dark.
    static let systemID = "system"

    /// Display name for the synthetic System entry in the theme picker.
    static let systemDisplayName = "System"

    private static let storedThemesKey = "mdv_theme_definitions"

    @AppStorage("mdv_theme_id") private var storedID: String = MDVTheme.default.id
    @AppStorage("mdv_font_scale") private var storedFontScale: Double = 1.0
    @AppStorage("mdv_font_override_id") private var storedFontOverrideID: String = MDVFontOption.themeDefaultID

    /// What the user picked — may be `systemID`. Use this for menu
    /// checkmarks; use `current` for actual rendering.
    @Published private(set) var selectedID: String = MDVTheme.default.id
    @Published private(set) var selectedFontID: String = MDVFontOption.themeDefaultID
    @Published private(set) var current: MDVTheme = .default
    @Published private(set) var availableThemes: [MDVTheme] = MDVTheme.all

    /// Persistent zoom multiplier applied on top of the active theme's
    /// `baseFontSize`. 1.0 = theme default. Stepped via `zoomIn` /
    /// `zoomOut` / `resetZoom`; clamped to `[fontScaleMin, fontScaleMax]`.
    @Published var fontScale: Double = 1.0

    /// Zoom step (10%) and floor/ceiling. The floor stops a font from
    /// becoming illegibly small; the ceiling avoids body type that
    /// overflows the column at typical window sizes.
    static let fontScaleStep = 0.10
    static let fontScaleMin  = 0.60
    static let fontScaleMax  = 2.50

    private var appearanceObservation: NSKeyValueObservation?
    private var storedThemes: [StoredTheme] = []
    /// Ephemeral editor value used for live preview. It is deliberately kept
    /// out of `availableThemes` and UserDefaults until the user presses Save.
    private var previewedTheme: MDVTheme?

    init() {
        storedThemes = Self.loadStoredThemes()
        availableThemes = Self.buildCatalog(from: storedThemes)

        let initialThemeID: String
        if storedID == Self.systemID || availableThemes.contains(where: { $0.id == storedID }) {
            initialThemeID = storedID
        } else {
            initialThemeID = MDVTheme.default.id
            storedID = initialThemeID
        }
        let initialFontID = Self.validFontSelection(storedFontOverrideID)
        if initialFontID != storedFontOverrideID {
            storedFontOverrideID = initialFontID
        }
        self.selectedID = initialThemeID
        self.selectedFontID = initialFontID
        self.fontScale = Self.clampScale(storedFontScale)
        self.current = resolve(id: initialThemeID, fontID: initialFontID)
        // KVO on effectiveAppearance: the OS posts when the user toggles
        // dark mode, when scheduled night-shift fires, or when the
        // appearance is forced on a per-window basis. We only re-resolve
        // when the user's selection is "system" — explicit picks are sticky.
        //
        // Use `NSApplication.shared` (non-optional, lazy-init) rather than
        // the global `NSApp` IUO. `NSApp` can be nil at the moment SwiftUI
        // materializes our @StateObject — on macOS 14 specifically we've
        // seen the @StateObject closure fire before NSApp is bound, which
        // crashes the force-unwrap with a Swift _assertionFailure trap.
        appearanceObservation = NSApplication.shared.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            guard let self else { return }
            DispatchQueue.main.async { self.systemAppearanceChanged() }
        }
    }

    /// Pick a concrete theme. Use `setSelection(_:)` with `systemID` for
    /// the follow-the-system option.
    func set(_ theme: MDVTheme) {
        setSelection(theme.id)
    }

    func setSelection(_ id: String) {
        previewedTheme = nil
        let validID = id == Self.systemID || availableThemes.contains(where: { $0.id == id })
            ? id
            : MDVTheme.default.id
        selectedID = validID
        storedID = validID
        current = resolve(id: validID, fontID: selectedFontID)
    }

    func setFontSelection(_ id: String) {
        let validID = Self.validFontSelection(id)
        selectedFontID = validID
        storedFontOverrideID = validID
        if let previewedTheme {
            current = resolve(theme: previewedTheme, fontID: validID)
        } else {
            current = resolve(id: selectedID, fontID: validID)
        }
    }

    func isThemeDefaultFont(_ option: MDVFontOption) -> Bool {
        option.family == resolve(id: selectedID, fontID: MDVFontOption.themeDefaultID).bodyFontFamily
    }

    var themeDefaultFontName: String {
        MDVFontOption.displayName(for: resolve(id: selectedID, fontID: MDVFontOption.themeDefaultID).bodyFontFamily)
    }

    var selectedFontName: String {
        if selectedFontID == MDVFontOption.themeDefaultID {
            return "Theme Default"
        }
        return MDVFontOption.byID(selectedFontID)?.name ?? themeDefaultFontName
    }

    /// The concrete catalog entry being edited. System is synthetic and has no
    /// editable entry of its own because it can resolve to either light or dark.
    var selectedTheme: MDVTheme? {
        guard selectedID != Self.systemID else { return nil }
        return availableThemes.first { $0.id == selectedID }
    }

    var systemResolvedTheme: MDVTheme {
        resolve(id: Self.systemID, fontID: MDVFontOption.themeDefaultID)
    }

    var selectedThemeIsCustom: Bool {
        storedThemes.first(where: { $0.id == selectedID })?.isCustom == true
    }

    func isCustomTheme(_ id: String) -> Bool {
        storedThemes.first(where: { $0.id == id })?.isCustom == true
    }

    func isBuiltInThemeModified(_ id: String) -> Bool {
        storedThemes.contains { $0.id == id && !$0.isCustom }
    }

    var selectedBuiltInIsModified: Bool {
        isBuiltInThemeModified(selectedID)
    }

    /// Shows an editor draft immediately without changing the saved catalog.
    func previewTheme(_ theme: MDVTheme) {
        guard selectedID != Self.systemID, theme.id == selectedID else { return }
        previewedTheme = theme
        current = resolve(theme: theme, fontID: selectedFontID)
    }

    /// Commits an editor draft to the catalog and UserDefaults.
    func saveTheme(_ theme: MDVTheme) {
        guard selectedID != Self.systemID, theme.id == selectedID else { return }
        let isBuiltIn = MDVTheme.all.contains { $0.id == theme.id }
        let existing = storedThemes.first { $0.id == theme.id }
        let baseID = existing?.baseThemeID ?? (isBuiltIn ? theme.id : MDVTheme.default.id)
        let stored = StoredTheme(
            theme: theme,
            isCustom: !isBuiltIn,
            baseThemeID: baseID
        )
        if let storedIndex = storedThemes.firstIndex(where: { $0.id == theme.id }) {
            storedThemes[storedIndex] = stored
        } else {
            storedThemes.append(stored)
        }
        previewedTheme = nil
        persistAndRefreshCatalog()
    }

    /// Reverts the live preview to the last saved catalog value.
    func discardThemePreview() {
        previewedTheme = nil
        current = resolve(id: selectedID, fontID: selectedFontID)
    }

    /// Creates a fresh theme from the app's standard light defaults and makes
    /// it active so its name and colors can be edited immediately.
    @discardableResult
    func createTheme() -> String {
        previewedTheme = nil
        var theme = MDVTheme.default
        theme.id = "custom-\(UUID().uuidString.lowercased())"
        theme.name = uniqueName(startingWith: "New Theme")
        storedThemes.append(StoredTheme(
            theme: theme,
            isCustom: true,
            baseThemeID: MDVTheme.default.id
        ))
        persistAndRefreshCatalog()
        setSelection(theme.id)
        return theme.id
    }

    /// Duplicates the selected theme, including any unsaved-in-source built-in
    /// overrides. When System is selected, the currently resolved light/dark
    /// theme is used as the clone source.
    @discardableResult
    func cloneSelectedTheme() -> String {
        previewedTheme = nil
        let source = selectedTheme ?? current
        var clone = source
        clone.id = "custom-\(UUID().uuidString.lowercased())"
        clone.name = uniqueName(startingWith: "\(source.name) Copy")

        let sourceRecord = storedThemes.first { $0.id == source.id }
        let baseID = sourceRecord?.baseThemeID
            ?? (MDVTheme.all.contains(where: { $0.id == source.id }) ? source.id : MDVTheme.default.id)
        storedThemes.append(StoredTheme(
            theme: clone,
            isCustom: true,
            baseThemeID: baseID
        ))
        persistAndRefreshCatalog()
        setSelection(clone.id)
        return clone.id
    }

    /// Removes the saved override for a built-in theme. Custom themes do not
    /// have a catalog default and therefore cannot be reset this way.
    func resetSelectedBuiltInTheme() {
        guard selectedBuiltInIsModified else { return }
        previewedTheme = nil
        storedThemes.removeAll { $0.id == selectedID && !$0.isCustom }
        persistAndRefreshCatalog()
    }

    /// Deletes the selected custom theme and falls back to the default built-in
    /// theme. Built-ins are protected by both this guard and the editor UI.
    @discardableResult
    func deleteSelectedCustomTheme() -> Bool {
        guard selectedThemeIsCustom else { return false }
        let deletedID = selectedID
        previewedTheme = nil
        storedThemes.removeAll { $0.id == deletedID && $0.isCustom }
        selectedID = MDVTheme.default.id
        storedID = selectedID
        persistAndRefreshCatalog()
        return true
    }

    func zoomIn()    { setFontScale(fontScale + Self.fontScaleStep) }
    func zoomOut()   { setFontScale(fontScale - Self.fontScaleStep) }
    func resetZoom() { setFontScale(1.0) }

    private func setFontScale(_ s: Double) {
        let clamped = Self.clampScale(s)
        // Round to one decimal so repeated +/− don't accrue float drift
        // (1.0 + 0.1 + 0.1 ≠ 1.2 exactly otherwise).
        let snapped = (clamped * 10).rounded() / 10
        guard snapped != fontScale else { return }
        fontScale = snapped
        storedFontScale = snapped
    }

    private static func clampScale(_ s: Double) -> Double {
        min(max(s, fontScaleMin), fontScaleMax)
    }

    private static func validFontSelection(_ id: String) -> String {
        if id == MDVFontOption.themeDefaultID || MDVFontOption.byID(id) != nil {
            return id
        }
        return MDVFontOption.themeDefaultID
    }

    private func systemAppearanceChanged() {
        guard selectedID == Self.systemID else { return }
        let resolved = resolve(id: Self.systemID, fontID: selectedFontID)
        if resolved != current { current = resolved }
    }

    private func resolve(id: String, fontID: String) -> MDVTheme {
        resolve(theme: resolveTheme(id: id), fontID: fontID)
    }

    private func resolve(theme source: MDVTheme, fontID: String) -> MDVTheme {
        var theme = source
        theme.applySystemRenderingDefaults()
        if fontID != MDVFontOption.themeDefaultID, let option = MDVFontOption.byID(fontID) {
            theme.bodyFontFamily = option.family
            theme.baseFontSize += option.baseFontSizeAdjustment
        }
        return theme
    }

    private func resolveTheme(id: String) -> MDVTheme {
        let resolvedID: String
        if id == Self.systemID {
            resolvedID = Self.systemIsDark() ? MDVTheme.twilight.id : MDVTheme.highContrast.id
        } else {
            resolvedID = id
        }
        return availableThemes.first(where: { $0.id == resolvedID }) ?? .default
    }

    private static func systemIsDark() -> Bool {
        // NSApplication.shared (not NSApp) — see init() comment.
        let match = NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
        return match == .darkAqua
    }

    private func uniqueName(startingWith base: String) -> String {
        let existing = Set(availableThemes.map { $0.name.lowercased() })
        guard existing.contains(base.lowercased()) else { return base }
        var suffix = 2
        while existing.contains("\(base) \(suffix)".lowercased()) {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    private func persistAndRefreshCatalog() {
        if let data = try? JSONEncoder().encode(storedThemes) {
            UserDefaults.standard.set(data, forKey: Self.storedThemesKey)
        }
        availableThemes = Self.buildCatalog(from: storedThemes)
        current = resolve(id: selectedID, fontID: selectedFontID)
    }

    private static func loadStoredThemes() -> [StoredTheme] {
        guard let data = UserDefaults.standard.data(forKey: storedThemesKey),
              let decoded = try? JSONDecoder().decode([StoredTheme].self, from: data)
        else { return [] }

        let builtInIDs = Set(MDVTheme.all.map(\.id))
        var seen: Set<String> = []
        return decoded.filter { stored in
            guard stored.id != systemID, seen.insert(stored.id).inserted else { return false }
            return stored.isCustom ? !builtInIDs.contains(stored.id) : builtInIDs.contains(stored.id)
        }
    }

    private static func buildCatalog(from storedThemes: [StoredTheme]) -> [MDVTheme] {
        var overrides: [String: StoredTheme] = [:]
        for stored in storedThemes where !stored.isCustom {
            overrides[stored.id] = stored
        }
        let builtIns = MDVTheme.all.map { theme in
            overrides[theme.id]?.applying(to: theme) ?? theme
        }
        let custom = storedThemes.compactMap { stored -> MDVTheme? in
            guard stored.isCustom else { return nil }
            let base = MDVTheme.byID(stored.baseThemeID ?? MDVTheme.default.id)
            return stored.applying(to: base)
        }
        return builtIns + custom
    }
}
