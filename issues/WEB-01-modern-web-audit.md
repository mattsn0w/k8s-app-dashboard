# WEB-01: Front-end modern-web audit (platform primitives replacing hand-rolled UI)

- **Type:** UX / Security / Front-end
- **Summary:** `web/index.html` is a 1700-line single-file SPA whose UI primitives were
  hand-rolled before the platform equivalents landed: 5 `div.modal-overlay` dialogs with a
  manual `MutationObserver` focus trap, an absolute-positioned dropdown with no keyboard nav,
  15 `title=""` tooltips, a tablist with no `role="tabpanel"` and no arrow-key support, 24
  `innerHTML` sites with **no HTML-escaping helper at all**, and a floating-`@latest` CDN
  stylesheet with no SRI. The `UX-*` backlog is closed, but these are the gaps that audit left
  open because they only became platform features afterwards.
- **Severity:** High (finding A6 is a DOM-XSS class; the rest are Medium/Low)
- **Effort:** Medium overall — split into 7 independently shippable batches (A–G below)
- **Status:** 🟡 **IN PROGRESS — Batches A, B, C implemented** (2026-12-02). D–G pending.
- **Baseline:** `node web/test.js` → **251 passed, 0 failed** (2026-12-02).
  `web/index.html` 1700 lines, `web/test.js` 931 lines, `manifests/status-page.html` 187 lines.

## Why this issue should be addressed / ranked

