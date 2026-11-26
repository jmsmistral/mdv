# mdv Architecture

This document describes the current technical shape of `mdv`: a SwiftUI macOS
Markdown viewer oriented around a single personal wiki directory.

## Overview

`mdv` is a Swift Package Manager executable that is assembled into a native
macOS `.app` bundle by `build.sh`. The main executable target is `mdv`; resources
such as `Info.plist`, fonts, bundled web renderer assets, help content, the
command-line helper, and the app icon are copied into the bundle during
assembly.

At runtime, the app keeps one wiki directory open at a time. The selected
directory is scanned recursively for Markdown files. The sidebar displays the
documents, global search queries the indexed contents of those files, and the
main pane renders the selected Markdown document.

## Runtime Model

The SwiftUI app entry point is `mdv/mdvApp.swift`.

Top-level state objects:

- `WikiManager`: selected wiki root and scanned Markdown documents.
- `BookmarksManager`: bookmarks filtered to the active wiki root.
- `ThemeManager`: active theme and font scaling.

`mdvApp` also owns app-level settings through `@AppStorage`, including smart
typography, remote image loading, and sidebar collapse state. Menu commands are
bridged into the view layer with `NotificationCenter` notifications.

`ContentView` is the main application surface. It owns view-local state for:

- selected document;
- raw Markdown text;
- table of contents;
- document-local find;
- wiki-wide search UI;
- image preview overlay;
- navigation stacks;
- current scroll anchor;
- bookmark and placeholder navigation;
- external editor settings;
- file watching.

The app is primarily single-window. Open-file events from LaunchServices are
routed to the active window through notifications.

## Wiki Directory Management

`mdv/WikiManager.swift` owns the wiki root and document list.

Responsibilities:

- restore the previously opened directory from `UserDefaults`;
- validate that the saved directory still exists and is readable;
- recursively scan for Markdown documents;
- skip hidden files;
- sort documents by relative path;
- remember the last selected document path;
- expose helpers for root-scoped path checks.

Supported Markdown extensions:

```text
md, markdown, mdown, mkd
```

When a Markdown file is opened directly, `ContentView` opens that file's parent
directory as the wiki root and selects the file.

The toolbar `+` action and `Command-N` present an `NSSavePanel` rooted at the
active document's directory (or the wiki root). The chosen destination must
remain inside the active wiki and use a supported Markdown extension. After mdv
creates the empty file, it refreshes the wiki index, selects the new document,
and opens it in the configured external editor. If no editor has been selected,
mdv presents its existing editor picker first. `Command-O` remains the separate
action for changing the active wiki folder.

The wiki sidebar can present `WikiManager.documents` in two forms. Flat mode
uses the scanned list directly and shows each document's parent path. Tree mode
derives a hierarchy through `WikiTreeNode`, then flattens its currently expanded
portion into explicit list rows. It includes directories that lead to scanned
Markdown documents and preserves the same `WikiDocument`-based selection
binding used by flat mode. Explicit directory rows make the chevron, folder
icon, name, and remaining row width a single disclosure target. The toolbar
toggle's choice is stored in `UserDefaults`, while disclosure expansion is
view-local.

Each draggable pane divider uses an AppKit view to register the resize cursor
and measure pointer movement in window coordinates from the start of the drag.
The wiki sidebar's collapse button sits above that view.

File rows in both layouts and in wiki search results share their Finder and
clipboard actions in `ContentView`. **Copy** writes the clicked file's URL
to `NSPasteboard.general` as an `NSURL` for file transfers. **Copy path**
writes its absolute path as plain text.

The sidebar list is wrapped in `ScrollViewReader`. When a document is restored,
selected through navigation, or revealed after switching sidebar modes,
`ContentView` scrolls its tagged row into view. In tree mode it first derives
the document's cumulative ancestor directory IDs through `WikiTreeNode`, unions
them into the view-local disclosure set, and waits one layout pass before
scrolling to the newly materialized selected row. Manual disclosure remains
available after that reveal.

## Persistence

`mdv/Database.swift` provides the single shared SQLite store at:

```text
~/Library/Application Support/mdv/mdv.db
```

The database uses WAL mode and a serialized SQLite connection
(`SQLITE_OPEN_FULLMUTEX`). Work that can be asynchronous is dispatched through a
utility queue.

Schema areas:

- `articles`: indexed Markdown documents.
- `articles_fts`: FTS5 virtual table for wiki search.
- `bookmarks`: persistent bookmark anchors.
- `scroll_positions`: per-file last-read anchors.
- `meta`: schema versioning.

