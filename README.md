# <img src="MDV.png" alt="mdv" width="120">

`mdv` is a native macOS Markdown viewer for a personal wiki or knowledge base.
Instead of managing individual files one at a time, the app opens a folder,
discovers Markdown documents recursively, and presents the collection as a
searchable wiki.

The project is built with SwiftUI and Swift Package Manager. It keeps the app
shell native and renders articles through bundled WebKit assets, supporting
local images, math notation, syntax highlighting, bookmarks, themes, and a
generated `.app` bundle for local development without installing into
`/Applications`.

![mdv showing a tide chart from the sample Coastal Atlas wiki in Standard Erin Dark with ET Book, flanked by the file tree, page outline, and bookmarks](MDV-SCREEN.png)

## Features

- Open one wiki directory at a time.
- Recursively discover `.md`, `.markdown`, `.mdown`, and `.mkd` files.
- Toggle the wiki sidebar between a flat, path-labelled document list and an
  expandable directory tree. Directory disclosure can be toggled from the
  chevron, folder icon, or directory name; the chosen layout persists across
  app launches.
- Hover over the wiki sidebar divider for the left–right resize cursor. Drag
  to change the sidebar width, or click the chevron near the top to collapse it.
- Right-click a file in the flat list, directory tree, or wiki search results.
  Choose **Copy** to paste the file into Finder or **Copy path** to copy its
  absolute path as plain text.
- Restore the last opened wiki directory and selected document on launch.
- The selected file uses the theme's accent background and selected-text color
  in both sidebar layouts, including while focus is in the article. Buttons and
  clickable rows show a subtle hover highlight suited to the active appearance.
- Reveal the restored or newly selected document in the sidebar; tree mode
  automatically opens its parent directories so the selected row is visible.
- Refresh the wiki manually when files are added, removed, or renamed.
- Add a Markdown file to the active wiki with the toolbar `+` button or
  `Command-N`; choose its name and folder in a native Save panel, then edit it
  immediately in the configured editor, choosing one first when needed.
- Search across Markdown file contents and filenames in the currently opened
  wiki using SQLite FTS5.
- Navigate wiki search results with `Control-J` / `Control-K` and open the
  highlighted result with Return. While wiki search stays focused, use
  `Control-N` / `Control-P` to move through matches inside the opened file.
- Render Markdown with tables, links, blockquotes, code blocks, images, and
  math notation.
- Find highlights matching phrases in prose with a soft amber background that
  follows wrapped text. A brighter fill and fine outline identify the active
  phrase. Matching fenced code blocks have an even outline around the code box.
- Copy any fenced block's original source from a GitHub-style control that
  appears on hover and briefly changes to a green check after copying.
- Open relative Markdown links inside the current wiki directly in mdv, with an
  in-app notice for missing local Markdown pages.
- Render GitHub-compatible math with `$...$` or `\(...\)` inline delimiters,
  and `$$...$$` block delimiters or `math` fences for display formulas.
- Expand the rendered article width on wide displays so technical content and
  inline math have more layout room.
- Resolve relative image paths against the current Markdown document.
- Preview images in a full-window overlay; dismiss with Escape or by clicking
  outside the image.
- Keep bookmarks scoped to the currently opened wiki directory.
- Navigate bookmarks with `Command-1` through `Command-5`.
- Bookmark jumps keep the full wiki open, clear wiki search, and reveal the
  selected file in either sidebar layout, expanding its parent folders in tree mode.
- Bookmark jumps also reveal the containing heading in the table of contents,
  clearing its heading filter when needed.
- Track per-file scroll position and restore it when returning to a document.
- Scrollbars in the sidebars, theme editor, and article appear while scrolling
  and fade when scrolling stops. Wide article content uses the same behavior
  when scrolled horizontally.
- Navigate backward and forward with `Command-H` / `Command-L` or the toolbar
  chevrons beside the filename. `Command-H` is reserved for navigation in mdv;
  Hide remains available from the application menu without that shortcut.
- Scroll the rendered document with the Vim-style `j` / `k` keys as aliases
  for Down Arrow / Up Arrow while the article has keyboard focus.
- Cycle backward and forward through top-level (`#`) document sections with
  `Shift-[` / `Shift-]`, wrapping between the first and last section.
- Press Escape to dismiss active document, wiki, and table-of-contents search
  fields and return keyboard focus to the rendered article.
- Give the rendered article keyboard focus automatically when it first opens.
- Watch the current file for disk changes and reload it automatically.
- Choose a read-only built-in theme or edit a palette in **Custom themes**.
  In the theme inspector, **+** creates a new theme and **Duplicate** beside it
  creates and selects an editable copy of the selected palette. Changes preview
  live. **Save** keeps them, and leaving an edited draft offers Save or Discard.
  **Navigation & selection** groups the accent, selected text, and sidebar
  tint. **Shared surfaces & text** and **Article accents** group the remaining
  colors by where they appear. Escape closes an open color picker.
