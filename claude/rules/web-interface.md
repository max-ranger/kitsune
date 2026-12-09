---
paths:
  - "**/*.vue"
  - "**/*.tsx"
  - "**/*.jsx"
  - "**/*.html"
  - "**/*.css"
  - "**/*.scss"
---
# Web interface rules

<!--
Vendored from vercel-labs/web-interface-guidelines (command.md), MIT.
Pinned @ 434b7f9 (2026-10-05, re-reviewed 2026-11-10). Pruned: Vercel brand-voice copy rules.
Loaded only while editing UI files (path rule). Re-sync deliberately, never auto-fetch.
Two sections are not Vercel's and carry their own source note: "Spacing and alignment" and
"Native before hand-built".
-->

Mechanical, checkable rules. Apply them while writing UI code; when asked for an audit, report terse `file:line` findings.

## Rules

### Accessibility

- Icon-only buttons need `aria-label`
- Form controls need `<label>` or `aria-label`
- Interactive elements need keyboard handlers (`onKeyDown`/`onKeyUp`)
- `<button>` for actions, `<a>`/`<Link>` for navigation (not `<div onClick>`)
- Images need `alt` (or `alt=""` if decorative)
- Decorative icons need `aria-hidden="true"`
- Async updates (toasts, validation) need `aria-live="polite"`
- Use semantic HTML (`<button>`, `<a>`, `<label>`, `<table>`) before ARIA
- Headings hierarchical `<h1>`–`<h6>`; include skip link for main content
- `scroll-margin-top` on heading anchors
- Meaningful media needs captions, transcripts, or descriptions as applicable
- Media controls need keyboard support; decorative media needs assistive-tech hiding

### Focus States

- Interactive elements need visible focus: `focus-visible:ring-*` or equivalent
- Never `outline-none` / `outline: none` without focus replacement
- Use `:focus-visible` over `:focus` (avoid focus ring on click)
- Group focus with `:focus-within` for compound controls
- Sticky headers/footers/overlays must not cover the focused element

### Forms

- Inputs need `autocomplete` and meaningful `name`
- Use correct `type` (`email`, `tel`, `url`, `number`) and `inputmode`
- Never block paste (`onPaste` + `preventDefault`)
- Labels clickable (`htmlFor` or wrapping control)
- Disable spellcheck on emails, codes, usernames (`spellCheck={false}`)
- Checkboxes/radios: label + control share single hit target (no dead zones)
- Submit button stays enabled until request starts; spinner during request
- Errors inline next to fields; focus first error on submit
- Placeholders end with `…` and show example pattern
- `autocomplete="off"` on non-auth fields to avoid password manager triggers
- Warn before navigation with unsaved changes (`beforeunload` or router guard)

### Animation

- Honor `prefers-reduced-motion` (provide reduced variant or disable)
- Animate `transform`/`opacity` only (compositor-friendly)
- Never `transition: all`—list properties explicitly
- Set correct `transform-origin`
- SVG: transforms on `<g>` wrapper with `transform-box: fill-box; transform-origin: center`
- Animations interruptible—respond to user input mid-animation
- Autoplay motion >5 seconds alongside other content needs pause, stop, or hide controls
- Muted decorative loops must stop under `prefers-reduced-motion`

### Typography

- `…` not `...`
- Curly quotes `“` `”` not straight `"`
- Non-breaking spaces: `10&nbsp;MB`, `⌘&nbsp;K`, brand names
- Loading states end with `…`: `"Loading…"`, `"Saving…"`
- `font-variant-numeric: tabular-nums` for number columns/comparisons
- Use `text-wrap: balance` or `text-pretty` on headings (prevents widows)

### Content Handling

- Text containers handle long content: `truncate`, `line-clamp-*`, or `break-words`
- Flex children need `min-w-0` to allow text truncation
- Handle empty states—don't render broken UI for empty strings/arrays
- User-generated content: anticipate short, average, and very long inputs

### Images

- `<img>` needs explicit `width` and `height` (prevents CLS)
- Below-fold images: `loading="lazy"`
- Above-fold critical images: `priority` or `fetchpriority="high"`

