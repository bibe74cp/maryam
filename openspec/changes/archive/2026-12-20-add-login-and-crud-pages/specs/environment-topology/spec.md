# Spec Delta

## ADDED Requirements

### Requirement: Environment labels can be edited
The system SHALL allow the display name and sort order of the recorded DEV, QA and PROD environments to be changed through procedures that keep the environment codes fixed and the sort order unique. It SHALL NOT allow adding or removing environments.

#### Scenario: Change the display name of an environment
- **WHEN** the display name of the QA environment is changed to a non-blank value
- **THEN** the change is stored and the environment codes remain DEV, QA and PROD

#### Scenario: Change the sort order
- **WHEN** an environment is given a sort order not used by another environment
- **THEN** the change is stored and the environments are listed in that order

#### Scenario: Sort order already taken
- **WHEN** an environment is given a sort order already used by another environment
- **THEN** the change is rejected, nothing is changed, and the error names the sort order

#### Scenario: Unknown environment
- **WHEN** a change is requested for an environment code other than DEV, QA or PROD
- **THEN** the change is rejected, nothing is changed, and the error names the unknown environment