- Support persistent font overrides, zoom, table-of-contents navigation, and
  optional remote image loading.
- Export the active wiki page from the toolbar as a single continuous PDF page
  using the current theme and article width. Export waits for fonts, images,
  MathJax, and Mermaid, and omits transient find/hover controls.
- Choose between System, Besley, Alegreya, and ET Book reading fonts.
- Provide an optional command-line launcher script.
- Open built-in help with `Command-?`; pressing `Command-H` from help
  returns to the previously opened wiki.

## Requirements

- macOS 14.0 or newer.
- Xcode or the Xcode Command Line Tools with Swift 5.9 or newer.
- `make`, `swift`, `codesign`, and standard macOS utilities.

The current package declares macOS 14 as its minimum platform for the native
SwiftUI shell and bundled WebKit renderer.

## Build for Development

Build the local app bundle:

```sh
make build
```

This compiles the SwiftPM target and assembles:

```text
build/mdv.app
```

Run the local build without installing it:

```sh
make run
```

Or launch it directly:

```sh
open build/mdv.app
```

This is the preferred development workflow. It avoids replacing any previously
installed copy in `/Applications`.

## Testing Local Changes

Run the dependency-free renderer regression check (requires Node.js):

```sh
make test
```

Use the generated app bundle in `build/mdv.app` while developing:

```sh
make build
open build/mdv.app
```

If the command-line helper should target the local development build, set
`MDV_APP` explicitly:

```sh
MDV_APP="$PWD/build/mdv.app" bin/mdv path/to/file.md
```

The helper also searches for `build/mdv.app` relative to the repository root, so
running `bin/mdv` from this checkout will normally find the local build.

## Install

Install the app into `/Applications` and install the `mdv` command-line symlink:

```sh
make install
```

This target:

1. Builds `build/mdv.app`.
2. Copies it to `/Applications/mdv.app`.
3. Registers it with LaunchServices.
4. Symlinks `bin/mdv` to `/usr/local/bin/mdv`.

Use this only when you want to replace the installed copy. For normal feature
work and testing, prefer `make build` and `open build/mdv.app`.

Uninstall:

```sh
make uninstall
```

## Command-Line Helper

The bundled `bin/mdv` script can launch the GUI from a terminal:

```sh
bin/mdv                  # launch mdv
bin/mdv file.md          # open a file
bin/mdv -                # read Markdown from stdin into a temporary file
bin/mdv --version        # print the app version
```

When opening a file, the GUI opens that file's parent directory as the active
wiki and selects the file.

## Math Syntax

Inline math uses GitHub-compatible delimiters:

```md
The ratio \(H/L\) is a multiplicative stretch factor.
```

Display math uses double-dollar block delimiters:

```md
$$
\mathrm{SMA}_N\left((r_i-1)\times 100\right)
=100\left(\mathrm{SMA}_N(r_i)-1\right)
$$
```

Inline formulas can be used in prose and list items:

```md
- $$E$$ = account equity
- $$r$$ = risk per trade as a fraction of equity
```

The renderer uses bundled MathJax, matching GitHub-style math authoring. Wide
display formulas keep their natural width and scroll horizontally instead of
being compressed or wrapped. Display/inline math can coexist with fenced
`text`, source-code, and unknown-language blocks; fence contents are always
kept literal unless the fence language is explicitly `math`, `tex`, or `latex`.

## App Icon

The source icon is `MDV.png`. Regenerate the app icon with:

```sh
make icon
```

The icon generator writes `mdv/AppIcon.icns` and the intermediate
`build_icon/AppIcon.iconset`. The build script then copies `mdv/AppIcon.icns`
into the app bundle.

## Project Structure

```text
.
|-- Package.swift              SwiftPM package definition
|-- Makefile                   Build, run, install, icon, and release targets
|-- build.sh                   SwiftPM build and .app bundle assembly
|-- bin/mdv                    Command-line launcher
|-- scripts/make_icon.swift    App icon generator
|-- mdv/                       Swift source and app resources
|-- test-docs/                 Manual Markdown rendering fixtures
|-- README.md                  User and development guide
|-- ARCHITECTURE.md            Technical architecture
`-- AGENTS.md                  Development instructions for coding agents
```

## Dependencies

The app uses:

- WebKit for the rendered Markdown article surface.
- Bundled MathJax 3 for math typesetting.
- Bundled `markdown-it`, DOMPurify, Highlight.js, and Mermaid for Markdown,
  HTML sanitization, fenced code highlighting, and diagrams. Code blocks use
  the bundled GitHub light or dark stylesheet to match the active appearance.
- Bundled Besley, Alegreya, and ET Book fonts for the article renderer.
- SQLite3 and FTS5 for persistent search, bookmarks, and scroll positions.

## Documentation

Read [ARCHITECTURE.md](ARCHITECTURE.md) before making structural changes. Keep
both `README.md` and `ARCHITECTURE.md` current when behavior, build steps,
dependencies, or major implementation boundaries change.
