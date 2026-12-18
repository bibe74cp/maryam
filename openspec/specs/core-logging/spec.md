# core-logging Specification

## Purpose

Defines the shared logging structures deployed into every client data warehouse, so that each warehouse records its own executions, steps and errors on its own server and operations can be monitored the same way for all clients.

## Requirements

### Requirement: Logging core is identical across warehouses
The system SHALL define the logging tables and stored procedures once and SHALL deploy the same definitions into every client warehouse database.

#### Scenario: Same objects in every warehouse
- **WHEN** the logging core is deployed into two different client warehouses
- **THEN** both contain the same logging tables and stored procedures with the same names and signatures

### Requirement: Warehouse identity is recorded
The system SHALL record, in each warehouse database, the client and the environment (DEV, QA or PROD) to which that warehouse belongs, and SHALL allow only one such record per warehouse.

#### Scenario: Identity of a warehouse
- **WHEN** a warehouse database is set up with the logging core
- **THEN** its client and environment are recorded once

#### Scenario: Second identity or unknown environment
- **WHEN** a second identity is recorded, or an environment other than DEV, QA or PROD
- **THEN** the recording is rejected

### Requirement: Executions are logged
The system SHALL provide a way to record the start and the end of an execution, together with its outcome, in the logging tables of the warehouse where it runs.

#### Scenario: Successful execution
- **WHEN** an execution is started and then completed without errors
- **THEN** the log holds one record with its start time, end time and a success outcome

#### Scenario: Failed execution
- **WHEN** an execution is started and then ends with an error
- **THEN** the log holds one record with its start time, end time and a failure outcome

### Requirement: Executions are tied to client and environment
The system SHALL tag each logged execution with the client and the environment recorded for its warehouse, without the caller having to provide them.

#### Scenario: Identify the origin of an execution
- **WHEN** an execution is logged in a QA warehouse of a client
- **THEN** its record identifies that client and the environment QA

### Requirement: Steps within an execution are logged
The system SHALL allow an execution to record individual steps, each with its own start, end, outcome and the number of rows processed when applicable.

#### Scenario: Steps of one execution
- **WHEN** an execution records three steps
- **THEN** the log holds three step records linked to that execution, in the order they ran

### Requirement: Errors are captured
The system SHALL record error information, including a message and an error number when available, and SHALL link it to the execution and the step in which it occurred.

#### Scenario: Error in a step
- **WHEN** a step fails with an error
- **THEN** the log holds an error record with its message, linked to both the step and its execution

### Requirement: Logging does not hide failures
The system SHALL NOT swallow the original error when logging it: an error that is logged SHALL still be reported to the caller.

#### Scenario: Error is re-raised
- **WHEN** a failure is logged by the logging procedures
- **THEN** the caller still receives the failure
