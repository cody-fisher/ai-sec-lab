# Security reviews

One review per system: what it protects, what could go wrong, and what
is done about it. Each review is a living document, updated when its
system changes. ADRs record the decisions; reviews record the risks
those decisions leave. New reviews start from
[template.md](template.md).

## What every review contains

1. **Threat model:** assets, a data-flow list with trust boundaries, and
   a STRIDE table with one row per boundary.
2. **Framework mapping:** each item named with its list and edition, why
   it applies, how it's handled, and a status (done, partial or gap).
3. **Blast radius and rollback:** what breaks, how I'd notice, and the
   exact undo.
4. **Least privilege:** each identity's rights today, what it needs, and
   the action.
5. **Known gaps:** why each is acceptable for now, and what a production
   version would do.
6. **Before sharing:** the pre-share checklist.
7. **Change log:** one dated line per change to the system or review.

Method details, including STRIDE per element and the framework list, are
in [`../docs/security-practice.md`][practice].

## Rules

- One review per system. A decision that changes a system updates that
  system's review in the same PR, and the ADR links to it.
- Every STRIDE cell says something specific or "n/a". An empty cell
  means "not checked yet".
- Every row in the framework mapping has a status. "Gap" is allowed and
  honest; a missing row is not.
- Items marked **(verify)** are assumptions to check, not facts.
- Update the review when a data flow, trust boundary, identity or
  external dependency changes, and add a change-log line.

## Index

Related ADRs are the ones each review links to today; add more as you
update them.

| # | System | Related ADRs | Status |
| --- | --- | --- | --- |
| [00](00-workstation-and-repo.md) | Lab workstation, dotfiles and repos | 0002, 0004, 0005, 0006, 0008, 0010 | draft |
| [01](01-aws-lab-access.md) | AWS lab access from the workstation | 0005, 0007, 0009 | draft |
| [02](02-cost-guardrails.md) | Lab cost guardrails | 0007, 0010, 0011 | draft |
| [03](03-local-model-server.md) | Local model server (Ollama on Windows) | 0012 | draft |

[practice]: ../docs/security-practice.md
