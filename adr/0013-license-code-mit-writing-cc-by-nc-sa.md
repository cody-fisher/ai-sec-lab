# 0013. License the code under MIT and the writing under CC BY-NC-SA 4.0

- Status: Accepted
- Date: 2026-12-02
- Related: ADR 0006 (learning repos private), ADR 0008 (Claude Code files
  stay out of git)
- Security impact: see
  `../security-reviews/00-workstation-and-repo.md` and
  `../security-reviews/01-aws-lab-access.md`

## Context

`ai-sec-lab` has been public since it was created on 2026-11-22. Some docs
assumed it was private or would go public later (review 00 listed it as a
private repo; ADR 0008 speaks of a repo that "will go public"). Everything
committed so far is already published.

Without a license, a public repo is "all rights reserved": people can read
it on GitHub but can't legally reuse anything in it. I want others to learn
from it, and the code is ordinary lab scaffolding. The writing (notes, ADRs,
reviews) is the original work: I want it open to read and adapt, but not
resold by others.

A license can be changed later, but copies taken under the old one keep its
terms, so it is hard to reverse.

## Decision

1. **Code is MIT** (`LICENSE`): Terraform, scripts, CloudFormation,
   configuration, and code blocks inside the Markdown.
2. **Writing is CC BY-NC-SA 4.0** (`LICENSE-docs.md`): every Markdown file.
   Others may share and adapt it with credit, non-commercially, under the
   same license.
3. Quoted material (exam questions, AWS documentation) belongs to its
   authors and is excluded from both.
4. The README's License section states the split.
5. Account-specific identifiers stay out of the repo: policy documents use
   placeholders such as `<ACCOUNT_ID>`.

## Options considered

1. MIT for code, CC BY-NC-SA 4.0 for writing. Chosen. Commands and
   scaffolding can be reused freely, while no one else can sell the writing;
   as the copyright holder I can still use it commercially. The cost is two
   licenses and a rule for which applies where.
2. MIT (or Apache-2.0) for everything. Rejected: anyone could repackage
   and sell the notes.
3. CC BY 4.0 for the writing. Rejected for now: the most open choice, but it
   allows commercial reuse. It can be loosened to this later; tightening is
   what can't be undone.
4. No license. Rejected: the repo is public to be learned from, and without
   a license no one may reuse even a command.
5. Make the repo private. Rejected: it's a portfolio, and its history is
   already public.

## Consequences

- Positive: readers know what they may reuse; GitHub shows MIT on the repo
  page.
- Positive: no one else can sell the writing, and commercial use stays
  with me as the copyright holder.
- Negative: NonCommercial isn't "open source" by the OSI definition, so the
  writing is open to read and adapt but not open source.
- Negative: contributions from others would come under these licenses;
  with none expected, there is no contributor agreement.

## Security review

Full reviews:
[`security-reviews/00-workstation-and-repo.md`](../security-reviews/00-workstation-and-repo.md)
and
[`security-reviews/01-aws-lab-access.md`](../security-reviews/01-aws-lab-access.md).

The licenses change no trust boundary, but recording that the repo is public
does. A full-history gitleaks scan (2026-12-02, 45 commits) found no
secrets. The account ID and admin user name were published in
`projects/ans-labs/iam/trust.json`; they are now placeholders, but they stay
in history. That is accepted: neither is a credential, the user has MFA and
no access keys, and rewriting public history wouldn't remove existing
copies.

## Verification

- The repo page on GitHub shows the MIT license.
- `git grep -E '[0-9]{12}'` finds no account ID outside documentation
  examples.

## Known gaps and when to revisit

- The writing license may be too strict or too loose. Revisit when: someone
  asks to reuse the notes commercially.
