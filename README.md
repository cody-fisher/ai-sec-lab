# ai-sec-lab

**A hands-on lab for learning how to give AI agents a verifiable identity, and
how to keep them inside the lines once they have one.**

I'm a cloud infrastructure automation engineer. I'm comfortable with Terraform,
GitLab pipelines, AWS, OPA and Go. I am *not* yet an expert in Kubernetes,
workload identity, service meshes or AI agents. This repo is where I'm learning
them in public, one working piece at a time, between November 2026 and July 2027.

Everything here is built to be torn down and rebuilt from code. Every phase ends
with something that runs, plus notes on what I learned and what broke along the
way.

---

## Why this lab exists

AI agents are starting to run inside enterprise environments. They call models,
use tools, read data and act on people's behalf. That raises questions I want to
be able to answer with working examples rather than slides:

- **Identity:** How does an agent prove *which* workload it is, without a
  long-lived secret it could leak?
- **Access:** How do we let an agent reach AWS, other services and tools with
  only the access it needs?
- **Delegation:** When an agent acts *for* a user, how do we carry both
  identities through every call?
- **Containment:** If an agent is tricked by a prompt injection, what stops it
  from calling out, moving sideways or escaping its sandbox?
- **Visibility:** Can we see, after the fact, which agent did what, as whom, and
  why it was allowed?

I don't know all the answers yet. The point of this lab is to find them by building.

## What I'm building toward

By the end, the lab should run one end-to-end system: an MCP-based agent inside
a service mesh, with a SPIFFE identity, policy enforced at an AI gateway,
sandboxed tools and a full audit trail.

```mermaid
flowchart LR
    user(("User")) --> idp["Keycloak<br/>(user identity)"]
    idp --> agent

    subgraph mesh["Kubernetes + Istio ambient (mTLS everywhere)"]
        spire["SPIRE<br/>workload identity"]
        agent["AI agent"]
        gw["agentgateway<br/>AI-aware policy"]
        opa["OPA<br/>fine-grained authz"]
        tools["MCP tool servers"]
        sandbox["Sandboxed code runner<br/>(gVisor)"]
        console["Trust Console<br/>audit + visibility"]

        spire -. "SVIDs" .-> agent
        spire -. "SVIDs" .-> tools
        agent --> gw
        gw --> opa
        gw --> tools
        tools --> sandbox
        gw -. "decision logs" .-> console
    end

    gw --> llm["LLMs<br/>Ollama (local) · Bedrock"]
    spire -. "OIDC federation" .-> aws["AWS IAM<br/>(no static keys)"]
```

## Roadmap

```mermaid
gantt
    title ai-sec-lab roadmap (2026–2027)
    dateFormat YYYY-MM-DD
    axisFormat %b
    section 0 · Lab
    Lab        :p0, 2026-11-22, 2026-12-06
    section 1 · Identity
    SPIRE      :p1, 2026-12-07, 2027-01-17
    section 2 · EKS
    SPIRE HA   :p2, 2027-01-18, 2027-03-14
    section 3 · Mesh
    Gateway    :p3, 2027-03-15, 2027-04-25
    section 4 · Agent
    Red team   :p4, 2027-04-26, 2027-06-13
    section 5 · Demo
    Write-up   :p5, 2027-06-14, 2027-07-31
```

| Phase | Dates | What I'm learning | What I'll have built | Status |
| --- | --- | --- | --- | --- |
| 0 | Nov 22 – Dec 6 | Kubernetes basics, how LLMs work | Three-node `kind` cluster, local model via Ollama | 🟡 In progress |
| 1 | Dec 7 – Jan 17 | OAuth/OIDC, SPIFFE/SPIRE, AWS federation | SPIRE on `kind` with Go mTLS; a pod reaching AWS with no keys | ⚪ Not started |
| 2 | Jan 18 – Mar 14 | Running Kubernetes for real, PKI, trust domains | HA SPIRE on EKS with KMS, Private CA, federation and audit | ⚪ Not started |
| 3 | Mar 15 – Apr 25 | Istio ambient, Gateway API, AI gateways | Identity-based policy and egress control with agentgateway | ⚪ Not started |
| 4 | Apr 26 – Jun 13 | Agents, MCP, delegation, sandboxing, attacks | Secured MCP agent, red-team report, AgentCore comparison | ⚪ Not started |
| 5 | Jun 14 – Jul 31 | Communicating architecture | Reference architecture, ADRs, recorded demo | ⚪ Not started |

Certifications I'm working toward alongside the lab: AWS Advanced Networking
(ANS-C01), AWS Security Specialty (SCS-C03) and CKA. Their labs follow [ADR
0009](adr/0009-certification-labs.md): Terraform builds the scaffolding, the
exam subject is built by hand, everything is torn down the same day.

