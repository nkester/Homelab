---
name: security-screening
description: Execute a red-team cybersecurity, Zero-Trust, IAM/RBAC, and secret-leakage audit pinned specifically to Gemini 4 Carbon or Claude Opus prior to closing out any feature.
---

# Feature Closeout Security Screening (Carbon / Opus-Pinned)

Objective: Perform an independent, adversarial DevSecOps and cybersecurity review of all infrastructure, IAM, network, container, and documentation changes introduced during a feature before marking it `Done` or merging to protected branches (which mirror publicly to GitHub).

## 0. Mandatory Gemini 4 Carbon / Claude Opus Model Gate

This skill MUST execute on **Gemini 4 Carbon** or the **Claude Opus** family:
1. **Check Active Model:** Inspect your active runtime model context:
   - **If currently running on Gemini 4 Carbon (`Medium` or `High`) or Claude Opus (`Medium` or `High`):** Proceed directly in-place with Steps 1–6 below.
   - **If currently running on Gemini 4 Neon, Hydrogen, Claude Sonnet, or any lighter model:** Do **NOT** grade the feature on the current model. Instead, spawn a single read-only Swarm verifier worker pinned explicitly to Carbon:
     ```json
     {"action": "add", "name": "carbon-sec-audit", "model": "gemini-4-carbon-medium", "workspace": "inherit", "brief": "Execute .agents/skills/security-screening/SKILL.md Steps 1-6 against the current feature branch diff and working tree (strictly read-only—modify zero files). Post the complete structured Severity Report to the board."}
     ```
     Once `carbon-sec-audit` posts its report, call `swarm({"action": "kill", "name": "carbon-sec-audit"})` immediately so zero idle workers remain, and present its exact findings to the user. *(Alternatively, if swarm quota is constrained, halt and ask the user to switch the UI Model Selector to **Gemini 4 Carbon** or **Claude Opus** and re-invoke `/security-screening`).*

## Audit Scope (Read-Only)

Inspect `git status -sb`, `git log` on the active feature branch against its parent `Epic-*` branch, and all added/modified manifests, HCL, scripts, and docs across five security domains:

### 1. Zero-Token-in-Git & Public Mirror Leakage (CRITICAL)
- Scan diffs and untracked files (verified against `.gitignore`) for plaintext or Base64 credentials, PATs, Service Account JSON keys, private keys, `.env` files, `.tfstate` artifacts, internal personal emails/identifiers unintended for public GitHub, or placeholder secret strings.
- Confirm all runtime secrets flow exclusively via `ExternalSecret` (`ClusterSecretStore`) or documented out-of-band state.

### 2. IAM, RBAC & Cryptographic Blast Radius
- **Kubernetes RBAC:** Flag wildcard verbs/resources (`*`), `cluster-admin` bindings where namespaced `RoleBinding` suffices, or unnecessary `automountServiceAccountToken` exposure.
- **Cloud / External IAM (GCP, GitLab):** Verify resource-level scoping (e.g., ManagedZone-level or Bucket-level IAM bindings rather than broad project-wide `Owner`/`Editor`/`Admin` roles) and confirm Organization Policy overrides (such as `disableServiceAccountKeyCreation`) are restricted to the minimum project boundary.

### 3. Container, Pod & Supply-Chain Hardening
- Verify workload pods enforce least-privilege `securityContext` (`runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`) unless explicitly justified by CNI/CSI host requirements.
- Check image tags (no mutable `:latest`), FOSS license compliance, and upstream EOL/deprecation status (ensuring any interim EOL component is isolated and tracked in an ADR + Roadmap remediation item).

### 4. Network Boundary, DNS & TLS Exposure
- Confirm zero unintended WAN exposure and verify any public DNS records for private services resolve strictly to non-routable RFC 1918 VIPs.
- Verify TLS enforcement (`ssl-redirect` / `force-ssl-redirect`, valid `ClusterIssuer`, least-privilege SAN scope avoiding internal hostname enumeration in CT logs) and deterministic Cilium LB-IPAM VIP pinning.

### 5. IaC & GitOps State Safety
- Verify OpenTofu `init-state.sh` scripts unconditionally hard-pin `STATE_NAME` after sourcing `.env` (preventing cross-state destruction).
- Verify ArgoCD `Application` `prune` settings cannot accidentally destroy stateful PVCs/data planes, and confirm automation/job scripts enforce `set -euo pipefail` (or `set -eu` for POSIX `sh`).
- **Cascade-Delete Blast Radius:** For every `Application` that owns `CustomResourceDefinition`s, trace what a single `git rm` of its manifest would garbage-collect (CRD deletion removes every Custom Resource of that kind cluster-wide). Require `prune: false`, no `resources-finalizer.argocd.argoproj.io`, and `argocd.argoproj.io/sync-options: Prune=false,Delete=false` on the CRDs.
- **Plan-to-Implementation Drift:** Confirm every *Critical ABW Discovery* in the feature's implementation plan was implemented or explicitly deferred.

## 6. Structured Output Report & Closeout Gate

Present a concise table sorted by severity (`CRITICAL`, `HIGH`, `MEDIUM`, `LOW`, `INFO`):

| Domain | Status (`PASS` / `WARN` / `FAIL`) | Severity | File / Resource | Finding & Declarative Remediation |
| :--- | :--- | :--- | :--- | :--- |

- **Gate Rule:** Any `CRITICAL` or `HIGH` (`FAIL`) finding **blocks feature closeout**. Propose the exact declarative GitOps/IaC remediation and re-verify before allowing `/retrospective` to mark the feature `Done`.
- **Remediation Invariant Check:** Before recommending any remediation option, verify it complies with `.agents/rules/homelab-core.md` (especially Invariant #2 — no imperative `kubectl` mutation outside a user-approved `BREAK-GLASS`). Never recommend a non-compliant option as the preferred path.
- **Evidence-Calibrated Severity:** Base severity on verified behavior (live read-only checks or upstream source), not assumed worst cases; state explicitly when a claim is unverified.
- **Second-Model Review:** When the report contains any `HIGH`/`CRITICAL` finding or proposes a CLI-side remediation, recommend the user obtain an independent review from the other Auditor model (Gemini 4 Carbon ↔ Claude Opus) before Builder implements remediations.