Search indexing is root-scoped. When a wiki directory is opened or refreshed,
`ContentView.indexWikiDocuments()` calls `Database.replaceSearchIndex(paths:)`
with the active wiki document paths. Wiki search then restricts queries to those
paths. The FTS index includes both Markdown body content and Markdown filenames,
with filename matches weighted higher for ranking.

## Search

There are two search modes:

- Document find: local matching in the currently rendered Markdown document.
- Wiki search: SQLite FTS5 search across files in the active wiki directory.

The renderer wraps each document-find match in a `mark` and gives the active
match the `mdv-mark-current` class. In prose, CSS paints the fill and edge on
each wrapped fragment of the mark. Fenced code uses a two-pixel ring on the
enclosing `pre` when it contains a match. These paint effects preserve text
wrapping and block spacing. PDF export suppresses both highlights.

Wiki search results include the filename, a snippet, and the path. Opening a hit
selects the document, loads it, and activates document find using the same query
so the matched content is visible in context.

While wiki search is focused, `Control-J` and `Control-K` move the highlighted
result down and up. Return opens the highlighted result and keeps wiki search
active so the user can continue walking the result list. The opened document's
local find query is seeded from the wiki query, and `Control-N` / `Control-P`
move through local matches without taking focus away from wiki search. Opening
another wiki result resets local find navigation to the first in-file match.
Search-result openings intentionally bypass saved scroll restoration for that
document so the first local match, not the last reading position, determines the
landing viewport.

Built-in help is materialized as a Markdown file under Application Support and
opened through the same renderer as wiki documents. Before Help.md replaces the
active wiki root, `ContentView` records the current wiki root, selected file, and
top-visible block. `Command-H` from Help.md restores that snapshot.

Browser-style Back and Forward use `Command-H` and `Command-L`, with matching
navigation-toolbar chevrons whose enabled state follows the in-memory stacks
and the special Help return snapshot. Because `Command-H` is normally macOS's
Hide shortcut, `mdvApp` replaces the standard application-visibility command
group: Hide remains in the application menu without a key equivalent, while
Hide Others retains `Option-Command-H`.

## Bookmarks

`mdv/BookmarksManager.swift` manages bookmark state and delegates persistence to
`Database`.

Bookmarks are scoped to the active wiki directory. A bookmark outside the current
wiki is not shown and cannot be added through the UI. The first five bookmarks in
the scoped list are exposed as `Command-1` through `Command-5`.

Each bookmark stores:

- absolute file path;
- title;
- sort order;
- created timestamp;
- block index;
- block fingerprint.

Bookmark and placeholder jumps select an existing `WikiDocument` within the
active root instead of using the external-file opening path, which replaces
the root with the file's parent directory. This preserves the full document
list, bookmark scope, search index, and navigation history. Jumps close wiki
search and increment an explicit sidebar reveal request so even a same-file
jump expands collapsed ancestors and scrolls the selected row into view.
After resolving the block anchor, the jump also requests a table-of-contents
reveal for its nearest preceding heading and clears the heading filter. A
`ScrollViewReader` scrolls to that heading after layout, with a document path
and request ID guard against stale navigation. This handles repeated same-file
jumps without coupling TOC scrolling to layout-driven visible-block state.

The block fingerprint is generated from normalized block text. It lets the app
relocate bookmarks after small edits that shift block indices.

`Command-0` placeholder navigation is intentionally transient and owned by
`ContentView`, not `BookmarksManager`.

## Scroll Restoration

`mdvApp.init` sets `AppleShowScrollBars` to `WhenScrolling` in the process's
volatile argument domain before creating any views. AppKit lists, SwiftUI
scroll views, and WebKit use native overlay scrollbars that fade after scrolling.

Scroll positions are stored per file in the `scroll_positions` table. A saved
position includes:

- top-visible block index;
- block fingerprint;
- file modification time.

If the file modification time differs when restoring, the saved anchor is treated
as stale and the document falls back to the top rather than restoring to a
possibly incorrect location.

## Markdown Rendering

The native SwiftUI shell delegates the article body to `MarkdownWebView`, a
bundled `WKWebView` renderer. `ContentView` still owns document loading,
navigation, search state, bookmarks, table of contents data, themes, and file
watching. The web renderer receives the raw Markdown, parsed mdv block list,
theme colors, font scale, current document path, wiki root, and remote-image
setting through a Swift-to-JavaScript payload.

