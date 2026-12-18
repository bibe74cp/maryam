# Maryam

**Build, deploy and maintain data warehouse and data integration projects, on the Microsoft stack and beyond.**

> **Status:** early design. Work started in December 2026. The first public release is planned for **May 12th, 2027**. Nothing described below should be read as already implemented unless it says so.

## Why "Maryam"?

Maryam is named after [Maryam Mirzakhani](https://en.wikipedia.org/wiki/Maryam_Mirzakhani) (1977–2017), the Iranian mathematician who, in 2014, became the first woman to be awarded the Fields Medal, for her work on the geometry and dynamics of Riemann surfaces and their moduli spaces.

The first public version of this project will be released on **May 12th**, the [Women in Mathematics Day](https://may12.womeninmaths.org/), which marks her birthday. Naming a data tool after a mathematician is a small way to remember that data work, at its core, is about structure, rigor and care.

## What is this?

Maryam is a toolkit and a set of conventions for teams that build and run **data warehouses** and **data integration pipelines**. It is meant to take a project from first source connection to long-term maintenance without every team reinventing the same plumbing.

The primary target is the **Microsoft data stack**, with **SQL Server** as the warehouse and the central engine. Data is expected to come from many places, not only SQL Server.

### Intended sources

| Source | Notes |
| --- | --- |
| SQL Server | The home turf, both as a source and as the target |
| PostgreSQL | Relational source |
| MongoDB | Document source, which needs flattening and schema inference |
| Azure | Azure data services and storage |
| Salesforce | SaaS / CRM source |

More sources can be added over time. Adding a new one should be a contained, well-documented task.

### Intended scope

The project is organised around the three verbs in its tagline:

- **Build:** define sources, staging, transformations and warehouse models in a consistent, reviewable and repeatable way.
- **Deploy:** move changes across environments (dev, test, production) predictably, with versioned artifacts and no manual drift.
- **Maintain:** keep the warehouse healthy over time through monitoring, data quality checks, schema change handling, documentation and lineage.

The exact shape of each area (CLI, libraries, templates, project scaffolding, or a mix) is still to be decided and will be documented here as it firms up.

## Principles

- **Condensed experience.** The project distils more than 25 years of hands-on data work: the patterns that held up, and the mistakes worth not repeating.
- **Boring where it matters.** Warehouses should be reliable, auditable and easy to reason about. Cleverness is reserved for places where it pays off.
- **Everything as code.** Definitions, deployments and checks live in version control and can be reviewed like any other change.
- **Source-agnostic by design.** SQL Server is the center of gravity, but no source should be a special case in the core model.
- **Built for teams.** The tool should help colleagues work on the same project consistently, and make onboarding straightforward.

## How it is developed

Maryam is developed **mostly with AI assistance**, guided by the author's long experience in data engineering. The human role is to set direction, define the standards and review the result. Contributions and generated code are held to the same bar: they must be understandable, tested and consistent with the principles above.

### Spec-driven development with OpenSpec

The project follows a **spec-driven workflow** using [OpenSpec](https://github.com/Fission-AI/OpenSpec). Changes start as written proposals and specs, and the AI implements them only after they have been reviewed and agreed.

- `openspec/specs/` holds the current specifications: what the system does today.
- `openspec/changes/` holds proposed changes, each with its proposal, design notes, spec deltas and task list. Completed changes are archived once merged into the specs.
- `openspec/config.yaml` holds the project context and rules that guide every proposal.

A typical change goes through these steps:

1. Propose it with `/opsx:propose "your idea"` in Claude Code.
2. Review and refine the generated proposal, specs and tasks.
3. Implement the tasks.
4. Archive the change, so the specs reflect the new behaviour.

Because the specs are the source of truth, the repository documents what Maryam does and why, in a form that humans and AI assistants can both work from.

## Roadmap

| Milestone | Target |
| --- | --- |
| Project kickoff and README | December 2026 |
| Architecture and scope decisions | To be defined |
| First public release | **May 12th, 2027** |

A more detailed roadmap will follow once the architecture is settled.

## Getting started

Not available yet. Installation and usage instructions will be added as the first components land.

## Contributing

The project is at too early a stage to accept external contributions. This section will be updated as the structure and workflow take shape.

## License

To be decided before the first public release.

## Author

Created by Alberto Turelli ([CodicePlastico](https://www.codiceplastico.com)) and colleagues.
