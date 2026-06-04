# mdv

`mdv` is a native macOS Markdown viewer for a personal wiki or knowledge base.
Instead of managing individual files one at a time, the app opens a folder,
discovers Markdown documents recursively, and presents the collection as a
searchable wiki.

The project is built with SwiftUI and Swift Package Manager. It renders Markdown
with native macOS controls, supports local images, math notation, syntax
highlighting, bookmarks, themes, and a generated `.app` bundle for local
development without installing into `/Applications`.

![mdv screenshot](MDV-SCREEN.png)

## Features

- Open one wiki directory at a time.
- Recursively discover `.md`, `.markdown`, `.mdown`, and `.mkd` files.
- Restore the last opened wiki directory and selected document on launch.
- Refresh the wiki manually when files are added, removed, or renamed.
- Search across the currently opened wiki using SQLite FTS5.
- Render Markdown with tables, links, blockquotes, code blocks, images, and
  math notation.
- Render LaTeX-style inline math with `$$...$$` and display math with
  `$$$...$$$`.
- Resolve relative image paths against the current Markdown document.
- Preview images in a full-window overlay; dismiss with Escape or by clicking
  outside the image.
- Keep bookmarks scoped to the currently opened wiki directory.
- Navigate bookmarks with `Command-1` through `Command-5`.
- Track per-file scroll position and restore it when returning to a document.
- Watch the current file for disk changes and reload it automatically.
- Support built-in themes, typography controls, zoom, table-of-contents
  navigation, and optional remote image loading.
- Provide an optional command-line launcher script.

## Requirements

- macOS 14.0 or newer.
- Xcode or the Xcode Command Line Tools with Swift 5.9 or newer.
- `make`, `swift`, `codesign`, and standard macOS utilities.

The current package declares macOS 14 as its minimum platform because math
rendering uses `gonzalezreal/swiftui-math`.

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

Inline math uses double-dollar delimiters:

```md
The ratio $$H/L$$ is a multiplicative stretch factor.
```

Display math uses triple-dollar delimiters:

```md
$$$
\mathrm{SMA}_N\left((r_i-1)\times 100\right)
=100\left(\mathrm{SMA}_N(r_i)-1\right)
$$$
```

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

- [swift-markdown-ui](https://github.com/gonzalezreal/swift-markdown-ui) for
  Markdown rendering.
- [swiftui-math](https://github.com/gonzalezreal/swiftui-math) for math
  typesetting.
- [SwiftTreeSitter](https://github.com/ChimeHQ/SwiftTreeSitter) and bundled
  grammars for syntax highlighting.
- [beautiful-mermaid-swift](https://github.com/lukilabs/beautiful-mermaid-swift)
  for Mermaid rendering support.
- SQLite3 and FTS5 for persistent search, bookmarks, and scroll positions.

## Documentation

Read [ARCHITECTURE.md](ARCHITECTURE.md) before making structural changes. Keep
both `README.md` and `ARCHITECTURE.md` current when behavior, build steps,
dependencies, or major implementation boundaries change.
