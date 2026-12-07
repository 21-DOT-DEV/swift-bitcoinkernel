# Pull request descriptions

The authoritative format for pull request bodies in this repository. The body becomes the squash-merge commit body, so write it as permanent text a stranger can read months later — but optimize first for the reviewer deciding whether the change is safe to merge.

Derived from the project's own merged pull requests, the merged conventions of `bboerst/stratum-work` and `21-DOT-DEV/swift-secp256k1` (both produced by instruction, not templates), and the empirical literature on review information needs. Enforcement is social: there is no automated checker, and none is planned — a checker can verify that a heading exists, never that the text under it is true.

## Required minimum

Every pull request, however small, has exactly three sections:

```markdown
## Problem

## Change

## Evidence
```

- **Problem** — what was broken, missing, or needed, in plain outcome language: what happens or fails to happen, not which component is responsible. For a feature, what was impossible before. One or two sentences for small changes.
- **Change** — what the change does and, when the approach is not obvious, why this approach over the alternatives. Do not restate the diff file by file; the reviewer can read the diff.
- **Evidence** — how the change was verified: commands run and their results, what CI proves, measurements with numbers. When a meaningful gap remains — an environment the change was not exercised in, a case no test reproduces — say so here in one honest sentence rather than implying completeness.

Length scales with consequence, not with diff size. A one-line fix can carry three one-sentence sections; a migration carries what the reviewer needs to judge it.

## Style

Concise means short, not dense. Density is the failure mode where every sentence carries three clauses and the reader must unpack each line before learning anything.

- **One idea per sentence.** If a sentence needs a semicolon or a second em-dash clause to finish its thought, split it into two sentences.
- **One fact per bullet.** Evidence bullets state a single command, measurement, or observation and its result. Sub-details get their own bullet or are cut.
- **No nested parentheticals.** A parenthetical inside a sentence is a warning sign; two means the sentence needs rewriting. Detail that matters gets its own sentence.
- **Plain outcome language.** Say what breaks or what happens, not which component is responsible. Name identifiers with a short plain-language gloss when the name alone would not tell a stranger what it is.
- **Cut before compressing.** When a section runs long, remove information rather than packing the same information into tighter sentences.

Compare sentence shapes against the exemplars rather than against a word count: `bboerst/stratum-work` pull requests average short declarative sentences, and they stay readable at three thousand words because no single line is hard to parse.

## Conditional sections

Add these only when the trigger genuinely applies, and delete the trigger consideration entirely when it does not. Never leave an empty or boilerplate section.

| Section | Trigger |
|---------|---------|
| `## Security implications` | **Mandatory** for security-relevant changes as defined in [`Development/constitution.md` § Security-Relevant Changes](../constitution.md#security-relevant-changes) — the constitution's list is authoritative and this guide does not narrow it |
| `## Breaking changes and consumer impact` | Public API or behavioral breaks: what consumers observe, what they must do, what is unchanged |
| `## Visual evidence` | User-visible interface changes in the demo apps: screenshots or screen recordings, both appearances where relevant |
| `## Before merge` / `## After merge` | Actions with verifiable state that must happen outside the diff itself — release obligations, deployment steps, follow-up verification. Most pull requests here have none |

Performance does not get its own section: a performance claim without numbers is not a claim, so measurements belong in **Evidence** whenever a performance assertion is made.

## Rejected habits

These invite boilerplate, false confidence, or unsupported claims, and do not belong in descriptions:

- **Process checklists** — "I have read the guidelines" boxes and merge-gate checkboxes. Evidence-free assertions of diligence.
- **Diff-size or jury-process justifications** — artifacts of specific tooling sessions, meaningless to future readers of the commit body.
- **Feedback-type requests on every pull request** — worthwhile on genuinely uncertain or risky work, noise as ritual.
- **A dedicated AI-authorship section** — attribution already lives in commit trailers; a section invites boilerplate without adding reviewable information.
- **Raw output dumps** — keep the reproduction detail and the result summary; link or drop the rest.

## Files in play

- `.github/pull_request_template.md` pre-fills the three required headings when a pull request is opened in the browser. It is a skeleton only — this guide is the explanation.
- `AGENTS.md` points agents here; agents composing pull requests through the API or `gh pr create --title/--body` never see the pre-fill, so the guide is the canonical source for them.
