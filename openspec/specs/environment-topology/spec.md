# environment-topology Specification

## Purpose

Defines the environments in which each client data warehouse runs (DEV, QA, PROD) and how the Landing layer is split between a single common Landing database and a Landing schema in each environment.

## Requirements

### Requirement: Three environments per client warehouse
The system SHALL model exactly three environments for every client data warehouse: DEV for development, QA for quality assurance tests and PROD for production.

#### Scenario: Environments of a client
- **WHEN** the environments of a client are listed
- **THEN** they are DEV, QA and PROD, each identified by that name

#### Scenario: Unknown environment
- **WHEN** an environment other than DEV, QA or PROD is recorded
- **THEN** the recording is rejected and the error names the unknown environment

### Requirement: Each environment has its own warehouse database
The system SHALL record, for each environment of a client, one warehouse database on the client's server, and the databases of the three environments SHALL be distinct from one another.

#### Scenario: Distinct databases
- **WHEN** the three environments of a client are recorded
- **THEN** each refers to a different warehouse database on the client's server

#### Scenario: Same database for two environments
- **WHEN** two environments of a client are recorded with the same database
- **THEN** the recording is rejected and the error names both environments

### Requirement: Common Landing database
The system SHALL record exactly one common Landing database for each client, on the client's server, that is shared by all three environments and holds copies of production source data.

#### Scenario: Shared by all environments
- **WHEN** the topology of any environment of a client is resolved
- **THEN** it refers to the client's one common Landing database as a readable source

#### Scenario: Second common Landing
- **WHEN** a second common Landing database is recorded for a client
- **THEN** the recording is rejected

### Requirement: Common Landing holds production data only
The system SHALL treat the common Landing database as a copy of production source data, and SHALL NOT use it to hold data specific to a single environment.

#### Scenario: Environment-specific data
- **WHEN** a source table is marked as specific to an environment
- **THEN** it is not located in the common Landing database

### Requirement: Landing schema in each environment
The system SHALL provide, in the warehouse database of each environment, a schema named Landing that holds the source tables specific to that environment, so that DEV, QA and PROD each have their own.

#### Scenario: Separate Landing per environment
- **WHEN** the topology of a client is resolved
- **THEN** the DEV, QA and PROD environments each refer to a Landing schema in their own warehouse database

#### Scenario: Environment data stays in the environment
- **WHEN** a load for one environment writes environment-specific source data
- **THEN** it writes only to the Landing schema of that environment's warehouse database

### Requirement: Environment data differs by environment
The system SHALL allow the environment-specific source tables to hold sample data in DEV and real data in QA and PROD, without any change to their definition.

#### Scenario: Same table, different data
- **WHEN** an environment-specific table is described once for a client
- **THEN** the same definition applies to its Landing table in DEV, QA and PROD

### Requirement: Database names are unique per server
The system SHALL NOT allow two databases with the same name to be recorded on the same server.

#### Scenario: Name collision
- **WHEN** a database is recorded with a name already recorded on the same server
- **THEN** the recording is rejected and the error names the database and the server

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
