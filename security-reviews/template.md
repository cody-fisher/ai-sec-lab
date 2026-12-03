# Security review: {project or change}

_Date: YYYY-MM-DD · Scope: {what this covers} · Related: ADR NNNN ·
Status: draft | reviewed_

## 1. Threat model

**What I'm protecting:** {assets: credentials, data, access,
availability}

**Data flow and trust boundaries:** {a diagram or numbered list of
components, with each boundary marked}

| Boundary | Spoofing | Tampering | Repudiation | Info disclosure | Denial of service | Elevation of privilege |
| --- | --- | --- | --- | --- | --- | --- |
| {A ↔ B} | | | | | | |

## 2. Framework mapping

Name each item with its list and edition, for example "OWASP Top 10 for
LLM Applications (2026): Unbounded Consumption".

| Framework item | Applies because | How it's handled | Status |
| --- | --- | --- | --- |
| {e.g. CICD-SEC-6 Insufficient Credential Hygiene} | | | done / partial / gap |

## 3. Blast radius and rollback

| If this goes wrong | What breaks | How I'd notice | How I undo it |
| --- | --- | --- | --- |
| | | | |

## 4. Least privilege

| Identity | Can do today | Needs to do | Action |
| --- | --- | --- | --- |
| | | | |

## 5. Known gaps

- [ ] {gap}: {why it's acceptable for now, and what a production version
  would do}

## Before sharing

- [ ] `gitleaks` over the full history
- [ ] No long-lived credentials in the repo, CI or docs
- [ ] Images pinned by digest and signed; Actions pinned to a commit SHA
  (once these exist)
- [ ] TLS or mTLS on every hop; no secrets in logs, URLs or shell history
- [ ] README links this review and lists the known gaps

## Change log

- YYYY-MM-DD: {what changed in the system or in this review}
