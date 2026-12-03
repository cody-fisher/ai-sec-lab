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
- Kubernetes: OWASP Kubernetes Top 10, the NSA/CISA Kubernetes
  Hardening Guide and the CIS Kubernetes Benchmark.
- AWS: CIS AWS Foundations Benchmark and the Well-Architected Security
  Pillar.
- Pipelines and builds: OWASP Top 10 CI/CD Security Risks and SLSA.
- Governance: [NIST AI RMF][ai-rmf], its
  [Generative AI Profile][ai-600-1] and NIST SSDF (SP 800-218).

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
[ai-rmf]: https://airc.nist.gov/airmf-resources/airmf/5-sec-core/
[ai-600-1]: https://nvlpubs.nist.gov/nistpubs/ai/NIST.AI.600-1.pdf
[four-q]: https://shostack.org/files/papers/The_Four_Question_Framework.pdf
[adr]: https://www.martinfowler.com/bliki/ArchitectureDecisionRecord.html
[sdl]: https://www.microsoft.com/en-us/securityengineering/sdl/practices/secure-by-design