### Performance

- Large lists (>50 items): virtualize (`virtua`, `content-visibility: auto`)
- No layout reads in render (`getBoundingClientRect`, `offsetHeight`, `offsetWidth`, `scrollTop`)
- Batch DOM reads/writes; avoid interleaving
- Prefer uncontrolled inputs; controlled inputs must be cheap per keystroke
- Add `<link rel="preconnect">` for CDN/asset domains
- Critical fonts: `<link rel="preload" as="font">` with `font-display: swap`
- Prefer `<video autoplay muted loop playsinline>` over animated GIF; provide a still alternative
- Short non-essential loops: Safari H.264 MP4 `<picture>` source, `prefers-reduced-motion` media condition, and still fallback

### Navigation & State

- URL reflects state—filters, tabs, pagination, expanded panels in query params
- Links use `<a>`/`<Link>` (Cmd/Ctrl+click, middle-click support)
- Deep-link all stateful UI (if uses `useState`, consider URL sync via nuqs or similar)
- Destructive actions need confirmation modal or undo window—never immediate

### Touch & Interaction

- `touch-action: manipulation` (prevents double-tap zoom delay)
- `-webkit-tap-highlight-color` set intentionally
- `overscroll-behavior: contain` in modals/drawers/sheets
- Page rubber-band suppression: `overscroll-behavior: none` on `<html>` inside `@media (pointer: fine)`; keep coarse-pointer page defaults for pull-to-refresh. Test hybrid touch devices: `pointer` describes the primary input, and `none` also disables scroll chaining and native swipe navigation
- During drag: disable text selection, `inert` on dragged elements
- Drag/swipe/pinch/path gestures need tap/click and keyboard alternatives unless essential
- `autoFocus` sparingly—desktop only, single primary input; avoid on mobile

### Safe Areas & Layout

- Full-bleed layouts need `env(safe-area-inset-*)` for notches
- Avoid unwanted scrollbars: `overflow-x-hidden` on containers, fix content overflow
- Flex/grid over JS measurement for layout

### Dark Mode & Theming

- `color-scheme: dark` on `<html>` for dark themes (fixes scrollbar, inputs)
- `<meta name="theme-color">` matches page background
- Native `<select>`: explicit `background-color` and `color` (Windows dark mode)

### Locale & i18n

- Dates/times: use `Intl.DateTimeFormat` not hardcoded formats
- Numbers/currency: use `Intl.NumberFormat` not hardcoded formats
- Detect language via `Accept-Language` / `navigator.languages`, not IP
- Brand names, code tokens, identifiers: wrap with `translate="no"` to prevent garbled auto-translation

### Hydration Safety

- Inputs with `value` need `onChange` (or use `defaultValue` for uncontrolled)
- Date/time rendering: guard against hydration mismatch (server vs client)
- `suppressHydrationWarning` only where truly needed

### Hover & Interactive States

- Buttons/links need `hover:` state (visual feedback)
- Interactive states increase contrast: hover/active/focus more prominent than rest

### Content & Copy

- Active voice: "Install the CLI" not "The CLI will be installed"
- Numerals for counts: "8 deployments" not "eight"
- Specific button labels: "Save API Key" not "Continue"
- Error messages include fix/next step, not just problem

### Spacing and alignment

