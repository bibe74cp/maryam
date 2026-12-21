# Proposal

## Why

The web application works but looks unfinished: the header is a plain-text "Maryam", there is no favicon, and every page is hard-coded to a light slate theme. For a tool meant to be used by teams, a consistent identity and a theme that matches the user's environment are part of the first impression. Three prepared brand kits already sit under `assets/` waiting to be applied; this change picks the one that matches the brief and makes it the application's look.

## What Changes

- Adopt the **rose "M" brand kit** (`assets/maryam-deepseek/`) as the single source of the mark and colours: an "M" drawn as two curves with a pink node accent at the top-right corner, provided in light and dark variants. The other two kits (geodesic cube, hyperbolic ribbon) are left untouched.
- Add the **logo** to the application: the mark (with the wordmark where a fuller lockup fits) in the header of the signed-in pages and on the login page, replacing the plain-text "Maryam".
- Add a **favicon and web manifest** so the browser tab, bookmarks and shortcuts show the mark instead of the default icon, in both light and dark variants.
- Add a **light and a dark theme** defined by shared design tokens (background, surface, border, text, muted text, brand accent and status colours), applied across every page.
- Add a **theme toggle button** on every page, signed-in or not, that switches between light and dark. The chosen theme persists in a cookie so it survives navigation and returns on the next visit, and it follows the visitor's system preference until they choose one explicitly.
- Update the documentation and the end-to-end web checks to cover the logo, the favicon and the theme toggle.

Out of scope for this change (deferred):

- A full re-skin of every status badge and accent into the kit's complete palette (indigo primary, rose accent, layer colours): this change introduces the base surfaces, text, borders, the logo and the accent, and leaves the deeper palette migration to a separate change.
- Choosing or switching between the three brand kits at runtime: the rose kit is applied directly.
- Generating the raster PNG icons: the SVG favicon is used as the source of truth.

## Capabilities

### New Capabilities

- `web-branding`: the Maryam mark and wordmark (an "M" with a pink accent, in light and dark variants) used as the application logo and favicon, the light and dark themes defined by shared tokens, and the theme toggle with persistence and a system-preference default.

### Modified Capabilities

- `web-application`: the shared layout now presents the logo and a theme toggle alongside the existing navigation and sign-out, on the signed-in pages and on the login page, and pages render in the selected theme.

## Impact

- **Frontend:** `web/frontend/` gains the logo SVGs (imported from `src/assets/`), a favicon and web manifest under `public/`, the design tokens in `src/styles/global.css`, and a theme-reading and toggle mechanism in the base layout, with updated header and login markup. No backend or database change.
- **Assets:** the chosen SVGs are copied from `assets/maryam-deepseek/` into the frontend; the source kit and the other two kits are unchanged.
- **Checks and docs:** frontend tests for any new theme-preference helper, updated end-to-end checks in `tests/Test-WebApplication.ps1` for the favicon and the theme toggle, and `docs/web-application.md` updated to describe the branding and theming.
