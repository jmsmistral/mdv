# Tables

Check column alignment, narrow and wide cells, and inline formatting
in tables rendered by markdown-it.

## Basic

| Theme           | Light/Dark | Best for       |
|-----------------|------------|----------------|
| High Contrast   | Light      | Default        |
| Sevilla         | Light      | Reading prose  |
| Charcoal        | Dark       | Technical docs |

## Alignment

| Left aligned | Centered | Right aligned |
|:-------------|:--------:|--------------:|
| 1            |    a     |          $1.00|
| 22           |    bb    |         $22.50|
| 333          |   ccc    |        $333.99|

## Narrow + wide cells

| Key | Description |
|-----|-------------|
| ⌘O  | Open a wiki folder. The sidebar lists the Markdown files in the selected folder and its subdirectories. |
| ⌘F  | Find in document. Spawns the find bar; matches highlight inline. |
| ⌥⌘0 | Toggle the right inspector (TOC + bookmarks). |
| ⌘D  | Bookmark the current spot in the wiki. |
| ⌘E  | Edit current file in your chosen external editor. |

## Inline formatting in cells

| Style          | Demo                                |
|----------------|-------------------------------------|
| **Bold**       | **Important point**                 |
| *Italic*       | *aside, gentle emphasis*            |
| `Code`         | `Bundle.main.url(forResource: ...)` |
| ~~Strike~~     | ~~deprecated~~ → use the new API    |
| [Link](#)      | [Click me](https://example.com)     |
| Mixed          | **Bold _italic_** with `code` too   |

## Many columns

| Lang  | Hello                       | Loop                              | Comment   |
|-------|-----------------------------|-----------------------------------|-----------|
| C     | `printf("hi\n");`           | `for (int i=0; i<n; i++)`         | `//` `/**/`|
| Go    | `fmt.Println("hi")`         | `for i := 0; i < n; i++`          | `//` `/**/`|
| Rust  | `println!("hi");`           | `for i in 0..n`                   | `//` `/**/`|
| Py    | `print("hi")`               | `for i in range(n):`              | `#`        |
| JS    | `console.log("hi")`         | `for (let i = 0; i < n; i++)`     | `//` `/**/`|
| Ruby  | `puts "hi"`                 | `n.times do |i| ... end`          | `#`        |
| Bash  | `echo hi`                   | `for i in {1..n}; do ... done`    | `#`        |

## A table that's wider than the column

Narrow the article until the table overflows, then scroll it horizontally
and check that the final column is reachable.

| Slim | Slim2 | Long | Wider | Even wider | The widest column has a lot of words in it just to push things |
|------|-------|------|-------|------------|----------------------------------------------------------------|
| a    | b     | c    | d     | e          | filler                                                         |
| 1    | 2     | 3    | 4     | 5          | filler                                                         |

## Empty cells

| A | B | C |
|---|---|---|
| 1 |   | 3 |
|   | 2 |   |
| 1 | 2 | 3 |