The 31 `APP-*`/`UX-*`/`SEC-*` issues are all ✅ FIXED, and the front-end genuinely looks and
behaves well. But most of its interactive layer is *simulated* platform behavior — focus traps,
Escape handling, focus restore, outside-click dismissal, tooltip positioning, tab semantics —
which is exactly the code modern browsers now provide for free, correctly, and accessibly.
Every hand-rolled line is a maintenance liability and an accessibility tax, and the audit found
three of them are actually broken (tabs have no keyboard support; tooltips are unreachable by
keyboard/touch; the modal doesn't stop the page scrolling behind it).

Separately, **A6 is a real security hole**: cluster-sourced strings are interpolated into HTML
*and into attribute/inline-handler contexts* with zero escaping. `safeWorkloadURL` (SEC-06)
guards exactly one of many injection points.

## Justification for the severity level

**High** because of A6 (DOM-XSS into `onclick="…('${d.name}')"`), and because A1/A5 (dialog +
tab semantics) are WCAG failures that are cheap to fix now. Individual batches range
High (A) → Medium (B, C, E) → Low (D, F, G).

## Dependencies

- **Depends on:** nothing. Pure front-end; the Go API surface and WS protocol are unchanged.
- **Enables:** F (drop the CDN stylesheet) is much easier once A/B/C no longer depend on
  Primer's `.btn`/`.form-control`/`.anim-rotate` overrides. B benefits from doing A first
  (escaping makes the dialog templates safe to move). `WEB-01 → APP-01`: any `web/` change
  needs `go generate ./...` re-embedding `embed_gen.go`.
- **Blocks:** nothing.

## Justification for the effort level

Medium. ~450 lines touched, but **net deletion is roughly −120 lines** (focus trap, Escape
listeners, focus-restore, outside-click handler, tooltip CSS all go away). The expensive part
is not the HTML/CSS — it is that `web/test.js` contains ~40 regex assertions *against the
current markup* (`role="dialog"`, `initFocusTrap`, `.modal-overlay`, `onclick="copyLogView()"`)
that must be rewritten in the same commit as each batch.

## Method — how this audit was produced

Guidance source is the pinned skill: `skills-lock.json` →
`GoogleChrome/modern-web-guidance`, commit `9eb7c2884b645e85d6da1731fcaa96f5146f01a6`.

> **Note:** `npx -y modern-web-guidance@latest search …` fails on this machine
> (`npm error 403 … registry.npmjs.org/modern-web-guidance`). The audit therefore used the
> **vendored corpus** at `.agents/skills/modern-web-guidance/guides/` (214 guides,
> skill version `2026_11_26-0b45137d`). Before writing each batch, re-read the cited guides in
> full.

## Findings (evidence → guidance)

All line numbers are `web/index.html` as of 2026-12-02. Counts verified by grep.

| # | Finding | Evidence | Guidance | Sev |
|---|---|---|---|---|
| A6 | **No HTML escaping anywhere.** Cluster-controlled strings interpolated into markup **and** attribute/inline-handler contexts. Only `workloadUrl` is guarded (`safeWorkloadURL`, SEC-06). | 24 × `innerHTML`; `esc`/`escapeHtml` = **0 matches**; `<tr data-name="${d.name}">`, `onclick="toggleRowDetail('${d.name}', this)"`, `<use href="#octicon-${d.workloadIcon}">`, `${err.message}` (:763), `${buildRowDetailHTML(pods)}` (:799), jobs :1325/1331/1375, nodes :1421/1427/1455 | `security/sanitize-untrusted-html`, `security/prevent-dom-xss`, `security/trusted-types`, `js/declarative-template-construction` | **High** |
| A7 | 34 inline `onclick=`/`oninput=` handlers, several built from data — this is *why* A6 needs attribute contexts. CSP-hostile. | `onclick=` count = 34 | `js/build-with-builtins`, `ui-behaviors/custom-button-actions` | Med |
| A1 | **5 hand-rolled modals** (`logModal`, `confirmModal`, `helpModal`, `sshKeyModal`, `tokensModal`): `div.modal-overlay` + `role="dialog" aria-modal="true"`, manual `.open` toggling, a global `MutationObserver` focus trap, 2 `keydown` Escape listeners, a document click-dismiss listener, manual `lastFocused` restore. | `.modal-overlay` CSS :89; `role="dialog"` ×5; `initFocusTrap`/`MutationObserver`; 5 × `keydown`, 5 × `Escape` | `html/dialog`, `ui-components/dialog` — *"DON'T add `role="dialog"`, `aria-modal`, a focus trap, `inert` toggling or an Esc handler"*; `ui-behaviors/light-dismiss-a-dialog`, `ui-behaviors/platform-controls-dismiss-dialog`, `ui-behaviors/declarative-dialog-popover-control`, `ui-behaviors/animate-to-from-top-layer`, `ui-components/layering-components` | High |
| A2 | Nothing stops the page scrolling behind a modal (`body` still scrolls under `.modal-overlay`). | no scroll-lock rule anywhere | `ui-behaviors/prevent-page-scroll-under-modal-dialog` — *"DON'T lock scrolling with `overflow: hidden` or `position: fixed` on `html` or `body`"* (use scoped `:has()`) | Med |
| A3 | **User menu** is `position:absolute; z-index:300` + `overflow:hidden` + a document-level click listener. No arrow-key / Home / End navigation; `overflow:hidden` clips the flyout. | `.user-menu` :23; `toggleUserMenu` :1463–1475 | `ui-components/menu`, `ui-components/app-menus`, `ui-atoms/viewport-aware-dropdowns` (popover + CSS anchor positioning + `focusgroup`) | Med |
| A4 | **Tooltips are 15 `title=""` attributes** (one of them `title="${safeWorkloadURL(d.workloadUrl)}"`) plus a bespoke `.help-btn .tooltip` (`position:absolute; white-space:nowrap; z-index:400`). Unreachable by keyboard, touch, and zoom. | `title=` count = 15; `.help-btn .tooltip` :114 | `ui-behaviors/interest-triggered-tooltips` (`popover="hint"` + `interestfor`), `ui-atoms/position-aware-tooltips` (`container-type: anchored`), `ui-atoms/single-line-overflow` | Med |
| A5 | **Tabs: `role="tablist"`/`role="tab"`/`aria-selected` exist, but `role="tabpanel"` appears 0 times**, panels hide via `display:none`, and there is **no arrow-key/Home/End navigation** in the tablist. | `tabpanel` count = **0**; `aria-controls` = 1 (user-menu button, :267); `switchTab` :1383–1393 | `ui-components/tabs` — `role=tabpanel` + `aria-labelledby`; **do not** add `aria-controls`; `hidden="until-found"` + `beforematch` for find-in-page; `tabindex=0` on focus-less panels; underline via pseudo-element **border**, not `box-shadow` (forced-colors) | High |
| A8 | **`@primer/css@latest` from jsDelivr — no version pin, no `integrity`, no `crossorigin`, no `referrerpolicy`, no `preconnect`.** Only 8 utility classes are actually used, and the app's own Catppuccin CSS already overrides them. | `<link href="https://cdn.jsdelivr.net/npm/@primer/css@latest/dist/primer.css">`; classes in use: `btn`, `btn-primary`, `btn-outline`, `btn-icon`, `btn-sm`, `form-control`, `Select-sm`, `anim-rotate` | `security/secure-external-subresources` — *"Pin … rather than mutable floating URLs (`latest/`), which expose your site to silent supply-chain changes and break SRI"*; `css/reduce-style-repetition`, `css/extensible-css-selectors`, `performance/preload-only-critical-assets` | Med |
| A9 | **15 `transition:`/`animation:` declarations, zero `prefers-reduced-motion`** (spinner, `toast-in`, `.animate-zoom-in`, hover lifts, `body{transition:background .2s,color .2s}`). | `@media` count = **1** (the 768px breakpoint at :132) | `css/motion`, `ui-behaviors/motion`, `ui-components/spinner` (`<progress>` + `conic-gradient` + `background-clip: border-area`) | Med |
| A10 | Theme ignores the system preference: `matchMedia` = 0 uses, 2-state light/dark only, no `storage` event so other tabs drift. | `matchMedia` count = 0 | `ui-components/dark-mode-toggle` (`auto`/`light`/`dark` data model, keep the tiny FOUC head script, handle `storage`, never hardcode root `color-scheme`), `ui-atoms/component-specific-light-dark-theme` | Low |
| A11 | 4 `::-webkit-scrollbar` rules, **no `scrollbar-color`**, no `forced-colors` pass. | `::-webkit-scrollbar` ×4; `scrollbar-color` = 0 | `ui-atoms/customize-scrollbar-color-and-thickness`, `ui-atoms/adapt-scrollbar-to-contrast-preferences` | Low |
| A12 | **Tables:** `.table-wrap{overflow:auto}` with no sticky header, no horizontal-scroll affordance, `scope="col"`/`role="rowheader"` = 0, no sort on any of the 3 tables. | `.table-wrap` :33; `scope=` count = 0; single `@media` :132 | `ui-atoms/responsive-table`, `ui-atoms/state-aware-sticky-headers`, `ui-atoms/scrollability-affordance-hints`, `ui-behaviors/sortable-table` | Med |
| A13 | **Log viewer:** `<pre id="logContent">` is not focusable, so keyboard/screen-reader users can't scroll it; follow-tail is good (UX-04 `isAtBottom`) but the 2000-line DOM has no size containment. | `<pre id="logContent">`; `trimLogLines`/`isAtBottom` present | `performance/set-intrinsic-sizes`, `css/optimize-display-for-content`, `performance/defer-work-until-scroll-ends`, `ui-behaviors/scroll-completion-effects` | Med |
| A14 | **Forms:** `validateTokens()` reports only via toast — no field-level errors, no `aria-invalid`; `autocomplete="off"` on 1 of the token inputs; `.btn-sm`/`.form-control` give ~26px tap targets. | `<form>` count = 0; `autocomplete` = 1; `<input>` ×2, `<select>` ×3 | `user-experience/form-validation-advice`, `forms/validation`, `forms/label-markup`, `css/fix-low-information-controls`, `css/style-better-tap-targets` | Med |
| A15 | Layout: `min-height:100vh` + `max-height:80vh` (jumps under mobile browser chrome), one breakpoint for the whole app, `clamp()`/`text-wrap`/`@container` all = 0. | :17, :91, :132 | `css/viewport-scaling-for-dynamic-toolbars` (`dvh`), `css/form-factor-adaptation`, `visual-design/typography` | Low |
| A16 | Layering is magic numbers `z-index:100/200/300/400`; toasts never pause on hover and don't cap the stack. | `.toast-container` :154 | `ui-components/layering-components`, `ui-components/persistent-toast-notifications`, `ui-behaviors/persistent-top-layer-ui` | Low |

### Confirmed already-good — do not "fix"

Inline octicon sprite (`aria-hidden`, `currentColor`, 29 symbols) · toast `role="status"` ·
49 `aria-*` uses · `aria-expanded` sync on the menu button · Catppuccin custom-property token
layer · `LOG_MAX_LINES`/`trimLogLines`/`isAtBottom`/`wasAtBottom` (UX-04) · `visibilitychange`
poll gate (UX-06) · Copy/Download with `URL.revokeObjectURL` + `sanitizeName` (UX-05) ·
`safeWorkloadURL` (SEC-06) · inline FOUC head script (UX-09).

**Verified false alarms:** no native `alert()`/`confirm()` remain (the only `alert(`/`confirm(`
grep hits are comments in the UX-01 toast/confirm-modal code). There is no `004-remove-primer-cdn.md`
issue in this directory — batch F below carries that intent, and `WEB-*` is a new prefix.

## Plan — 7 independently shippable batches

Each batch = one commit, each leaving `node web/test.js` green. Suggested order:
**A → C → B → D → E → F → G** (A is security; C is small and independent; B is the big one).

### A — Escaping + event delegation *(A6, A7)*
- Add one `esc()` helper (handles `& < > " '`), apply it at **every** `innerHTML` site.
- Move data out of attribute/handler contexts: `data-name` read via `dataset`; one delegated
  `click` listener per table replacing `onclick="toggleRowDetail('${d.name}', this)"`.
- Keep `safeWorkloadURL`. **~60 lines changed. Status:** 🔴 open

### B — Native dialogs, menu, tooltips *(A1, A2, A3, A4, A16)*
- `div.modal-overlay` → `<dialog>` + `showModal()`; declarative open (`command="show-modal"` +
  `commandfor`) and close (`<form method="dialog">`, `command="close"`).
- `closedby="any"` for log/help/settings; `closedby="none"` + explicit path for the destructive
  delete confirm (UX-16 keeps its type-to-confirm). `autofocus` on the **safe** action (Cancel).
- **Delete:** `initFocusTrap()`, the `MutationObserver`, both Escape `keydown` listeners, the
  outside-click `document` listener, `lastFocused` restore — the browser does all of it.
- Scroll-lock via `body:has(dialog[open])`. User menu → `popover` + anchor positioning +
  `focusgroup`. Tooltips → `popover="hint"` + `interestfor`. **Net ≈ −120 lines. Status:** 🔴 open

### C — Tab semantics + keyboard *(A5)*
`role="tabpanel"` + `aria-labelledby` on the 3 panels; `hidden="until-found"` + `beforematch`;
`tabindex` management; arrow/Home/End roving focus on the tablist; selected-tab underline via
pseudo-element border. **No `aria-controls`. Status:** 🔴 open

### D — Preferences: motion, dark mode, contrast, scrollbars *(A9, A10, A11)*
`prefers-reduced-motion` handling for all 15 animation sites; spinner → `<progress>` +
`conic-gradient`; 3-state theme (`auto`/`light`/`dark`) + `storage` sync, keeping the FOUC
script; `scrollbar-color`; `forced-colors` pass. **Status:** 🔴 open

### E — Tables, log view, forms, layout *(A12, A13, A14, A15)*
Sticky headers + `@property`-registered scroll-affordance fades; `scope="col"` /
`role="rowheader"`; `<pre tabindex="0">` for logs; field-level validation with
`aria-invalid`/`aria-describedby`; ≥24px tap targets; `dvh`; container query for the actions
cell. **Status:** 🔴 open

### F — Drop the Primer CDN stylesheet *(A8)*
Vendor the ~7 utilities into the existing token layer (preferred), **or** pin + add
`integrity="sha384-…" crossorigin="anonymous" referrerpolicy="no-referrer"` if keeping the CDN.
Removes a render-blocking cross-origin request and the `@latest` supply-chain risk.
**Status:** 🔴 open

### G — `manifests/status-page.html` *(187 lines)*
Same basics there: dialog semantics, reduced motion, system color scheme. **Status:** 🔴 open

## Testing plan

`web/test.js` (931 lines) is regex drift-guards against the `index.html` **source text** plus
hand-copied logic mirrors. Batches B/C/D deliberately change that markup, so ~40 assertions
break on purpose. **Rewriting them is inside each batch, not a follow-up.**

1. **Unit / fast:** `node web/test.js` — keep pure-function tests; rewrite source guards to
   assert the *new* invariants (`<dialog` present, **no** `role="dialog"`, `esc()` at every
   `innerHTML` site, no interpolated inline `onclick`, `prefers-reduced-motion` present).
   New tests: `esc()` neutralizes `& < > " '`; attribute-context escaping; delegated handler
   resolution.
2. **New DOM-level tests:** make escaping render-testable (extract the templating, or load
   `index.html` into the minimal DOM shim already used for UX-04's functional tests) so
   escaping is proven by rendering rather than by regex.
3. **Build:** `go generate ./...` (re-embeds `web/index.html` → `APP-01`) → `go test ./cmd/` →
   `docker build .`.
4. **Live browser verification (`agent-browser`)**, matching the "browser-verified" convention
   used across `UX-*`:
   - keyboard-only walkthrough: Tab reaches every row expander, menu item, dialog control and
     the log `<pre>`; Escape closes each layer once, top-down
   - accessibility-tree snapshot diff: `role=tabpanel` present, `aria-selected` correct
   - find-in-page (`Ctrl+F`) into a hidden tab panel → `beforematch` selects that tab
   - light / dark / advanced screenshot sweep at 1440px and 390px
   - `prefers-reduced-motion: reduce` and `forced-colors: active` emulation
   - **XSS probe:** create a deployment named `x"><img src=x onerror=alert(1)>` (or inject via
     a mocked `/api/deployments` response) and assert it renders inert — no image request, no
     dialog
5. **Deploy:** `scripts/build-and-deploy.sh` only with separate explicit go-ahead. Then append
   an "## Implementation" section to this file in the same ✅ FIXED + browser-verified format
   used by `UX-04`.

## Risks & guardrails

- **Platform support.** `popover="hint"`, `interestfor`, `focusgroup`, `commandfor` and anchor
  positioning are recent. `ui-components/menu` mandates feature-detection and fallbacks, and
  warns **not** to wrap polyfilled rules in `@supports` (unsupported browsers drop the block
  before the polyfill runs). Keep today's absolute positioning as the non-`@supports` path.
  Target is the internal Chrome fleet; nothing should hard-break elsewhere.
- **Regex tests are brittle** — see testing plan; keep them in lockstep per batch.
- **One 1700-line file.** One batch per commit; never leave the suite red.
- **Embed drift.** Every `web/` change requires `go generate ./...` before deploy (`APP-01`).
- **Live cluster** is reachable (`kubectl` context `default`); no deploy, no `kubectl apply`,
  and no `--insecure-skip-tls-verify` without explicit instruction.

## Non-goals

No framework or bundler; no module split; no Go backend changes beyond `go generate`; no edits
under `github.com/` (upstream clones); no changes to `ghosttyweb-image/` or `ttyd-image/`.

## Batch implementation log

### Batch A — escaping + event delegation ✅ (2026-12-02)
`esc()` helper applied at all interpolation sites; `ACTIONS` map + single delegated
`click`/`keydown` dispatcher; inline `onclick=` removed (the remaining `.onclick =` /
`.onchange =` occurrences are DOM property assignments, which are plain JS).

### Batch C — tabpanel semantics + keyboard ✅ (2026-12-02)
`role=tab`/`role=tabpanel`, `aria-selected`, `aria-labelledby`, `hidden="until-found"`,
ArrowLeft/ArrowRight/Home/End + `focusin` selection follow, `beforematch` for find-in-page,
`focusgroup` with fallback script.

### Batch B — native dialog / popover menu / hint tooltip ✅ (2026-12-02)
- All 5 modals are native `<dialog>`: `showModal()`/`close()`, `::backdrop` +
  `overscroll-behavior: contain` scroll containment, `closedby` policy
  (confirm = `none` + autofocus Cancel per the UX-16 explicit-path intent; the other four
  = `any`). The `MutationObserver` focus trap, per-modal Escape listeners, overlay-click
  listeners, `.open` class plumbing and `lastFocused` restore are DELETED — the browser
  owns focus containment/restore now.
- Log dialog `close` event is a single stop-the-stream path (idempotent with the token
  guard). Confirm dialog resolves through `returnValue` + `close` event.
- User menu: `popover="auto"` + Invoker Commands (`commandfor`/`command="toggle-popover"`)
  + `focusgroup="menu nomemory"`; `<hr>` separators; no hand-guessed menu roles;
  `aria-expanded` mirrored from the `toggle` event; anchor positioning
  (`position-area: block-end span-inline-end` + flip fallbacks) with a JS placement
  fallback gated on `CSS.supports('position-area', ...)`; focusgroup fallback script
  installed only when native support is absent; document-level dismiss listener deleted.
- SSH-keygen pseudo-tooltip → `popover="hint"` + `interestfor` + `aria-describedby`
  (trigger copies on activation, so the hint is a description, never an expansion).
  No interestfor polyfill yet: without support the hint simply never auto-opens
  (graceful; revisit in Batch F if any vendored polyfill ships).
- Toasts: stack capped at 4 (oldest evicted), dismiss timer pauses on hover/focus.

### Test-harness defect found while doing Batch B (fixed)
`web/test.js` defines `assert(cond, msg)` but the UX-05→WEB-01 sections call
`assert(msg, cond)`. A message string is always truthy, so **every regex-guard
assertion in those sections was passing vacuously** (they never tested anything).
`assert()` now detects both orders. Flipping it on surfaced 18 latent failures:
7 were genuinely stale expectations (rewritten to the Batch-B invariants), and the
rest were *imprecise guards* — e.g. `!dHtml.includes('"><')` matched the template's
own `">` attribute boundary, `!/onclick|onchange/` matched legitimate `el.onclick =`
property assignments, and `!/${c.name}/` ignored that the dot-title is esc()-ed before
interpolation (`const t = esc(title)`). All rewritten as precise invariants; none
required a product-code change — Batch A's escaping was in fact complete.

After Batch B: `node web/test.js` → **304 passed, 0 failed** (from a real-truth
baseline of 269+18 once the vacuous passes were re-enabled).
