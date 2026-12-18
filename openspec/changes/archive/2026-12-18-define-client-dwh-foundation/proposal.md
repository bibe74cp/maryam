# Proposal

## Why

Maryam will manage the data warehouses of several clients, each running in three environments (DEV, QA, PROD) on SQL Server, each deployed on a server specific to that client. Without a single, explicit model of who the clients are, which servers and environments they have, where their data lands and which database objects are common to all of them, every warehouse would be set up by hand and drift from the others. This change lays the foundation that everything else (source connectors, deployment, monitoring) builds on.

## What Changes

- Introduce a central **Maryam database** that holds all configuration and metadata: clients, servers, connections, environments, and the sources, tables and columns of each data warehouse. It is the only place where this information is stored, and its constraints and procedures validate it.
- Introduce a **client registry**: the clients and the server on which each client's databases are deployed.
- Introduce an **environment topology** model: every client warehouse exists in DEV, QA and PROD, with a Landing layer that follows these rules:
  - one **common Landing database** per client, shared by all three environments, which holds copies of production source data, one table per source table that is shared;
  - one **Landing schema** in each environment's warehouse database, which holds the source tables specific to that environment (sample data in DEV, real data in QA and PROD).
- Introduce **warehouse metadata**: sources, tables and columns of each data warehouse, with each source table marked as landing in the common Landing database or in the environment's Landing schema.
- Introduce a **shared core of logging objects** (tables and stored procedures) that is deployed into every client warehouse, so that each warehouse logs its own loads on its own server.

Maryam only **records metadata** about the client servers and databases. Creating or deploying them is not part of this change.

Out of scope for this change (deferred, to be specified later):

- How the copies of production data in the common Landing database are selected, sampled or masked.
- Creating or provisioning client servers and databases, and deploying objects to them.
- Source connectors (SQL Server, PostgreSQL, MongoDB, Azure, Salesforce) and the actual data loading.
- Deployment pipelines and promotion between environments.
- The warehouse modelling layers beyond Landing (staging, dimensional models, marts).

## Capabilities

### New Capabilities

- `client-registry`: declaring clients, the server of each client and the connections used to reach its databases, all stored in the Maryam database.
- `environment-topology`: the DEV/QA/PROD environments per client warehouse, the common Landing database and the per-environment Landing schema.
- `core-logging`: the shared logging tables and stored procedures, deployed into every client warehouse, that record loads, steps and errors.
- `warehouse-metadata`: the metadata tables and stored procedures in the Maryam database that describe the sources, tables and columns of each data warehouse, and where each table lands.

### Modified Capabilities

None. The project has no existing specs.

## Impact

- **Repository:** the repo has no code yet. This change defines the first structure: SQL database projects for the Maryam database and for the warehouse core, with their tests and documentation.
- **Systems:** one central Maryam SQL Server database. Client servers and warehouse databases are only described by metadata; the logging core is the only part meant to be deployed into them.
- **Later changes:** deployment, source integration, data quality and the rules for the production copies in the common Landing will depend on the capabilities introduced here.
