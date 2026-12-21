# web-branding Specification

## Purpose

Defines the Maryam web application's visual identity: the "M" mark and wordmark with a pink accent used as the logo and favicon, and the light and dark themes with a user-controlled toggle.

## Requirements

### Requirement: The application has a consistent logo mark
The system SHALL present a single Maryam logo — an "M" drawn as two curves with a pink accent at its top-right corner — in a light and a dark variant, and SHALL use that logo as the application's favicon.

#### Scenario: Logo on signed-in pages
- **WHEN** a signed-in user views a page of the application
- **THEN** the page header shows the Maryam mark, with the wordmark where it fits, in the variant matching the current theme

#### Scenario: Logo on the login page
- **WHEN** a visitor opens the login page
- **THEN** the page shows the Maryam mark in the variant matching the current theme

#### Scenario: Favicon
- **WHEN** a browser opens any page of the application
- **THEN** the tab and shortcuts show the Maryam mark as the favicon, matching the browser's light or dark preference

### Requirement: The application has light and dark themes
The system SHALL provide a light and a dark theme defined by shared tokens for background, surface, border, text, muted text and accent colours, and SHALL render every page with the tokens of the active theme.

#### Scenario: Light theme
- **WHEN** a page is shown in the light theme
- **THEN** the page uses the light background, surface, border and text colours

#### Scenario: Dark theme
- **WHEN** a page is shown in the dark theme
- **THEN** the page uses the dark background, surface, border and text colours

### Requirement: The theme follows the system until the user chooses
The system SHALL use the visitor's system colour preference as the theme when no explicit choice has been made.

#### Scenario: System prefers dark
- **WHEN** a visitor whose system prefers dark opens the application without having chosen a theme
- **THEN** the application is shown in the dark theme without any action by the visitor

### Requirement: The visitor can switch the theme
The system SHALL provide a visible toggle on every page, signed-in or not, that switches between the light and dark themes, and SHALL keep the chosen theme for later visits.

#### Scenario: Toggle switches the theme
- **WHEN** a visitor selects the toggle while viewing the application in one theme
- **THEN** the page switches to the other theme

#### Scenario: Choice is remembered
- **WHEN** a visitor has chosen a theme and later returns to the application
- **THEN** the application is shown in the chosen theme, even when it differs from the system preference
