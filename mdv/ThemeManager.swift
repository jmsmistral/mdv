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
    /// Baseline article type size before the reading-font adjustment and zoom.
    var baseFontSize: CGFloat = 16

    // MARK: Interactive accent

    /// Used for selection and interactive controls.
    var accent: Color = .accentColor
    /// Foreground used when a sidebar or inspector row is painted with `accent`.
    /// Bright accents need dark text while deep accents need a light
    /// foreground, so this is an independently editable palette slot.
    var selectedText: Color = .white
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

// MARK: - Catalog

extension MDVTheme {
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
        selectedText: Color(rgba: 0xFFFFFFFF)
    )

    /// Dark grey-blue palette for technical reading.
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
        accent: Color(rgba: 0x2E7AEBFF),              // muted GitHub blue — calmer than system .accentColor for in-viewer affordances
        selectedText: Color(rgba: 0xFFFFFFFF)
    )

    /// Ethan Schoonover's Solarized Light palette.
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
        accent: Color(rgba: 0xCB4B16FF),              // Solarized orange — matches blockquoteBar
        selectedText: Color(rgba: 0xFFFFFFFF)
    )

    /// Warm parchment and azulejo blue.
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
        accent: Color(rgba: 0xB0623EFF),              // terracotta
        selectedText: Color(rgba: 0xFFFFFFFF)
    )

    /// Solarized Dark with a yellow accent and blockquote bar.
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
        accent: Color(rgba: 0xB58900FF),              // Solarized yellow
        selectedText: Color(rgba: 0x002B36FF)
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
        accent: Color(rgba: 0xFFA500FF),  // amber — leans into the CRT vibe
        selectedText: Color(rgba: 0x000000FF)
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
        selectedText: Color(rgba: 0x0A0F14FF)
    )

    /// Warm cream and terracotta.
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
        selectedText: Color(rgba: 0xFFFFFFFF)
    )

    /// Dark variant of Standard Erin: deep navy background with warm cream text.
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
        selectedText: Color(rgba: 0x1B2233FF)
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

/// Persisted custom palette. Older records can also represent built-in
/// overrides. `Color` itself is not Codable, so palette values are stored as RGBA
/// integers and rebuilt into concrete sRGB colors on launch.
private struct StoredTheme: Codable {
    var id: String
    var name: String
    var isDark: Bool
    var isCustom: Bool
    var baseThemeID: String?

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

    init(theme: MDVTheme, baseThemeID: String?) {
        id = theme.id
        name = theme.name
        self.isDark = theme.isDark
        self.isCustom = true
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

    var theme: MDVTheme {
        var theme = MDVTheme.byID(baseThemeID ?? MDVTheme.default.id)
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
/// The selected ID is an `@AppStorage` preference. Custom themes are encoded
/// as JSON in `UserDefaults`.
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
    @Published private(set) var customThemes: [MDVTheme] = []
    private var availableThemes: [MDVTheme] { MDVTheme.all + customThemes }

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
        migrateBuiltInOverrides()
        customThemes = storedThemes.map(\.theme)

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

    /// System resolves dynamically and has no concrete catalog entry of its own.
    var selectedTheme: MDVTheme? {
        guard selectedID != Self.systemID else { return nil }
        return availableThemes.first { $0.id == selectedID }
    }

    var systemResolvedTheme: MDVTheme {
        resolve(id: Self.systemID, fontID: MDVFontOption.themeDefaultID)
    }

    var selectedThemeIsCustom: Bool {
        customThemes.contains { $0.id == selectedID }
    }

    var selectedThemeToDuplicate: MDVTheme? {
        selectedID == Self.systemID ? systemResolvedTheme : selectedTheme
    }

    /// Shows an editor draft immediately without changing the saved catalog.
    func previewTheme(_ theme: MDVTheme) {
        guard selectedThemeIsCustom, theme.id == selectedID else { return }
        previewedTheme = theme
        current = resolve(theme: theme, fontID: selectedFontID)
    }

    /// Commits an editor draft to the catalog and UserDefaults.
    func saveTheme(_ theme: MDVTheme) {
        guard theme.id == selectedID,
              let index = storedThemes.firstIndex(where: { $0.id == selectedID })
        else { return }
        storedThemes[index] = StoredTheme(
            theme: theme,
            baseThemeID: storedThemes[index].baseThemeID
        )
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
            baseThemeID: MDVTheme.default.id
        ))
        persistAndRefreshCatalog()
        setSelection(theme.id)
        return theme.id
    }

    /// System supplies the concrete palette for the current macOS appearance.
    @discardableResult
    func cloneSelectedTheme() -> String? {
        guard let source = selectedThemeToDuplicate else { return nil }
        previewedTheme = nil
        var clone = source
        clone.id = "custom-\(UUID().uuidString.lowercased())"
        clone.name = uniqueName(startingWith: "\(source.name) Copy")

        let sourceRecord = storedThemes.first { $0.id == source.id }
        let baseID = sourceRecord?.baseThemeID
            ?? (MDVTheme.all.contains(where: { $0.id == source.id }) ? source.id : MDVTheme.default.id)
        storedThemes.append(StoredTheme(
            theme: clone,
            baseThemeID: baseID
        ))
        persistAndRefreshCatalog()
        setSelection(clone.id)
        return clone.id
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
        let existing = Set((MDVTheme.all.map(\.name) + storedThemes.map(\.name)).map { $0.lowercased() })
        guard existing.contains(base.lowercased()) else { return base }
        var suffix = 2
        while existing.contains("\(base) \(suffix)".lowercased()) {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    private func persistAndRefreshCatalog() {
        persistStoredThemes()
        customThemes = storedThemes.map(\.theme)
        current = resolve(id: selectedID, fontID: selectedFontID)
    }

    private func persistStoredThemes() {
        if let data = try? JSONEncoder().encode(storedThemes) {
            UserDefaults.standard.set(data, forKey: Self.storedThemesKey)
        }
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

    private func migrateBuiltInOverrides() {
        let indices = storedThemes.indices.filter { !storedThemes[$0].isCustom }
        guard !indices.isEmpty else { return }
        for index in indices {
            let builtIn = MDVTheme.byID(storedThemes[index].id)
            var copy = storedThemes[index]
            copy.id = "custom-\(UUID().uuidString.lowercased())"
            copy.isCustom = true
            copy.baseThemeID = builtIn.id
            if copy.name == builtIn.name {
                copy.name = uniqueName(startingWith: "\(builtIn.name) Copy")
            }
            storedThemes[index] = copy
            if storedID == builtIn.id { storedID = copy.id }
        }
        persistStoredThemes()
    }
}
