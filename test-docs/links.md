# Link Behavior

Check which links open another wiki page, scroll the current page, or
open a system application.

## Markdown links (in-app navigation)

Same-directory:

- [README](README.md)
- [Syntax tour](syntax.md)
- [Code samples](code.md)
- [Tables](tables.md)
- [Images](images.md)
- [Prose](prose.md)
- [TOC stress test](toc-stress.md)

Markdown link with explicit `./` prefix:

- [Syntax (with ./ prefix)](./syntax.md)

Markdown link with a `.markdown` extension instead of `.md`:

- [Hypothetical .markdown file](./does-not-exist.markdown)
  → shows a missing-page notice in mdv.

## Same-document fragment

These should scroll to the named heading. Use Back to return.

- [Jump to "Edge cases" section](#edge-cases)
- [Jump to "Markdown links" up top](#markdown-links-in-app-navigation)

## External URLs (open in default browser)

- HTTPS: [Apple developer docs](https://developer.apple.com/documentation/swiftui)
- HTTP (rare): [example.com](http://example.com)
- mailto: [Email someone](mailto:nobody@example.com)
- Custom scheme: [Slack deep link](slack://open)
  → exercises the renderer's URI filtering.

## Local non-markdown files

These resolve to a file on disk that isn't markdown, so mdv hands
them off to the system. macOS opens the registered handler (Preview
for images, default browser for HTML, etc.).

- [The icon image](images/icon.png)
- [The banner image](images/banner.png)

## Things that should fail gracefully

- [Broken markdown ref](./not-here.md)
  → shows a missing-page notice in mdv.
- [Broken absolute path](file:///nope/missing.md)
  → exercises the renderer's handling of an explicit file URL.
- [Empty link]()
  → does nothing useful.

## Reference-style and inline-title links

Inline link with title attribute:
[hover for tooltip](https://github.com "GitHub homepage").

Reference style:

[reference]: https://example.com "Example.com (reference)"

[Click the reference][reference] above. Reference labels are
case-insensitive in CommonMark — [REFERENCE][reference] works too.

## Autolinks

Plain URL (CommonMark autolink): <https://github.com>.

Email autolink: <hello@example.com>.

GFM-style bare URL: https://example.com (renders as a link without
angle brackets, depending on the parser).

## Edge cases

A link nested inside emphasis: *[an italic link](https://example.com) in italic prose*.

A link inside a code span: `[not a link](url)` (should be plain
inline code, not a link).

A long URL that wraps: [an absurdly long URL with lots of query
parameters that the line should wrap on at narrower
widths](https://example.com/path/to/something?with=lots&of=query&parameters=that&push=the&line=very-far-right).

Adjacent links:
[A](#)[B](#)[C](#) (no spaces between).

Link with image inside (the standard CommonMark "clickable image"
pattern):
[![inline icon](images/icon.png)](https://github.com)
