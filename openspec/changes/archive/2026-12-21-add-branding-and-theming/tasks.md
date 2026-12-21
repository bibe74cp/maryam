# Tasks

## 1. Assets and design tokens

- [x] 1.1 Copy the four logo SVGs (`logo-mark.svg`, `logo-mark-dark.svg`, `logo-horizontal.svg`, `logo-horizontal-dark.svg`) from `assets/maryam-deepseek/` into `web/frontend/src/assets/`; verify all four files exist and `docker-compose run --rm --no-deps frontend npm run check` still passes.
- [x] 1.2 Copy `favicon.svg` from the kit into `web/frontend/public/` and add a trimmed `site.webmanifest` that lists only the SVG icon; verify `docker-compose run --rm --no-deps frontend npm run build` succeeds and the build output contains `public/favicon.svg`.
- [x] 1.3 Add the kit's light and dark tokens to `src/styles/global.css` and expose the semantic colours to Tailwind 4 via `@theme inline` (`surface`, `surface-2`, `body`, `muted`, `edge`, `brand`); verify `npm run build` succeeds and the built stylesheet resolves the token variables.

## 2. Theme selection and toggle

- [x] 2.1 Add `web/frontend/src/lib/theme.ts` exporting `themePreference(cookieHeader): 'light' | 'dark' | undefined`, with unit tests in `src/lib/theme.test.ts` for explicit light, explicit dark, absent and malformed values; verify `docker-compose run --rm --no-deps frontend npm test` passes.
- [x] 2.2 In `Layout.astro`, resolve the theme server-side from the request `cookie` header via `themePreference`, set `data-theme` on `<html>` only for an explicit value, and add the favicon and manifest `<link>`s; verify `npm run check` passes and a page served with a `theme=dark` cookie renders `<html data-theme="dark">`.
- [x] 2.3 Add the theme toggle button to `Layout.astro` with an inline client script that flips `data-theme` and writes the long-lived `theme` cookie, with an accessible label; verify the button appears on both `/login` and a signed-in page in the running stack and flips the theme on click.

## 3. Logo on signed-in pages and the login page

- [x] 3.1 Replace the plain-text "Maryam" link in `AppLayout.astro` with the logo lockup (mark plus wordmark) rendered in the variant matching the resolved theme; verify `npm run check` passes and the header shows the lockup in both themes in the running stack.
- [x] 3.2 Add the Maryam mark to `login.astro` above the heading; verify `npm run check` passes and the mark appears on `/login` in the variant matching the current theme.

## 4. Semantic-token sweep

- [x] 4.1 Replace the hard-coded `bg-slate-*`, `text-slate-*`, `border-slate-*` and `bg-white` utilities in `Layout.astro`, `AppLayout.astro`, `login.astro`, `index.astro` and the CRUD pages and components with the semantic tokens (`surface`, `surface-2`, `body`, `muted`, `edge`), keeping the status badges' existing colours; verify `npm run check` passes and the home, login and one CRUD list render readably in both themes.
- [x] 4.2 Confirm no light-only `slate`/`white` classes remain that break in dark mode by viewing the home, login and CRUD pages in the dark theme in the running stack; verify both themes render readable text and visible controls.

## 5. Documentation and end-to-end verification

- [x] 5.1 Update `docs/web-application.md` with the branding (logo, favicon, manifest) and theming (tokens, toggle, `theme` cookie, system default); verify every documented file path exists and the described toggle matches `Layout.astro`.
- [x] 5.2 Extend `tests/Test-WebApplication.ps1` to assert `/favicon.svg` is served without a session, the page carries the logo and the theme toggle, and toggling changes `data-theme` and sets the `theme` cookie; verify `./tests/Test-WebApplication.ps1` passes with the existing cases intact.
- [x] 5.3 Run the full frontend validation (`docker-compose run --rm --no-deps frontend npm test`, `npm run check`, `npm run build`) and confirm every suite passes.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied and the implementation is complete.