`MarkdownWebView.Coordinator` installs a window-local keyboard monitor while
the article owns keyboard focus. Plain `j` and `k` events are translated into
Down Arrow and Up Arrow events before WebKit handles them, so Vim-style
scrolling inherits WebKit's native arrow-key distance, repeat, and acceleration.
Modified shortcuts and keys typed into native search fields remain unchanged.
Escape dismisses the document-find bar, wiki search, and table-of-contents
filter, then increments an article-focus request passed to `MarkdownWebView`.
The coordinator fulfills a new request asynchronously by making its web view
the window's first responder after SwiftUI removes the transient search fields.
It also applies focus once when the renderer initially loads. A main-window
local Escape monitor ensures the return-to-article action does not depend on
the current native control forwarding `cancelOperation` through SwiftUI; sheets
and other windows remain outside that monitor.

While the article owns keyboard focus, `Shift-[` and `Shift-]` call back into
`ContentView` to navigate backward and forward through level-1 headings. The
navigation uses the same smooth-scroll and temporary TOC-selection lock as a
TOC click. Its cyclic index uses the pending locked target during rapid repeats
and wraps between the first and last top-level heading.

Bundled web assets live under `mdv/WebAssets/` and are copied into
`build/mdv.app/Contents/Resources/WebAssets` by `build.sh`.

Core rendering dependencies:

- WebKit for the article surface.
- MathJax 3 SVG output for TeX/LaTeX math.
- `markdown-it` for Markdown parsing.
- DOMPurify for sanitized raw HTML support.
- Highlight.js for fenced code blocks.
- Mermaid for fenced `mermaid` diagrams.

`renderer.js` renders one wrapper per parsed mdv block:

```html
<section class="mdv-block" id="block-N" data-block-index="N">...</section>
```

Those stable block wrappers preserve existing native behaviors. JavaScript
reports the top visible block back to Swift for scroll persistence and bookmark
creation. Swift can call back into JavaScript to scroll to a block for
bookmarks, placeholders, search results, table-of-contents clicks, restored
scroll positions, and same-document heading links.

The table of contents maps each reported top block to its nearest preceding
heading rather than requiring the viewport block itself to be a heading. During
a TOC-initiated smooth scroll, `ContentView` temporarily pins the clicked row so
intermediate observer callbacks cannot replace or clear its selection.

Markdown links are intercepted by the Swift shell. Relative Markdown links are
resolved against the current document directory, while leading-slash Markdown
links fall back to the active wiki root when they are not valid filesystem
paths. Existing Markdown targets inside the active wiki open in mdv; missing or
outside-wiki Markdown links show a transient in-app notice instead of leaving
the app. Existing non-Markdown local files still open through macOS.

### Math

Math is tokenized on the web side before Markdown parsing, then restored as
MathJax delimiters after Markdown has produced sanitized HTML. This protects
backslashes, underscores, asterisks, and percent signs inside formulas from
Markdown interpretation. The prose math tokenizer explicitly bypasses fenced
blocks. `math`/`tex`/`latex` fences are handled by the fence renderer, while all
other fence contents—including dollar signs and TeX-looking strings—remain
literal code.

Supported inline math syntax:

- `$...$`
- `\(...\)`
- GitHub's dollar-backtick syntax
- same-line `$$...$$` for existing GitHub-style inline notes

Supported display math syntax:

- `$$...$$` as a block
- `\[...\]`
- fenced code blocks with `math`, `tex`, or `latex`

Custom mdv display fences are not supported. The intended authoring style
matches GitHub Markdown math.

MathJax renders formulas to SVG. Inline formulas keep their natural width inside
text, and display formulas are placed in horizontal overflow containers so wide
formulas scroll instead of being compressed, wrapped, or clipped by the article
column.

### Code Blocks

Fenced code blocks are highlighted in the web renderer with bundled
Highlight.js. `renderer.js` special-cases `math`/`tex`/`latex` fences as display
math and `mermaid` fences as Mermaid diagrams. The checked-in Highlight.js
bundle exposes its browser API through an ES-module-style `default` export;
`renderer.js` resolves that shape (with direct-global fallbacks) once at
startup. Highlighting happens during markdown-it fence rendering only. Failures
fall back to escaped code and cannot prevent the subsequent MathJax pass.

Every fence renderer result is wrapped in an `.mdv-fenced-block` container with
a top-right copy control that is revealed on hover or keyboard focus. The
renderer keeps each fence's original `token.content` in memory rather than
recovering text from highlighted or typeset HTML. Clicking the control sends a
`copyText` message through the existing WebKit bridge;
`MarkdownWebView.Coordinator` writes that source to `NSPasteboard` and the
renderer temporarily replaces the copy glyph with a green success check. The
same path applies to source, plaintext, unknown-language, math, and Mermaid
fences.

