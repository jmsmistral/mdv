# mdv Architecture

This document describes the current technical shape of `mdv`: a SwiftUI macOS
Markdown viewer oriented around a single personal wiki directory.

## Overview

`mdv` is a Swift Package Manager executable that is assembled into a native
macOS `.app` bundle by `build.sh`. The main executable target is `mdv`; resources
such as `Info.plist`, fonts, syntax queries, help content, the command-line
helper, and the app icon are copied into the bundle during assembly.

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
paths.

## Search

There are two search modes:

- Document find: local matching in the currently rendered Markdown document.
- Wiki search: SQLite FTS5 search across files in the active wiki directory.

Wiki search results include the filename, a snippet, and the path. Opening a hit
selects the document, loads it, and activates document find using the same query
so the matched content is visible in context.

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

The block fingerprint is generated from normalized block text. It lets the app
relocate bookmarks after small edits that shift block indices.

`Command-0` placeholder navigation is intentionally transient and owned by
`ContentView`, not `BookmarksManager`.

## Scroll Restoration

Scroll positions are stored per file in the `scroll_positions` table. A saved
position includes:

- top-visible block index;
- block fingerprint;
- file modification time.

If the file modification time differs when restoring, the saved anchor is treated
as stale and the document falls back to the top rather than restoring to a
possibly incorrect location.

## Markdown Rendering

Markdown rendering is centered in `ContentView` and supporting renderers.

Core rendering dependencies:

- `MarkdownUI` for Markdown-to-SwiftUI rendering.
- `SwiftUIMath` for LaTeX-style math expressions.
- `SwiftTreeSitter` plus bundled grammars for code highlighting.
- `BeautifulMermaid` for Mermaid diagram support.

### Math

`mdv/MathRenderer.swift` handles blocks that contain math delimiters. It parses
inline `$$...$$` and display `$$$...$$$` expressions and renders both inline
and display formulas with `SwiftUIMath`.

Display math is rendered at intrinsic width inside a horizontal scroll container
so large formulas are not compressed by the article column width.

Inline and display formulas use the same Latin Modern math font. Inline math
is interleaved with text in a custom wrapping flow layout so long paragraphs can
wrap while each `$$...$$` formula remains a real `SwiftUIMath` view. Blocks with
no math delimiters continue through MarkdownUI.

This is a targeted pre-rendering path for Markdown blocks containing math.

### Code Blocks

`mdv/CodeRenderer.swift` adapts Tree-sitter syntax highlighting into
MarkdownUI's `CodeSyntaxHighlighter` protocol.

Supported language families include:

```text
bash, c, go, javascript, python, ruby, rust, toml, yaml
```

The renderer caches highlighted `AttributedString` output by language, theme,
and code hash.

### Images

`LocalImageProvider` in `ContentView.swift` resolves Markdown images.

Behavior:

- relative paths resolve against the current Markdown file's parent directory;
- local file images render directly;
- data URIs are supported;
- remote images are blocked by default;
- remote image loading can be enabled from the View menu;
- clicking a rendered image opens a full-window preview overlay;
- Escape or clicking outside the image closes the overlay.

## File Watching

`FileWatcher` in `ContentView.swift` watches the currently selected Markdown file
with FSEvents. It observes the parent directory with file events enabled so that
atomic-save editors are handled correctly.

When the watched file changes, `ContentView` reloads the current document and
keeps the rendered content in sync with disk.

Directory membership changes are not watched continuously. The user refreshes
the wiki manually with the sidebar refresh button or menu/toolbar action.

## Themes and Typography

`mdv/ThemeManager.swift` defines `MDVTheme` values and app-level typography
configuration. Themes control:

- document background and text colors;
- sidebar tint;
- heading scale and rules;
- paragraph spacing;
- code highlighting palette;
- article width and padding;
- smart typography eligibility.

Font scaling is managed by `ThemeManager` and exposed through the View menu.

Bundled fonts are registered at app startup by `FontRegistration`.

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
- Sidebar collapse state: `mdv_sidebar_collapsed`.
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
