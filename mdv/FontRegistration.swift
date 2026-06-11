import Foundation
import CoreText

/// Bundled fonts registered into the process-local font space at app launch.
/// We don't install fonts on the user's system — these live in
/// `mdv.app/Contents/Resources/` and disappear when the app exits.
enum FontRegistration {
    /// Bundled font files registered process-locally for the native shell and
    /// exposed to WebKit through `@font-face` in the renderer CSS.
    private static let bundledFonts = [
        "Alegreya-Regular.otf",
        "Alegreya-Italic.otf",
        "Alegreya-Medium.otf",
        "Alegreya-Bold.otf",
        "Alegreya-BoldItalic.otf",
        "Alegreya-ExtraBold.otf",
        "Besley-Regular.otf",
        "Besley-Italic.otf",
        "Besley-SemiBold.otf",
        "Besley-SemiBoldItalic.otf",
        "Besley-Bold.otf",
        "Besley-BoldItalic.otf",
        "et-book-roman-line-figures.ttf",
        "et-book-display-italic-old-style-figures.ttf",
        "et-book-semi-bold-old-style-figures.ttf",
        "et-book-bold-line-figures.ttf",
    ]

    static func registerBundledFonts() {
        for file in bundledFonts {
            let name = (file as NSString).deletingPathExtension
            let ext = (file as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
                NSLog("[mdv] missing bundled font: \(file)")
                continue
            }
            var error: Unmanaged<CFError>?
            let ok = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
            if !ok, let e = error?.takeRetainedValue() {
                // Already-registered errors are benign on relaunch in the same
                // session; log and move on.
                NSLog("[mdv] register \(file): \(e)")
            }
        }
    }
}
