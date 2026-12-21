# Design

## Context

The frontend is Astro 7 with server-side rendering (`output: 'server'`, `@astrojs/node`), styled with Tailwind CSS 4 through `@tailwindcss/vite`. Its two layouts are [Layout.astro](../../../../web/frontend/src/layouts/Layout.astro) (the base: `<html>`, `<head>`, a `<body>` hard-coded to `bg-slate-50 text-slate-900`, no favicon) and [AppLayout.astro](../../../../web/frontend/src/layouts/AppLayout.astro) (the signed-in chrome: a header whose brand is a plain-text "Maryam" link, a nav, and sign-out). The login page uses `Layout.astro` directly.

There is no `web/frontend/public/` directory yet. The request guard already treats any path whose last segment contains a dot (for example `/favicon.svg`) as a public asset, so a static favicon needs no session. The selected kit, [assets/maryam-deepseek](../../../../assets/maryam-deepseek/), ships the mark and horizontal lockup in light and dark variants, a `favicon.svg` that adapts through `prefers-color-scheme`, a `site.webmanifest`, and a `tokens.css` defining semantic colour variables for light (`:root`/`[data-theme="light"]`) and dark (`[data-theme="dark"]`) plus a `prefers-color-scheme` fallback.

## Goals / Non-Goals

**Goals:**

- Give the application one mark and wordmark used consistently (header, login, favicon).
- Support light and dark themes from shared tokens, with an SSR-safe toggle that never flashes the wrong theme.

**Non-Goals:**

- A full re-skin into the kit's complete palette (indigo primary, rose accent, layer colours): this change delivers the base surfaces, text, borders, the logo and the accent, and leaves deeper colour migration to a later change.
- A third "system" toggle state or a way to reset to the system preference: the toggle is two-state; the system preference only supplies the initial theme.
- Rasterising the PNG icons: the SVG favicon is the source of truth.

## Decisions

### 1. Adopt the rose kit; treat the accent as a node dot
Use `assets/maryam-deepseek/`. Its mark is an "M" (two quadratic curves) with a rose node dot at the top-right corner (`#E58AA8` light / `#F2A6BE` dark), which realises the brief's "pink accent on an M corner". The wordmark lockup (`logo-horizontal-*.svg`) goes in the signed-in header; the bare mark on the login page and as the favicon.

*Alternatives considered:* the geodesic-cube kit (teal, cube motif) and the hyperbolic-ribbon kit (blue). Both were rejected because the brief asks for a pink accent on an M, which only the rose kit provides. The "tiny cube" wording is interpreted as this corner accent; if a literal cube is wanted later, swapping the dot shape is a contained asset edit that leaves the theme system unchanged.

### 2. Tokens + `data-theme` attribute, not Tailwind `dark:` variants
Import the kit's `tokens.css` into `src/styles/global.css` and expose the semantic variables to Tailwind 4 via `@theme inline` (for example `--color-surface: var(--surface)`, `--color-body: var(--text)`, `--color-muted: var(--text-muted)`, `--color-edge: var(--border)`, `--color-brand: var(--accent)`). The active theme is expressed as `data-theme="light" | "dark"` on `<html>`, matching the kit's selector convention; when the attribute is absent, the kit's own `prefers-color-scheme` block supplies the system theme. This lets the existing utility-class style survive while swapping the hard-coded `slate`/`white` classes for semantic ones.

*Alternative considered:* Tailwind's class-based dark mode via `@custom-variant dark`. Rejected: it duplicates the palette in Tailwind's configuration and hard-codes colours per element instead of following one token set, which the kit already provides.

### 3. Server-side theme resolution, cookie persistence, no flash
`Layout.astro` reads the raw `cookie` request header and a small pure helper `themePreference(cookieHeader)` (in `src/lib/theme.ts`, mirroring `src/lib/cookies.ts`) returns `'light' | 'dark' | undefined`. The layout sets `data-theme` only when the value is explicit; otherwise it omits the attribute so the CSS media query decides. Because every page is server-rendered, the attribute is already correct on first paint.

The toggle is a small inline client script in `Layout.astro`: it flips `document.documentElement.dataset.theme` and writes a long-lived, `SameSite=Lax` `theme` cookie. No reload is needed; the next server-rendered navigation picks the choice up from the cookie.

*Alternative considered:* `localStorage` persistence. Rejected because SSR cannot read it, which would flash the wrong theme on the first server-rendered page of each visit.

### 4. Asset placement
- Logo SVGs copied to `src/assets/` and imported by the layouts, so the server can render the variant matching the resolved theme (light vs dark) at render time.
- `favicon.svg` and a trimmed `site.webmanifest` placed under `web/frontend/public/` and linked from `Layout.astro`'s `<head>` (`<link rel="icon" .../>` and `<link rel="manifest" .../>`). The manifest lists only the SVG icon; the kit's PNG entries are dropped so nothing 404s while raster icons remain out of scope.

### 5. Testability
The theme decision lives in the pure `themePreference` helper with unit tests (`src/lib/theme.test.ts`). The inline toggle script is kept minimal and covered by the end-to-end check: `tests/Test-WebApplication.ps1` gains assertions that `/favicon.svg` is served without a session, that the page carries the logo and a theme toggle, and that toggling changes `data-theme` and sets the `theme` cookie.

## Risks / Trade-offs

- **Dark-mode regressions on pages not yet migrated** → the sweep replaces the hard-coded `slate`/`white` classes across layouts, pages and components; `astro check`, the unit tests and a visual pass in the running stack catch leftovers.
- **Tailwind `@theme inline` indirection mis-resolves** → verified at build time (`npm run build` / `npm run check`) and by a visual check of both themes.
- **Flash if system is dark but no attribute is set** → not an issue, because the kit's `prefers-color-scheme` block covers the attribute-less case.
- **Cookie vs `localStorage` coupling** → the cookie is the single source of truth for SSR; the inline script only ever writes it, never reads it, so the two cannot drift.
- **Accent shape ("cube" vs dot) misinterpretation** → recorded as an assumption in the proposal; changing the shape is a contained asset swap.

## Migration Plan

No data or database migration. The change is frontend-only and, per the `web-application` spec, the dev stack serves source with hot reload, so edits appear without an image rebuild. Rollback is reverting the frontend change (or redeploying the previous image); the `theme` cookie is inert if the feature is removed.

## Open Questions

None. The remaining colour-palette migration is deliberately deferred, not unresolved.
