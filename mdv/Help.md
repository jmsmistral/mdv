# mdv help

A "totally solved problem in computer science" rendered into a window. Here is what it does and how to make it do it.

## Opening files

- **⌘N** or the toolbar **+** creates a Markdown file inside the current
  wiki, selects it, and opens it for editing.
- **⌘O** opens a wiki folder.
- Drop a `.md` (or `.markdown`, or `.mdown`) onto the icon — works.
- Drop a *directory* onto the icon — picks `README.md` if it finds one, otherwise the alphabetically-first markdown, and seeds the rest into history as siblings.
- Run `mdv FILE` from the terminal once you have installed the CLI. Hit **mdv → Install Command Line Tool…** to drop the symlink into `/usr/local/bin`. Yes, it asks for your password. No, it is not phoning home.

## Moving around

- **J** / **K** — scroll down and up through the article, just like the Down
  Arrow and Up Arrow keys.
- **Shift-[** / **Shift-]** — jump backward and forward through top-level `#`
  sections, wrapping between the first and last section.
- **Escape** — close any active find or filter boxes and return keyboard focus
  to the article.
- The article receives keyboard focus automatically when it first opens.
- **⌘H** / **⌘L** — back and forward through files you have recently opened.
  The matching chevrons live beside the filename. **⌘H** belongs to Back in
  mdv, so Hide mdv remains in the application menu without a shortcut.
- Click a link to a sibling `.md` in the same directory — it loads. Click an `https://` link — it goes to your browser, where it belongs.
- `#fragment` links scroll to the matching heading. `[See above](#earlier-section)` actually does that.

## Find

- **⌘F** — find in the current document. The inline kind, with highlights and a counter, like every text app shipped after 1998.
- **⌘⇧F** — search across every file in your history. This is **TEXT SEARCH TECHNOLOGY**, which other Markdown viewers on the App Store somehow do not ship. Patent pending.

## Math

Use GitHub-compatible math delimiters: `$...$` or `\(...\)` for inline math,
and `$$...$$` blocks or `math` fences for display math:

```md
- $$E$$ = account equity
- $$r$$ = risk per trade as a fraction of equity

$$
\mathrm{GM}(r)=(1.05\times 1.05\times 1.20)^{\frac{1}{3}}
$$
```

Inline formulas keep their natural width inside paragraphs and list items.
Display formulas keep their natural width too; wide ones scroll horizontally
instead of being compressed.

## Code blocks

Move the pointer over any fenced block to reveal its copy button in the
top-right corner. Clicking it copies the block's original contents to the
clipboard; a brief green check confirms the copy. This also works for
plaintext, math, Mermaid, and unknown-language fences.

## PDF export

Click the export button immediately to the right of Bookmark to save the active
wiki document as a PDF. The PDF is one continuous page at the current article
width and keeps the active light or dark theme. mdv waits for fonts, images,
math, and diagrams before capture, while leaving find highlights, hover effects,
and copy buttons out of the result.

## Bookmarks

Every program eventually evolves bookmarks. We did not fight it.

- **⌘D** — bookmark the spot you are looking at.
- **⌘1**..**⌘5** — jump to bookmark slots 1 through 5.
- **⌘⇧0** — drop a transient placeholder at the current spot. **⌘0** — jump back to it. The placeholder lives in memory only; restart the app and it is gone. That is a feature.
- This help file lives at `~/Library/Application Support/mdv/Help.md`, which means you can bookmark sections of it like anything else. Welcome to the meta-help.

## Sidebars

- **Wiki** — use the list/tree button beside search to switch between the flat
  document list and an expandable folder tree. Click a directory's chevron,
  folder icon, or name to expand or collapse it. Your choice survives restart.
  The active document is scrolled into view; tree mode opens its parent folders
  whenever needed so its selected row remains visible.
  Right-click a file in either layout or in wiki search results. Choose **Copy**
  to paste the file into a Finder folder or **Copy path** to copy its full path
  as text.
- **TOC** — h1/h2/h3 headings, click to jump. Toggle from the toolbar.
- **History** — every file you have opened, ever, until you swipe one left and tap delete. Survives restart.

## Themes

A frustrated, untalented graphic designer (the author) could not resist letting two LLMs argue with him about typography. The result is several themes. Click the palette in the toolbar to open the theme editor. Built-in themes are read-only. To make one your own, select it and click **Duplicate** beside **+**. The copy is selected under **Custom themes**. Use **+** to start from the standard defaults.

Edit a custom theme’s colors below the list to preview them live. Under **Navigation & selection**, **Accent** sets the selected file’s background and **Selected text** sets its filename and icon color. These colors also apply to selected table-of-contents and bookmark rows. **Shared surfaces & text** controls the palette used across the window and article. **Article accents** covers headings, links, strong text, and blockquotes.

Press **Escape** to close an open color picker and **Save** to keep changes. Leaving a changed draft asks whether to save or discard it. The trash button deletes the selected custom theme after confirmation.

## Editor integration

- **⌘E** — open the current file in your external editor.
- **File → Edit → Choose Editor…** — pick which editor. **Forget Editor** clears it.

## When things go sideways

If links do not go where you expect, fragments do not scroll, or the CLI complains it cannot find `mdv.app`: file an issue. Or yell at the author about zoning reform. Either works.
