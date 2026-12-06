# Syntax highlighting under the Artifact CSP

Two constraints here are not guessable and both fail silently — code renders as plain
grey text with no console error and no blocked-resource warning you will notice.

## Constraint 1: the theme stylesheet must be inline

The Artifact CSP allows external **scripts** from `cdnjs.cloudflare.com`,
`cdn.jsdelivr.net/npm/`, `unpkg.com`, `cdn.tailwindcss.com` and `code.jquery.com`, but
allows external **stylesheets only from `fonts.googleapis.com`**.

So this works:

```html
<script src="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/highlight.min.js"></script>
```

and this is blocked, with no visible error:

```html
<!-- DOES NOT LOAD -->
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/styles/github-dark.min.css">
```

Every highlight.js theme ships as CSS, so none of them can be linked. Write the theme
as inline CSS keyed to the page's own tokens. This is better anyway: a stock theme is
built for one background, and you need both themes.

Pin an exact version at least two weeks old — never `highlight.js/latest` or a bare
package name.

## Constraint 2: highlight.js does not ship every language

The `highlight.min.js` common bundle covers bash, shell, C, C++, C#, CSS, diff, Go,
GraphQL, ini, Java, JavaScript, JSON, Kotlin, Less, Lua, Makefile, Markdown, Perl, PHP,
plaintext, Python, R, Ruby, Rust, SCSS, SQL, Swift, TypeScript, VB.NET, XML and YAML.

**HCL and Terraform are not in it, and not available as a separate language file
either** — `languages/hcl.min.js` returns 404 on cdnjs. Other languages do have extra
files (`languages/dockerfile.min.js`, `languages/csharp.min.js` both exist), so check
before assuming either way:

```bash
curl -s -o /dev/null -w '%{http_code}\n' \
  "https://cdnjs.cloudflare.com/ajax/libs/highlight.js/11.9.0/languages/<lang>.min.js"
```

Falling back to `ini` for HCL is tempting and wrong: `ini` handles `key = value` but
not `resource "type" "name" { }`, so block headers — the most scannable part of a
Terraform file — come out unstyled.

Register the language through hljs's own API instead. This is extending the library as
designed, not hand-rolling a substitute:

```js
hljs.registerLanguage("hcl", function (hl) {
  return {
    name: "HCL",
    aliases: ["terraform", "tf"],
    case_insensitive: false,
    keywords: {
      keyword:
        "resource data variable output locals module provider terraform backend " +
        "provision lifecycle dynamic for_each count depends_on import moved removed",
      literal: "true false null",
      built_in:
        "var local module each path count self jsonencode jsondecode file " +
        "templatefile format join split length lookup merge coalesce try can " +
        "tolist tomap toset tostring tonumber cidrsubnet timestamp uuid",
    },
    contains: [
      hl.COMMENT("#", "$"),
      hl.COMMENT("//", "$"),
      hl.COMMENT("/\\*", "\\*/"),
      {
        className: "string",
        begin: '"', end: '"',
        contains: [
          { className: "subst", begin: "\\$\\{", end: "\\}" },
          { begin: "\\\\." },
        ],
      },
      hl.NUMBER_MODE,
      // Attribute names, which is what makes a config file skimmable.
      { className: "attr", begin: "[a-zA-Z_][a-zA-Z0-9_-]*(?=\\s*=)" },
    ],
  };
});
```

Keep the regexes to lookahead (`(?=...)`) only. Lookbehind and `end` patterns with a
backreference to a `begin` capture are tempting for block headers and heredocs, but
they throw at `RegExp` construction time in older Safari — and because hljs compiles
every mode when the language is registered, one bad regex kills the whole language
silently and all HCL renders unstyled. The definition above deliberately leaves block
labels as plain strings rather than reaching for a lookbehind to scope them: keyword
plus string plus attr already gives a Terraform file its structure.

Register before highlighting, then run it once:

```js
document.querySelectorAll("pre > code").forEach(function (el) {
  hljs.highlightElement(el);
});
```

Set the language per block with a class: `<pre><code class="language-hcl">`. Use
`language-plaintext` for anything that should stay unstyled, otherwise hljs guesses and
guesses badly on short snippets.

## The theme CSS

Define syntax hues as tokens alongside the page's chrome tokens, then map them to
hljs's class names. These classes are the full set worth styling; anything unlisted
inherits the code block's foreground.

```css
:root {
  --syn-comment: #6b7684;
  --syn-keyword: #8250c4;
  --syn-string:  #1a7f5a;
  --syn-number:  #b45309;
  --syn-type:    #0e7490;
  --syn-func:    #1d4ed8;
  --syn-var:     #be123c;
  --syn-punct:   #7b8595;
}
/* dark values go in BOTH the prefers-color-scheme block and the [data-theme="dark"]
   block, exactly like the chrome tokens:
  --syn-comment: #6f7a8a;  --syn-keyword: #c792ea;  --syn-string: #86d9a8;
  --syn-number:  #f0b36b;  --syn-type:    #67d4e0;  --syn-func:   #82aaff;
  --syn-var:     #ff9cac;  --syn-punct:   #717c8b;                            */

.hljs-comment, .hljs-quote { color: var(--syn-comment); font-style: italic }
.hljs-keyword, .hljs-selector-tag, .hljs-literal, .hljs-doctag { color: var(--syn-keyword) }
.hljs-string, .hljs-regexp, .hljs-addition, .hljs-subst { color: var(--syn-string) }
.hljs-number, .hljs-symbol, .hljs-bullet { color: var(--syn-number) }
.hljs-type, .hljs-built_in, .hljs-class .hljs-title, .hljs-params { color: var(--syn-type) }
.hljs-title, .hljs-section, .hljs-name, .hljs-attr, .hljs-attribute { color: var(--syn-func) }
.hljs-variable, .hljs-template-variable, .hljs-meta, .hljs-tag { color: var(--syn-var) }
.hljs-punctuation, .hljs-operator { color: var(--syn-punct) }
.hljs-deletion { color: var(--syn-var) }
.hljs-emphasis { font-style: italic }
.hljs-strong { font-weight: 600 }
```

Check both themes for contrast. The usual failure is a syntax hue chosen against a
white background that goes muddy on a dark surface — `--syn-keyword: #8250c4` is fine
on white and nearly unreadable on `#161b23`, which is why the dark set shifts every hue
lighter and less saturated rather than reusing the light values.

## Code block presentation

```css
pre {
  font-family: var(--font-mono);
  font-size: 0.82rem;
  line-height: 1.6;
  background: var(--code-bg);
  border: 1px solid var(--border);
  border-radius: 8px;
  padding: 0.9rem 1rem;
  overflow-x: auto;           /* the block scrolls, never the page */
  margin: 0;
}
pre > code { background: none; padding: 0; font-size: inherit }
```

Give the block a language label when the language isn't obvious from context — a small
uppercase mono tag in the top-right corner, `--fg-faint`, positioned against a
`position: relative` wrapper. It helps a reader know whether they are looking at shell,
config or application code before they start parsing it.

A code block's background should differ from both the page background and the card
surface, so blocks read as a distinct material. One step darker than the surface in
light mode, one step lighter in dark mode.

Do not offer a copy button that silently fails: `navigator.clipboard.writeText` works
only when called inside the click handler and can still reject in some app views, so
catch the rejection and fall back to selecting the text.
