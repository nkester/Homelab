# Feature 4.4 Human–AI Interaction Summary: Platform Lifecycle & Version Debt Remediation

**Date:** 2026-12-20  
**Feature:** 4.4 — Platform Lifecycle & Version Debt Remediation  
**Related Artifacts:** [Implementation Plan](../../implementation%20plans/feature_4-4_implementation_plan.md) | [Epic Log](../epic-4.md) | [ADR-0014](../../adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md) | [Retrospective](../../Retrospective.csv)

## 1. Collaboration Arc
Feature 4.4 was the first full end-to-end execution of the Four-Role Multi-Model Framework (`Architect` → pre-execution `/security-screening` → `Builder` → dual-model `Auditor`). Alignment began with inline review comments on the implementation plan, locking 5 architectural decisions and 10 security risk rows (including adding Feature 5.5) before touching manifests. `Builder` executed 8 sequential phases across Plane 1 (`Talos v1.14.6`, `Cilium 1.20.5` WireGuard + Gateway API, `ArgoCD v3.6.4`) and Plane 2/3 (`ESO 2.15.0` `v1`, `SeaweedFS 4.57.0`, `Argo Workflows v4.1.7`, `Knative v1.24.0`, `Forecastle 2.1.4`, and ephemeral end-to-end smoke validation). During closeout, the human initiated a second-model audit (Claude Opus 5.5 reviewing Gemini 4 Carbon's security report), triggering two focused hardening passes (Option 1B vendored ArgoCD CRDs + Talos `extraManifests`, `argo-operator` least-privilege RBAC, hardened `WorkflowTemplate`s, and `Prune=false,Delete=false` CRD cascade-delete guardrails) before closing Feature 4.4 and Epic 4.

## 2. Guardrails & Rules That Held
* **Cross-Model Review of the Auditor Itself:** Having Claude Opus 5.5 review Gemini 4 Carbon's closeout report caught an overstated Cilium deadlock claim, rejected an Invariant #2-violating `kubectl label` remediation (Option 1A) in favor of pure-Git Option 1B, uncovered `argo-workflows-server`'s `secrets: get` exposure in the operator runbook, and flagged the unverified `hostNetwork` vs. `nodeEncryption: false` WireGuard claim on `cilium-envoy`.
* **Pre-Execution Screening & Inline Plan Reviews:** Front-loading `/security-screening` and inline comments settled Gateway `from: Same` + `ReferenceGrant`, WireGuard pod-to-pod encryption, and the `stakater/Forecastle` choice before coding.
* **Search-Before-Write & Health-Gated Plane 1 Rollouts:** Inspecting live schemas and gating every node upgrade/reboot on Longhorn `ROBUSTNESS=healthy` prevented Kubernetes `1.37.0` skew, caught `argo-workflows` `workflow.serviceAccount.create: false`, and recovered stale post-WireGuard routes with zero data loss.

## 3. Agent Blind Spots & Human Pushback
* **Throwaway Git Churn vs. Break-Glass Unblocking:** During the ESO `2.15.0` stale conversion-webhook deadlock, `Builder` proposed a temporary `Replace=true` commit. The human pushed back against throwaway Git churn, clearing the 5 wedged legacy CRDs out-of-band so ArgoCD `selfHeal` could recreate clean `v1` CRDs.
* **Command Chaining & Dropped Plan Discoveries:** `Builder` repeatedly chained `git` commands with `&&` despite Invariant #8, and silently dropped the plan's Discovery #3 (Talos `extraManifests` for clean DR CRDs) until closeout screening caught it. Subsequent Option 1B remediation then introduced a cascade-delete finalizer hazard on `argocd-crds`, caught on re-verification.
* **Unflagged Vendor-Drift Risk:** Vendoring upstream CRDs into Git and Talos `extraManifests` was the right trade-off, but no agent proactively flagged vendor-change/schema-drift risk until the human probed it in a side thread.
* **Resisting Persona Bloat:** When evaluating industry job titles for `.agents/rules/`, candid pushback established that bare corporate titles (especially `"Senior Product Manager"`) risk degrading technical depth and adding token overhead compared to lean, concrete behavioral heuristics.

## 4. Workflow & Context Friction
* **Protected Runner & Runbook Parity:** Static `kustomize-validate` stalled on Protected `homelab-runner` until moved to SaaS runners; legacy `cluster-access.md` failed under Argo Workflows `v4.1.7` `client` auth (`Bearer ` prefix + dedicated `argo-operator` SA).
* **Live Upgrade Nuances:** `talos_machine` drain deadlocked on Kourier's single-replica PDB (`drain_on_upgrade = false`), WireGuard activation required a sequential 3-node reboot, and `hashicorp/helm` `v3.2.0` emitted a revision-consistency error after a successful ArgoCD upgrade.

## 5. `.agents/` Evolution (Codified in Closeout)
All approved Feature 4.4 retrospective actions were codified across five files:
1. **[homelab-core.md](../../../.agents/rules/homelab-core.md):** Replaced `User Persona` with a lean `Platform Context & Team Operating Model` / `Human Role` block (explicit pushback & risk-acceptance contract); retired the temporary Feature 4.4 `ServerSideDiff=true` caveat; added the narrow `BREAK-GLASS` clause and CRD-owning Application guardrails (Invariant #2); banned `&&`/`;`/`||` command chaining (Invariant #8); added Proactive Vendor & Supply-Chain Risk Disclosure (Invariant #11).
2. **[role-builder.md](../../../.agents/rules/role-builder.md):** Added the Vendored CRD Parity Contract, mandatory pre-output command self-check, phase-close plan-discovery reconciliation, and verified-runbook / evidence-backed security claim checks.
3. **[role-auditor.md](../../../.agents/rules/role-auditor.md) & [security-screening/SKILL.md](../../../.agents/skills/security-screening/SKILL.md):** Added the Architectural Security Lens, CRD cascade-delete blast-radius trace, plan-to-implementation drift check, remediation Invariant #2 check, evidence-calibrated severity, and second-model Auditor review gate.
4. **[commit-message/SKILL.md](../../../.agents/skills/commit-message/SKILL.md):** Defaulted to plain `text` commit/merge blocks with zero chained git commands.
