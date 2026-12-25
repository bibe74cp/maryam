# web-branding Specification

## Purpose

Defines the Maryam web application's visual identity: the "M" mark and wordmark with a pink accent used as the logo and favicon, and the light and dark themes with a user-controlled toggle.

## Requirements

### Requirement: The application has a consistent logo mark
The system SHALL present the supplied geometric Maryam mark with its blue-to-purple-to-pink gradient, use the supplied wordmark lockup on signed-in pages, and use the supplied mark for sign-in and browser branding.

#### Scenario: Logo on signed-in pages
- **WHEN** a signed-in user views a page of the application
- **THEN** the page header shows the supplied Maryam wordmark lockup

#### Scenario: Logo on the login page
- **WHEN** a visitor opens the login page
- **THEN** the page shows the supplied geometric Maryam mark

#### Scenario: Favicon
- **WHEN** a browser opens any page of the application
- **THEN** the tab and browser shortcuts show the supplied Maryam favicon

### Requirement: The application has light and dark themes
The system SHALL provide light and dark themes using shared tokens for background, surface, border, text, muted text, and brand colors, and SHALL render every page with the active theme's tokens. Brand colors SHALL reflect the supplied navy and blue-to-purple-to-pink artwork while preserving readable text and controls in both themes.

#### Scenario: Light theme
- **WHEN** a page is shown in the light theme
- **THEN** the page uses light background, surface, border, and text colors with the supplied brand colors for accents

#### Scenario: Dark theme
- **WHEN** a page is shown in the dark theme
- **THEN** the page uses dark background, surface, border, and text colors with the supplied brand colors for accents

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

### Requirement: Installed-app metadata uses supplied brand icons
The system SHALL expose the supplied Maryam app icons through its web manifest for installation and shortcuts.

#### Scenario: App installation metadata
- **WHEN** a browser reads the application's web manifest
- **THEN** it receives the supplied Maryam app icons and brand theme colors
