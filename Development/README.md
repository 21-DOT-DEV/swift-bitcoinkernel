# Development

Project process, planning, and source-maintenance artifacts. This is not user
documentation: the library's API reference lives in the DocC catalogs under
`Sources/*/`.

| Folder | Holds | Authoritative for |
|---|---|---|
| [`constitution.md`](constitution.md) | The development charter | How we build: principles, MUST/SHOULD/MAY, governance |
| [`Roadmap/`](Roadmap/README.md) | Phase plan and phase files | What we build and in what order |
| [`Specs/`](Specs/README.md) | One folder per feature — `plan.md` required, `spec.md`/`tasks.md`/`research.md` siblings added by role | How a single feature gets built |
| [`ADRs/`](ADRs/README.md) | Architecture decision records | Why a durable choice was made, and what it replaced |
| [`Guides/`](Guides/) | Operational guides | How one area of the repository is operated today and why its rules exist |
| [`Patches/`](Patches/) | Maintained upstream patches and their write-ups | Which local source changes must be reapplied after every vendor sync |

## What goes where

A plan describes one feature and stops being current when that feature merges.
A decision record captures one choice and stays true after the code around it
is rewritten. A guide explains how one area of the repository is operated today
and why its rules exist; the rules themselves stay in the `AGENTS.md` files,
and a guide is edited in place when practice changes. The split follows from
that:

- **Review changed the design?** Edit the plan so it describes what shipped.
  Do not append a note saying the plan is now wrong.
- **The reasoning outlives the feature?** It becomes an ADR. Findings that a
  review raised and the evidence refuted belong here too, so the same argument
  is not reopened later.
- **Everything else?** The commit message. It is already in the repository and
  it is already read.

Plans carry no status log, review log, or round-by-round history. That material
either graduates to an ADR or lives in version control.

## Status

Each plan's state lives in one place: the `status` field in its YAML
frontmatter (`Planned`, `In Progress`, `Implemented`). The index table in
`Specs/README.md` is generated from those fields, so the two cannot disagree.