### Images

Markdown image URLs are resolved by `renderer.js` using the current document
directory and wiki root from Swift. Local images are rewritten to the custom
`mdv-file://` scheme and served by `MDVFileSchemeHandler`.

Behavior:

- relative paths resolve against the current Markdown file's parent directory;
- local file images render only when they are under the active wiki root or
  current document directory;
- data URIs are supported;
- remote images are blocked by default;
- remote image loading can be enabled from the View menu;
- clicking a rendered image opens a full-window preview overlay;
- Escape or clicking outside the image closes the overlay.

### PDF Export

The export toolbar button sits immediately after Bookmark and targets only the
active wiki document. `ContentView` obtains a destination through `NSSavePanel`,
then sends a path-bound, one-shot request into `MarkdownWebView`. Help and empty
documents cannot be exported, and the button stays disabled while a request is
active.

The coordinator queues the request until `renderer.js` reports the current
render ready. Renderer readiness includes both MathJax and Mermaid; export
preparation additionally waits for bundled fonts and for rendered images to
load or reach a bounded timeout. A temporary `mdv-exporting` body class removes
copy controls and transient hover/find backgrounds without changing the active
theme or article layout. The coordinator invokes this asynchronous preparation
through `WKWebView.callAsyncJavaScript`, which awaits the renderer Promise and
bridges only its resolved geometry dictionary back to Swift. It passes that
rectangle to `WKWebView.createPDF`, producing one continuous PDF page at the
current viewer width. The class is removed after capture, and `ContentView`
writes the returned data atomically.

Each request retains the source document path. If navigation changes the active
page during preparation or capture, the coordinator discards the result and
reports an error rather than writing a PDF for the wrong document. Rendering,
geometry, WebKit, and filesystem failures are surfaced through a native alert.

## File Watching

`FileWatcher` in `ContentView.swift` watches the currently selected Markdown file
with FSEvents. It observes the parent directory with file events enabled so that
atomic-save editors are handled correctly.

When the watched file changes, `ContentView` reloads the current document and
keeps the rendered content in sync with disk.

Directory membership changes are not watched continuously. The user refreshes
the wiki manually with the sidebar refresh button or menu/toolbar action.

## Themes and Typography

`mdv/ThemeManager.swift` defines `MDVTheme` values, the editable theme catalog,
the selectable font catalog, and app-level typography configuration. Themes are
color palettes. Before a theme is exposed for rendering, `ThemeManager`
normalizes typography and article layout to the System reference so changing
themes does not reflow the document. Themes control:

- document background and text colors;
- sidebar tint;
- the selected-row foreground paired with the accent color in the wiki sidebar
  and document inspector;
- code highlighting palette;
- smart typography eligibility through the normalized System reference.

The palette toolbar button opens a temporary right-side theme editor instead of
a popover. It takes visual precedence over the table-of-contents/bookmarks
inspector, so only one right panel is displayed at a time; closing it restores
the document inspector when that inspector was already enabled. The editor has
a radio-style catalog and live controls for the theme name, light/dark
appearance, primary document colors, sidebar tint, and tint opacity.
Theme Details groups colors under Navigation & selection, Shared surfaces & text,
and Article accents. Both wiki list layouts keep native list selection for keyboard
navigation and context menus. The selected file draws the theme's accent behind
its selected-text color even while another pane has focus. Search results, active
table-of-contents entries, bookmarks, and placeholders use the same color pair.

`ControlFeedback.swift` provides local hover feedback for app buttons, file rows,
and editor controls. The overlay follows the light or dark appearance, respects
Reduce Motion, and ignores pointer events. Native menus and dialogs use macOS
interaction feedback. The fenced-block copy button uses the renderer's theme colors.
While the theme editor is visible, a local AppKit key monitor intercepts Escape
only when the shared `NSColorPanel` is open. It closes that floating panel and
otherwise leaves the app's normal Escape responder chain unchanged.

`ContentView` owns an editor draft and its saved baseline. Draft mutations call
`ThemeManager.previewTheme(_:)`, which updates `current` for live rendering but
does not modify the catalog or `UserDefaults`. Save commits the full draft;
switching themes, closing the editor, replacing it with the document inspector,
or invoking another catalog action first presents Save, Discard, and Cancel
choices when the draft is dirty.

The catalog displays System, the read-only palettes in `MDVTheme.all`, and a
separate Custom themes section. The catalog header holds Create and Duplicate.
Create starts from High Contrast. Duplicate selects a new editable copy of
the selected palette, using the current macOS palette for System. The details
controls and Save are enabled for editing custom themes only. Deleting a
custom theme requires confirmation and returns selection to High Contrast.

