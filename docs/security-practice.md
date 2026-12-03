# Security practice

How this repo records decisions and risks. Decisions go in
[`../adr/`](../adr/); security reviews, one per system, go in
[`../security-reviews/`](../security-reviews/).

## Every security review includes

- A threat model: data flow, trust boundaries, STRIDE.
- A framework mapping by risk name and edition.
- Blast radius and rollback, with the exact undo commands.
- Least privilege for each identity involved.
- Known gaps, each with what a production version would do.
- A pre-share checklist and a change log.

## Threat modeling

Each model answers four questions: what are we working on, what can go
wrong, what are we going to do about it, and did we do a good job.

The data-flow diagram uses five element types: external entities,
processes, data stores, data flows and trust boundaries. Each element
and each flow that crosses a boundary is checked with STRIDE.

## STRIDE

- Spoofing breaks authentication. Typical controls: workload
  attestation, mTLS, signed tokens.
- Tampering breaks integrity. Typical controls: signatures, hash
  pinning, read-only mounts.
- Repudiation breaks non-repudiation. Typical controls: per-workload
  identity, audit logs, the RFC 8693 `act` claim.
- Information disclosure breaks confidentiality. Typical controls:
  least privilege, egress control, recipient allowlists.
- Denial of service breaks availability. Typical controls: rate limits,
  quotas, timeouts.
- Elevation of privilege breaks authorization. Typical controls: token
  exchange to narrower scopes, per-tool authorization, policy as code.

Categories that apply to each element type:

- External entity: spoofing, repudiation.
- Process: all six.
- Data store: tampering, information disclosure, denial of service,
  and repudiation when the store holds logs.
- Data flow: tampering, information disclosure, denial of service.

### AI agents

Agent threats are mapped to STRIDE first, then to the agentic lists:

- Prompt injection: tampering with instructions, usually leading to
  information disclosure or elevation of privilege.
- Tool poisoning and changed tool definitions: tampering, plus spoofing
  when the tool server's identity is not verified.
- Token passthrough: elevation of privilege and repudiation. Token
  exchange fixes both by issuing a narrower token that names the agent.
- Runaway loops and token floods: denial of service and cost.
- Memory and context poisoning: tampering that persists.

Any agent design is also checked for the [lethal trifecta][trifecta]:
private data, untrusted content and a way to send data out. If all
three are present, one is removed or tightly controlled.

## Framework mapping

Findings are labeled with the risk name and edition, for example
"OWASP Top 10 for LLM Applications (2026): Unbounded Consumption".
Numbers change between editions; names mostly do not.

Frameworks by area:

- AI components: [OWASP Top 10 for LLM Applications][owasp-genai],
  [OWASP Top 10 for Agentic Applications 2026][owasp-agentic],
  [OWASP MCP Top 10][owasp-mcp] (beta) and [MITRE ATLAS][atlas].
- Workload identity: OWASP Non-Human Identities Top 10.
- Kubernetes: [OWASP Kubernetes Top 10][owasp-k8s], the NSA/CISA
  Kubernetes Hardening Guide and the [CIS Kubernetes Benchmark][cis-k8s].
- AWS: [CIS AWS Foundations Benchmark][cis-aws] and the
  [Well-Architected Framework][waf] ([Security Pillar][waf-sec]).
- Pipelines and builds: [OWASP Top 10 CI/CD Security Risks][owasp-cicd]
  and [SLSA][slsa].
- Governance: [NIST AI RMF][ai-rmf], its
  [Generative AI Profile][ai-600-1] and NIST SSDF (SP 800-218).

Editions cited in the reviews today:

- OWASP Top 10 for LLM Applications 2026 (published August 2026) and
  OWASP Top 10 for Agentic Applications 2026.
- OWASP Top 10 CI/CD Security Risks 2022 and OWASP Kubernetes Top 10
  2022.
- CIS AWS Foundations Benchmark v7.0.0 (April 2026).
- AWS Well-Architected Framework 2024. AWS reorganized the framework on
  2026-11-16 into Cloud Foundations and Cloud Workloads; re-map the
  SEC and COST question numbers when a review is next updated.

## References

- [Shostack, The Four Question Framework][four-q]
- [Threat Modeling Manifesto](https://threatmodelingmanifesto.org/)
- [Fowler, Architecture Decision Record][adr]
- [Microsoft SDL: secure design review and threat modeling][sdl]

[trifecta]: https://simonwillison.net/2025/Jun/16/the-lethal-trifecta/
[owasp-genai]: https://genai.owasp.org/
[owasp-agentic]: https://genai.owasp.org/top-10-for-agentic-applications-2026/
[owasp-mcp]: https://owasp.org/www-project-mcp-top-10/
[atlas]: https://atlas.mitre.org/
[owasp-k8s]: https://owasp.org/www-project-kubernetes-top-ten/
[cis-k8s]: https://www.cisecurity.org/benchmark/kubernetes
[cis-aws]: https://www.cisecurity.org/benchmark/amazon-web-services
[waf]: https://docs.aws.amazon.com/wellarchitected/latest/framework/framework.html
[waf-sec]: https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/welcome.html
[owasp-cicd]: https://owasp.org/www-project-top-10-ci-cd-security-risks/
[slsa]: https://slsa.dev/
[ai-rmf]: https://airc.nist.gov/airmf-resources/airmf/5-sec-core/
[ai-600-1]: https://nvlpubs.nist.gov/nistpubs/ai/NIST.AI.600-1.pdf
[four-q]: https://shostack.org/files/papers/The_Four_Question_Framework.pdf
[adr]: https://www.martinfowler.com/bliki/ArchitectureDecisionRecord.html
[sdl]: https://www.microsoft.com/en-us/securityengineering/sdl/practices/secure-by-design
