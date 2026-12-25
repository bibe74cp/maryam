# Tasks

## 1. Publish brand assets and metadata

- [x] 1.1 Copy the supplied lockup, mark, favicon, and icon PNGs into `web/frontend/public/branding`; verify the production build emits the files and the lockup can resolve its sibling mark.
- [x] 1.2 Update the web manifest and document icon/theme-color links to use the supplied assets and palette; verify the manifest parses and each referenced icon URL resolves.

## 2. Apply logos and theme styling

- [x] 2.1 Replace the signed-in header and sign-in page logo references with the supplied lockup and mark; verify both pages render the intended artwork in the production build.
- [x] 2.2 Update shared light/dark theme tokens and brand-facing control styling to the supplied palette while retaining preference behavior and readable contrast; verify both themes and the toggle behavior.

## 3. Validate the integrated branding

- [x] 3.1 Run `npm run check`, `npm test`, and `npm run build` from `web/frontend`; verify all checks pass and built branding assets and metadata paths are valid.