<!--
Adapted from heydamir/unslop (CC BY 4.0, Damir Sokolovsky, https://github.com/heydamir/unslop) @ 8091f22
and elayadesign/redesign-skill (MIT) @ 7df13f6. Reworded, cut to the rules a reviewer can check in a diff,
and the 4px grid replaced by the project's own scale.
-->

- Every margin, padding, gap and fixed height is a step of the project's spacing scale (its tokens, or a 4px grid when it has none). A 2px nudge inside a small control is fine
- No one-off values: `mt-[13px]`, `py-[11px]`, `h-[31px]`, `margin: 7px` become the nearest step
- Same thing, same size: rows of one list share one height and one gap, sibling cards share one padding, cards in one row share one height
- The same kind of container has the same padding everywhere: all cards, all panels, all page edges
- Space shows grouping: the gap inside a group is smaller than the gap between groups, and a section label sits closer to its own items than to the section above it
- One column per kind: icons in one box width, labels starting on one line, numbers right-aligned in one column
- Across side-by-side cards, titles, lists and actions start at the same height: give the title block one height and pin the action to the bottom
- Nothing is moved off its line with a stray `translate`, `top` or margin. The one exception is an optical correction of one or two pixels (an icon beside text, a play triangle in a circle), with a comment that says so
- Nested radius: the inner radius is the outer radius minus the padding between them, never below 4px

### Native before hand-built

<!--
Ideas only, from GoogleChrome/modern-web-guidance @ 583b65a (guide text CC BY 4.0): which platform features
replace hand-built code, in our own words. Its skill and its CLI are not used.
-->

Rung 4 of the simplicity ladder, for the web. Use these before writing the behaviour by hand or adding a package. A component from the project's own design system still comes first. Check each feature against the browsers the project supports (Baseline) and keep a fallback where one lacks it.

- Modal: `<dialog>` with `showModal()` gives the focus trap, Esc, the backdrop and the top layer. Not a `<div>` with a hand-built trap
- Menu, popup, toast: the `popover` attribute with `popovertarget`. Not click-outside listeners and `z-index`
- A popup placed at its trigger: CSS anchor positioning (`anchor-name`, `position-anchor`, `position-try-fallbacks`). Not a positioning library
- Disclosure and accordion: `<details>` and `<summary>`, with a shared `name` for one open at a time
- Enter and exit of an element that toggles `display` or the top layer: `@starting-style` and `transition-behavior: allow-discrete`. Not classes swapped on a timer
- A change between pages or states: the View Transitions API (`document.startViewTransition`, `@view-transition` for page loads)
- A component that adapts to its own width: container queries. Not a `ResizeObserver`
- A parent styled by its content or state: `:has()`. Not a class toggled from script
- Scroll effects: `animation-timeline: scroll()` or `view()`, `scroll-snap` for a carousel, `position: sticky`, `IntersectionObserver` for reveal and lazy work. Never a `scroll` listener that reads layout
- A field that grows with its text: `field-sizing: content`
- Validation: `required`, `pattern`, `min`, `max`, and `:user-invalid` so an error shows only after the user typed
- Suggestions on an input: `<datalist>`. Dates, colours and ranges: the native input types
- Light and dark values: `light-dark()` with `color-scheme`. A tint of a token: `color-mix()`
- Copy, share, ids: `navigator.clipboard`, `navigator.share`, `crypto.randomUUID()`
- Data: `structuredClone`, `Object.groupBy`, `toSorted` and `at`, `AbortSignal.timeout` and `AbortSignal.any`, `URL` and `URLSearchParams`, `Intl.RelativeTimeFormat`, `Intl.ListFormat`, `Intl.PluralRules`, `Intl.Segmenter`

### Anti-patterns (flag these)

- `user-scalable=no` or `maximum-scale=1` disabling zoom
- `onPaste` with `preventDefault`
- `transition: all`
- `outline-none` without focus-visible replacement
- Inline `onClick` navigation without `<a>`
- `<div>` or `<span>` with click handlers (should be `<button>`)
- Images without dimensions
- Large arrays `.map()` without virtualization
- Form inputs without labels
- Icon buttons without `aria-label`
- Hardcoded date/number formats (use `Intl.*`)
- `autoFocus` without clear justification
- Animated GIF when compressed video is suitable
- Gesture-only action without tap/click and keyboard alternative

## Output Format

Group by file. Use `file:line` format (VS Code clickable). Terse findings.

```text
## src/Button.tsx

src/Button.tsx:42 - icon button missing aria-label
src/Button.tsx:18 - input lacks label
src/Button.tsx:55 - animation missing prefers-reduced-motion
src/Button.tsx:67 - transition: all → list properties

## src/Modal.tsx

src/Modal.tsx:12 - missing overscroll-behavior: contain
src/Modal.tsx:34 - "..." → "…"

## src/Card.tsx

✓ pass
```

State issue + location. Skip explanation unless fix non-obvious. No preamble.