| Cert | Exam | Labs | Notes | Lab index and commands |
| --- | --- | --- | --- | --- |
| ANS-C01 | 2026-12-12 | [projects/ans-labs](projects/ans-labs/) | [notes/ans](notes/ans/) | [reference/topics/ans-c01](reference/topics/ans-c01.md) |
| SCS-C03 | *after ANS* | *projects/scs-labs (planned)* | | |
| CKA | *Phase 2* | cluster labs in [projects](projects/) | [notes](notes/) | [reference/topics/kubernetes](reference/topics/kubernetes.md) |

## Repository layout

```text
ai-sec-lab/
├── clusters/      # kind and EKS cluster definitions
├── projects/      # one folder per hands-on project, each with its own README
├── console/       # Trust Console: Go backend, Postgres schema, React frontend
├── notes/         # what I learned, numbered in the order I learned it
├── reference/     # command cheatsheets by tool, and topic indexes
├── adr/           # architecture decision records
├── security-reviews/ # one security review per system
├── docs/          # how decisions and reviews are written
└── README.md
```

## How I'm approaching this

- **Build first, then explain.** Each topic gets a working example before it
  gets a write-up.
- **Break things on purpose.** Every note includes an "Experiments" section:
  what I broke, what I expected and what actually happened.
- **Reproducible or it didn't happen.** Clusters, infrastructure and
  configuration live in code. Nothing is clicked together by hand, except the
  exam subject in certification labs, on purpose ([ADR
  0009](adr/0009-certification-labs.md)).
- **No secrets in this repo.** The whole point is workload identity; there
  should be nothing to leak.
- **Write down decisions.** When I choose one approach over another, an ADR in
  `adr/` records why.
- **Keep a list of what I don't know.** Each note ends with open questions.
  Answering them drives the next step.

## Security reviews

Each system has a review in [`security-reviews/`](security-reviews/): its
threat model, framework mapping, blast radius, least privilege and the gaps
I've accepted for now. The method is in
[`docs/security-practice.md`](docs/security-practice.md).

| System | Review | Known gaps |
| --- | --- | --- |
| Lab workstation, dotfiles and repos | [00](security-reviews/00-workstation-and-repo.md) | [gaps](security-reviews/00-workstation-and-repo.md#5-known-gaps) |
| AWS lab access from the workstation | [01](security-reviews/01-aws-lab-access.md) | [gaps](security-reviews/01-aws-lab-access.md#5-known-gaps) |
| Lab cost guardrails | [02](security-reviews/02-cost-guardrails.md) | [gaps](security-reviews/02-cost-guardrails.md#5-known-gaps) |
| Local model server (Ollama on Windows) | [03](security-reviews/03-local-model-server.md) | [gaps](security-reviews/03-local-model-server.md#5-known-gaps) |

## Learning log

| # | Note | Topic |
| --- | --- | --- |
| 00 | [Anatomy of my kind cluster](notes/00-cluster.md) | Kubernetes components |
| 01 | *coming next* | |
| 02 | [SPIRE quickstart on kind](notes/02-spire-quickstart.md) | SPIRE quickstart: node and workload attestation |

## Running it locally

**Prerequisites:** WSL2 (Ubuntu 24.04) or macOS, Docker, and `kubectl`, `kind`,
`helm` and `go` (installed with Homebrew).

```bash
git clone <this-repo> && cd ai-sec-lab
kind create cluster --config clusters/lab.yaml
kubectl get nodes
```

Each project folder has its own README with setup steps.

## What this lab is not

- Not production guidance. It's a learning environment, and some shortcuts are
  noted where I took them.
- Not tied to any one employer's environment. Products are used to learn
  patterns that apply broadly.
- Not finished. Expect rough edges in later phases until I get there.

## Key references

- [Kubernetes documentation](https://kubernetes.io/docs/home/)
- [SPIFFE / SPIRE](https://spiffe.io) and the free book *[Solving the Bottom Turtle](https://spiffe.io/book)*
- [Istio ambient mode](https://istio.io/latest/docs/ambient/)
- [agentgateway](https://agentgateway.dev)
- [Model Context Protocol](https://modelcontextprotocol.io)
- [OWASP Top 10 for Agentic Applications](https://genai.owasp.org/resource/owasp-top-10-for-agentic-applications-for-2026/)

## License

- **Code** (Terraform, scripts, configuration, and code blocks in the docs):
  [MIT](LICENSE).
- **Writing** (every Markdown file: notes, ADRs, security reviews, READMEs):
  [CC BY-NC-SA 4.0](LICENSE-docs.md). Share and adapt it with credit, not
  commercially, under the same license.

Why the split: [ADR 0013](adr/0013-license-code-mit-writing-cc-by-nc-sa.md).
