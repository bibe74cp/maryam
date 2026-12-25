# Design

## Context

The frontend is an Astro app. `AppLayout.astro` and `login.astro` currently import theme-specific SVGs from `src/assets`; `Layout.astro` links a public favicon and web manifest; `global.css` defines shared light/dark design tokens. The supplied files are in `assets/maryam-copilot`. The lockup SVG embeds `logo-mark.svg` by a relative filename, and the supplied manifest refers to icon PNGs at the public root.

## Goals / Non-Goals

**Goals:**
- Keep the supplied lockup, mark, favicon, and raster icons together in the frontend's public asset tree.
- Align global brand tokens and browser/install metadata with the asset palette.
- Keep the existing theme toggle and system/user preference behavior.

**Non-Goals:**
- Redesign page layouts or change application workflows.
- Introduce a new UI or icon dependency.
- Create alternate light/dark artwork not present in the supplied files.

## Decisions

- **Serve the supplied artwork as public assets.** Copy the source files into a dedicated `web/frontend/public/branding` directory and use stable public URLs. Keep `logo-lockup.svg` beside `logo-mark.svg` so its relative embedded image resolves in development and production. Update manifest icon URLs to the new directory. This avoids relying on bundler asset hashing for an SVG that contains a relative asset reference; copying all artwork to the public root was considered but would scatter brand files among unrelated public files.
- **Use the lockup and mark in their matching roles.** Show the supplied lockup in the signed-in header and the standalone mark on sign-in. Use the supplied favicon and PNG icon sizes for browser and install surfaces. The lockup includes its own navy background and the source artwork has no theme-specific variant, so display the supplied artwork intact in both themes rather than recoloring or reconstructing it.
- **Map existing shared tokens to the source palette.** Use the supplied navy (`#111936`) and gradient colors (blue `#139bff`, purple `#5140da`, pink `#f52c9c`) for brand-facing UI, while keeping separate light and dark surface/text/border values. Preserve adequate contrast for interactive controls; do not apply the gradient indiscriminately to body text or surfaces.
- **Use the provided manifest as the metadata baseline.** Set the manifest's icon paths to the public branding directory and use its supplied theme/background colors. Update the document's browser theme-color metadata consistently. Theme selection remains governed by the existing cookie/system preference logic.

## Risks / Trade-offs

- [The lockup depends on a sibling SVG and the manifest depends on icon URLs] → Keep the source files together and verify all URLs in the built output.
- [The supplied colors may have insufficient contrast when used as foregrounds on every surface] → Assign colors through semantic theme tokens and validate text/control contrast in both themes.
- [The lockup's built-in navy background is not theme-adaptive] → Use the source artwork unmodified as specified; keep surrounding layout spacing and surfaces compatible with the fixed artwork.

## Migration Plan

Copy the source artwork into the public branding directory, update logo references, shared theme tokens, favicon/document metadata, and manifest paths. Verify the Astro check and production build, then inspect the rendered header, sign-in page, favicon, and manifest icon responses in both themes. Roll back by restoring the previous logo references, theme tokens, and public metadata; no data migration or dependency change is required.
