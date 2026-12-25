# Proposal

## Why

The frontend currently uses an older Maryam identity and a violet/pink palette, while the supplied Maryam Copilot assets define a distinct geometric mark, dark wordmark lockup, favicon, app icons, and coordinated navy/blue/purple/pink colors. Applying these assets consistently will give the application a coherent identity across signed-in pages, sign-in, browser tabs, and installed-app metadata.

## What Changes

- Replace the current header and sign-in logos with the supplied Maryam Copilot lockup and mark.
- Use the supplied favicon and app icons, and align the web manifest and browser theme metadata with the supplied identity.
- Update shared theme tokens and brand-facing UI styling to reflect the supplied navy and blue-to-purple-to-pink palette while retaining readable light and dark themes and the existing theme preference behavior.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `web-branding`: Replace the curved M/pink-dot mark with the supplied geometric gradient mark and lockup, and update the shared visual palette and favicon/app-icon behavior to use the supplied brand assets.

## Impact

- `web/frontend/src/layouts/AppLayout.astro` and `web/frontend/src/pages/login.astro` for logo presentation.
- `web/frontend/src/styles/global.css` and `web/frontend/src/layouts/Layout.astro` for shared palette and browser theme metadata.
- `web/frontend/public` for supplied favicon, app icons, and web manifest.
- No API or dependency changes.