Custom palettes have UUID-based IDs and are stored as RGBA JSON under
`mdv_theme_definitions`. When older preferences contain a built-in override,
`ThemeManager` moves its saved palette into a custom theme and updates
`mdv_theme_id` if that override was selected. The built-in row displays the
original palette. Subsequent launches reuse the custom ID.

`MarkdownWebView` separates document render identity from theme identity.
Palette-only edits call `renderer.updateTheme(...)` to update CSS variables
without reparsing Markdown or rerunning MathJax. Strong-text and blockquote-bar
colors are included in that payload alongside the existing renderer colors.

The rendered article width, padding, body font, heading weights, heading scale,
and block spacing are stable across themes.

Font selection is a persisted global override managed by `ThemeManager`. The
toolbar font menu can either follow the active theme default or select a
specific bundled/system body font. The current selectable fonts are System,
Besley, Alegreya, and ET Book. Alegreya applies a small base-size adjustment so
its perceived size lines up with the other reading fonts. Font scaling is also
managed by `ThemeManager` and exposed through the View menu.

Bundled fonts are registered at app startup by `FontRegistration` and exposed to
the web renderer through local `@font-face` rules.

## App Icon

`MDV.png` is the source image for the app icon. `scripts/make_icon.swift`
generates a complete `.iconset` and packages it with `iconutil`.

The generated icon is:

```text
mdv/AppIcon.icns
```

`build.sh` copies that file into:

```text
build/mdv.app/Contents/Resources/AppIcon.icns
```

The generator currently draws the source artwork at `86%` of the icon canvas so
it visually aligns better with standard macOS Dock icons while preserving the
source image's alpha channel.

## Build Pipeline

Primary build targets are defined in `Makefile`.

Development build:

```sh
make build
```

This runs:

```sh
./build.sh debug
```

`build.sh` performs:

1. `swift build -c debug`.
2. Locates the built `mdv` executable.
3. Creates `build/mdv.app`.
4. Copies executable, `Info.plist`, icon, fonts, syntax query files, CLI helper,
   and help document.
5. Applies ad-hoc code signing.

Renderer regression check:

```sh
make test
```

This runs `scripts/test_renderer.js` in Node without third-party test packages.
The smoke test loads the actual bundled Highlight.js and `renderer.js`, then
asserts that mixed display math, plaintext/Python/unknown fences, and literal
math-like fence content complete the MathJax stage successfully. It also checks
that every fence receives a hover copy control, copying returns the original
unhighlighted source, and the copied state resets after its green success cue.
PDF assertions cover Mermaid-inclusive readiness, full-document geometry, clean
export styling, and restoration of normal renderer state after capture.

Release build:

```sh
make release
```

Install:

```sh
make install
```

This copies the built app into `/Applications`, registers LaunchServices, and
installs the command-line symlink.

For development, prefer using `build/mdv.app` directly so the installed app is
not replaced.

## Command-Line Helper

`bin/mdv` locates `mdv.app` in this order:

1. `MDV_APP` environment variable.
2. `/Applications/mdv.app`.
3. `~/Applications/mdv.app`.
4. `build/mdv.app` relative to the repository.
5. Spotlight lookup by bundle identifier.

It can launch the app, open files, read Markdown from stdin into a temporary
file, and print the bundle version.

## Data and User Defaults

Important persisted locations and keys:

- SQLite DB: `~/Library/Application Support/mdv/mdv.db`.
- Materialized help file: `~/Library/Application Support/mdv/Help.md`.
- Last wiki root: `mdv_wiki_root_path`.
- Last selected wiki document: `mdv_wiki_selected_path`.
- Smart typography: `mdv_smart_typography`.
- Remote images: `mdv_load_remote_images`.
- Active theme: `mdv_theme_id`.
- Custom themes: `mdv_theme_definitions`.
- Sidebar collapse state: `mdv_sidebar_collapsed`.
- Sidebar document layout: `mdv_sidebar_display_mode` (`flat` or `tree`).
- Bookmark pane layout: `mdv_bookmarks_height`,
  `mdv_bookmarks_expanded`.

## Development Notes

- Read `README.md`, `ARCHITECTURE.md`, and `AGENTS.md` before starting a
  development session.
- Keep documentation current when behavior, dependencies, build steps, or major
  implementation boundaries change.
- Prefer scoped changes that follow the existing SwiftUI state model.
- Avoid writing state from `.onChange` handlers in ways that can create
  SwiftUI transaction loops. See `AGENTS.md` for the specific project warning.
