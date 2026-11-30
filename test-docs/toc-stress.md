# TOC Stress Test

Lots of headings at every level. Open the inspector (⌥⌘0) and try the
spyglass-collapse "Filter headings" search.

## Setup

### Goals

#### Verify the TOC pane

#### Verify the search animation

#### Verify the level-based indentation

### Scope

#### What's tested

#### What's not tested

## Architecture

### Build system

#### SwiftPM target graph

#### Bundled WebKit assets

#### Bundling shell script

### Application

#### App entry point

#### Window scene

#### Toolbar configuration

#### Notification routing

### Themes

#### MDVTheme struct

#### Palette catalogue

#### Code highlighting appearance

#### Window-level appearance

## Features

### Find

#### In-document find bar

#### Inline hit highlighting

#### Block-level tint fallback

#### Cmd-G / Shift-Cmd-G navigation

### Wiki search

#### Indexed Markdown files

#### Persistent across launches

#### FTS-backed cross-document search

### Bookmarks

#### Wiki-scoped bookmarks

#### Numbered slots (Cmd-1 … Cmd-5)

#### Placeholder slot (Cmd-0)

### TOC

#### Heading extraction

#### Active-block tracking

#### Filter / search

### External editor

#### Toolbar pencil button

#### File menu submenu

#### Persistent choice (@AppStorage)

### Live reload

#### FSEvents-backed watcher

#### Atomic-rename safety

#### Path resolution

### Images

#### Relative paths

#### Absolute file URLs

#### data: URIs

#### http(s) fallback

#### Missing-asset placeholder

## Themes

### High Contrast

### Sevilla

#### Heading color

#### Sidebar tint

#### Code highlighting in light mode

### Charcoal

#### Selected text

#### Article background

#### Code palette: GitHub Dark

### Solarium Daylight

#### Background: base3 cream

#### Light appearance

### Solarium Moonlight

### Phosphor

#### Background: pure black

#### Body color: amber

#### Dark appearance

### Twilight

#### Background: deep navy

#### Heading: mint

#### Link: cream

## Notes

### Rendered content

#### Math rendering

#### Mermaid diagrams

#### Print to PDF

### Layout checks

#### Horizontal scrolling in wide tables

#### Find highlights in headings

#### Embedded data URI images

## Acknowledgments

### Open source dependencies

#### markdown-it

#### Highlight.js

#### MathJax

### Inspiration

#### markless

#### typora

#### Marked 2

## Closing

This document has headings across H1–H4 levels. The TOC should list
the first three levels with appropriate indentation. Filter for
"theme" or "bookmarks" to test the case-insensitive search.
