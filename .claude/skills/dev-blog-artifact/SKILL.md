---
name: dev-blog-artifact
description: >
  Style an Artifact page as a clean developer blog post: editorial typography on a
  single reading column, restrained color, real syntax-highlighted code blocks, and
  callout admonitions, working in both light and dark themes. Use this whenever
  building or restyling an artifact, page, write-up, runbook, technical post, plan,
  postmortem or documentation page that contains code, config or shell commands, and
  whenever the user asks for something to "read like a blog post", be "cleanly
  styled", have "syntax highlighting", or just be easier to read and digest. Also
  covers the highlight.js setup that actually works under the Artifact CSP, including
  languages highlight.js does not ship at all (HCL/Terraform).
---

# Developer blog post styling for Artifacts

Technical pages fail in a specific way: the prose is readable but the code is a grey
undifferentiated block, so the reader's eye slides off exactly the part they came for.
This skill fixes that. The target is the look of a well-made engineering blog — one
column, generous rhythm, type you can read for ten minutes, and code that is visually
parsed before it is read.

Read `references/syntax-highlighting.md` before writing any code block, because the
CSP constraints there are not guessable and silently produce unstyled code. Copy
`assets/dev-blog.css` as the page's starting stylesheet and adjust from there.

## What this produces

- One reading column, prose at roughly 68 characters, code allowed slightly wider
- A serif body face for prose, sans for headings and UI chrome, mono for code
- Syntax highlighting via highlight.js with a theme keyed to the page's own tokens
- Callout blocks for notes, warnings and gotchas
- Tables rather than card grids for reference data
- Both themes, and all three theme states (see below)

## Typography

Use **one type family in three voices** rather than three unrelated families. IBM Plex
is the default here because Plex Sans, Plex Serif and Plex Mono are designed together,
all three are on Google Fonts, and the result reads as an engineering publication
rather than a marketing page:

```html
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@500;600&family=IBM+Plex+Serif:ital,wght@0,400;0,500;1,400&family=IBM+Plex+Mono:wght@400;500&display=swap">
```

- **Serif for body prose.** This is the single biggest lever on "reads like a blog
  post". A serif at 17–18px signals long-form text and slows the eye down enough to
  actually read rather than skim.
- **Sans for headings, labels, chips, buttons.** The contrast between serif prose and
  sans chrome is what separates content from interface.
- **Mono for code, identifiers, IDs, endpoints, file paths.** Anything the reader
  might copy belongs in mono, inline as well as in blocks.

Set body prose to `line-height: 1.7` and a measure of `68ch`. Headings get
`text-wrap: balance` and tighter leading (`1.25`) with negative letter-spacing
(`-0.02em`) at display sizes. Give uppercase labels `letter-spacing: 0.08em`.

Google Fonts is the only font host the Artifact CSP allows. A face from anywhere else
needs inlining as a `@font-face` data URI, or the browser silently falls back and the
whole typographic intent disappears with no error.

## Color

Two separate systems, kept apart:

1. **Page chrome** — background, surface, foreground, border, one accent for links
   and structure. Keep this nearly neutral. Bias the greys slightly toward the accent
   hue so they read as chosen rather than inherited.
2. **Syntax and semantics** — the eight-ish syntax hues, plus note/warn/danger for
   callouts. These are not the accent and must not be collapsed into it.

Every token gets its first definition on bare `:root`. Then redefine the tokens twice:

```css
:root { /* every token, light values */ color-scheme: light }
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) { /* dark values */ color-scheme: dark }
}
:root[data-theme="dark"] { /* the same dark values */ color-scheme: dark }
```

The duplication is load-bearing. The viewer has **three** theme states: an explicit
choice sets `data-theme` on the root, and the default "system" setting sets *nothing*,
so most readers are matched only by `prefers-color-scheme`. A color defined only inside
a `[data-theme]` block never applies to them, which is how pages end up with one
theme's text on the other theme's background. The `:not([data-theme="light"])` guard
is what lets an explicit light choice beat a dark OS setting.

`body` must set an explicit background from a token. The viewer composites the page
over its own ground in its own theme, so a transparent body shows the host's background.

## Page structure

Treat it as an article, not a dashboard:

```
eyebrow (project · date)        small, uppercase, accent-colored, mono
h1                              display size, balanced
standfirst                      one or two sentences, larger than body, dimmed
---
h2 section
  prose paragraph               sets up what follows and why
  code block / table / list
h2 section
...
```

The prose paragraph before each block is what makes it a post rather than a reference
dump. One or two sentences saying what the reader is looking at and why it matters.

Headings earn their hierarchy: `h2` gets a generous top margin and optionally a hairline
rule above it; `h3` is smaller and ruleless. Don't go below `h3`.

## Callouts

Callouts carry the things a reader must not miss. Give each a left border in its
semantic color, a small uppercase sans label, and body text in the normal prose face:

```html
<aside class="callout warn">
  <p class="callout-label">Gotcha</p>
  <p>A <code>:latest</code> tag makes the deploy silently do nothing.</p>
</aside>
```

Three kinds is enough — `note` (accent), `warn` (amber), `danger` (red). More than
three and they stop signalling anything. Use the semantic color on the border and the
label only; keep the callout's own background a barely-tinted surface so the page
doesn't turn into a traffic light.

## Tables over cards

For reference data — identifiers, endpoints, settings, costs — use a real table with a
sans uppercase header row, hairline row rules, no vertical borders, and
`font-variant-numeric: tabular-nums` on numeric columns. Card grids read as a
dashboard; tables read as documentation.

Wrap every table in its own `overflow-x: auto` container. Tables are one of the few
things allowed to exceed the reading column, but the page body must never scroll
sideways.

## Things that commonly break

- **Linking a highlight.js theme stylesheet.** It is blocked by the CSP with no visible
  error and all code renders unstyled. The theme must be inline CSS. See
  `references/syntax-highlighting.md`.
- **Assuming highlight.js has your language.** It ships no HCL/Terraform. Register it.
- **A `padding` shorthand on the page wrapper**, which zeroes the side gutter. Use
  `padding-block` for vertical and the two `max()` side paddings for horizontal.
- **Long identifiers pushing the page wide.** Give any flex or grid child that holds
  running text, code or a table `min-width: 0`, and `word-break: break-all` to cells
  holding GUIDs or long URLs.
- **Interactive state in `localStorage`** when it needs to persist or be read back.
  That belongs in a runtime capability; load the `artifact-capabilities` skill.
- **An `opacity: 0` reveal animation.** The first still frame is what a thumbnail and a
  skimming reader see, so everything meant to be read must be visible at rest.
