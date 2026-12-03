# Feature 4.3: FOSS S3 Object Storage Migration (SeaweedFS / Garage) — Implementation Plan

Eliminate the deprecated MinIO supply-chain dependency ([ADR-0011](../adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md)) by deploying an actively maintained, unencumbered FOSS S3-compatible object storage backend via ArgoCD, migrating existing S3 bucket state with cryptographic verification, re-routing Argo Workflows artifact storage (and purging its hidden bundled MinIO instance) alongside Velero DR bucket staging, and cleanly decommissioning the MinIO Tenant, Operator, and Longhorn block volumes.

---

## 1. State Retrieval & Audit-Before-Write (ABW)

### Roadmap Alignment (`docs/HomeLab_Project_Roadmap.csv`)
* **Parent Epic:** Epic 4 (`Core Infrastructure Services`) — `In-progress`
* **Preceding Feature:** Feature 4.2 (`Ingress & cert-manager`) — `Done` (tagged `v2.4.2`)
* **Active Feature:** Feature 4.3 (`FOSS S3 Object Storage Migration (SeaweedFS / Garage)`) — `In-progress`
* **Git State:** Branch `32-feature-4-3-foss-s3-object-storage-migration-seaweedfs-garage` (clean working tree, 1 commit ahead of `origin` adding the Feature 4.2 interaction summary)
* **Definition of Done (DoD) Criteria:**
  1. FOSS S3 backend deployed via ArgoCD.
  2. Data migration from MinIO completed.
  3. Dependent workloads (Argo Workflows/Velero) re-routed to new S3 endpoint.
  4. MinIO operator and tenant cleanly decommissioned.

### Existing Files Audited
* [docs/HomeLab_Project_Roadmap.csv](../HomeLab_Project_Roadmap.csv)
* [docs/Retrospective.csv](../Retrospective.csv) (Features 0.2–4.2, specifically 3.2, 3.3, 3.4, 3.4-R, 3.5, 4.1, and 4.2)
* [docs/hardware_inventory.csv](../hardware_inventory.csv)
* [docs/adr/0008-object-storage-minio.md](../adr/0008-object-storage-minio.md), [docs/adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md](../adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md), [docs/adr/0012-ingress-tls-and-nginx-retirement.md](../adr/0012-ingress-tls-and-nginx-retirement.md), & [docs/adr/README.md](../adr/README.md)
* [docs/architecture/05-distributed-storage.md](../architecture/05-distributed-storage.md), [docs/architecture/07-object-storage-foundation.md](../architecture/07-object-storage-foundation.md), [docs/architecture/09-ingress-and-tls.md](../architecture/09-ingress-and-tls.md), & [docs/architecture/README.md](../architecture/README.md)
* [docs/logs/epic-3-refactor-hardware-and-state-consolidation.md](../logs/epic-3-refactor-hardware-and-state-consolidation.md) & [docs/logs/epic-4.md](../logs/epic-4.md)
* [docs/runbooks/cluster-access.md](../runbooks/cluster-access.md)
* [argocd/root-app.yaml](../../argocd/root-app.yaml), [argocd/apps/README.md](../../argocd/apps/README.md), [argocd/apps/minio-operator.yaml](../../argocd/apps/minio-operator.yaml), [argocd/apps/minio-tenant.yaml](../../argocd/apps/minio-tenant.yaml), [argocd/apps/longhorn.yaml](../../argocd/apps/longhorn.yaml), & [argocd/apps/argo-workflows.yaml](../../argocd/apps/argo-workflows.yaml)
* [infrastructure/storage/README.md](../../infrastructure/storage/README.md), [infrastructure/storage/minio/README.md](../../infrastructure/storage/minio/README.md), [infrastructure/storage/minio/tenant.yaml](../../infrastructure/storage/minio/tenant.yaml), & [infrastructure/storage/minio/tenant-secret.yaml](../../infrastructure/storage/minio/tenant-secret.yaml)
* [infrastructure/bootstrap/argo-workflows/kustomization.yaml](../../infrastructure/bootstrap/argo-workflows/kustomization.yaml), [infrastructure/bootstrap/argo-workflows/dag-workflow-template.yaml](../../infrastructure/bootstrap/argo-workflows/dag-workflow-template.yaml), & [infrastructure/bootstrap/argo-workflows/README.md](../../infrastructure/bootstrap/argo-workflows/README.md)

### Critical ABW Discovery: Dual MinIO Instances in Active Git State
Auditing the repository revealed **two distinct MinIO deployments** currently running on the cluster:
1. **Shared Storage Layer (`minio-operator` + `minio-tenant`):** Deployed in `minio-operator` and `minio-tenant` namespaces using `pgsty/minio:RELEASE.2026-08-04T00-00-00Z` backed by `4 x 50Gi` (`200Gi` logical / `400Gi` replicated) Longhorn PVCs.
2. **Hidden Sandbox MinIO inside `argo-workflows`:** [`infrastructure/bootstrap/argo-workflows/kustomization.yaml`](../../infrastructure/bootstrap/argo-workflows/kustomization.yaml) imports upstream `quick-start-minimal.yaml` (`v3.5.4`) and rewrites `minio/minio` to `pgsty/minio:RELEASE.2026-08-04T00-00-00Z`. Upstream `quick-start-minimal.yaml` bundles an ephemeral `Deployment/minio`, `Service/minio:9000`, plaintext `Secret/my-minio-cred` (`admin`/`password`), and `ConfigMap/artifact-repositories` inside `argo-workflows`.
* **Architectural Impact:** Decommissioning `minio-tenant` alone would leave `pgsty/minio` and hardcoded demo credentials active inside `argo-workflows`, violating both ADR-0011 and Zero-Token-in-Git. Phase 4 explicitly eliminates this bundled MinIO deployment and binds `argo-workflows` to the new FOSS S3 backend via least-privilege ESO credentials.
* **Velero Scope Boundary:** In [`docs/HomeLab_Project_Roadmap.csv`](../HomeLab_Project_Roadmap.csv), **Feature 5.3 (`Velero Disaster Recovery`)** is `To Do` (not yet installed). In Feature 3.4, only the `velero-backups` S3 bucket was pre-staged. To satisfy DoD #3 without scope creep into Epic 5, Feature 4.3 migrates/provisions `velero-backups` on the new FOSS S3 backend and documents the exact internal S3 endpoint for Feature 5.3 consumption.

### Cross-Layer Datapath & Control-Flow Summary

1. **Control Plane (Zero-Token-in-Git Multi-Identity S3 IAM Provisioning):**
   `GitLab CI/CD Variables (Admin + Workload S3 Keys)` → `ESO ClusterSecretStore/gitlab-secret-store` → `ExternalSecret` (`s3-config` Sync Wave `1`) → Hydrated Kubernetes `Secret` (`seaweedfs-s3-secret` containing multi-identity `s3.json` IAM policy in `seaweedfs` namespace + `argo-workflows-s3-creds` in `argo-workflows` namespace) → Mounted by S3 Gateway (`existingConfigSecret`) and referenced by `ConfigMap/artifact-repositories`.
2. **Data Plane — East-West (In-Cluster S3 Object Storage over Replicated Block CSI):**
   `Workload Pod (Argo Workflows / LGTM / Velero / CNPG / ORSA)` → `HTTP S3 REST API + AWS SigV4 Auth (seaweedfs-s3.seaweedfs.svc.cluster.local:8333)` → `SeaweedFS Filer / S3 Gateway (LevelDB2 Metadata RWO PVC)` → `SeaweedFS Master (:9333 Volume Placement)` → `SeaweedFS Volume Servers (:8080 Haystack Append-Only Superblocks on RWO PVCs, replication "000")` → `Longhorn CSI Engine (2x Synchronous Block Replicas across controlplane-1, worker-1, worker-2 SATA HDDs)`.
3. **Data Plane — North-South (SigV4-Authenticated Workstation S3 HTTPS Access):**
   `Developer Workstation (VLAN 1 Wi-Fi / VLAN 10)` → `Cloud DNS (*.lab.nkester.com → 10.10.10.18)` → `ingress-nginx (Let's Encrypt Wildcard TLS, proxy-body-size: 0, proxy-request-buffering: off)` → `seaweedfs/seaweedfs-s3:8333 (AWS SigV4 Auth Enforced; Master :9333 & Filer :8888 Strictly Isolated to ClusterIP)`.
4. **Migration Control Flow (Side-by-Side Cutover):**
   `minio.minio-tenant.svc.cluster.local:9000 (Read-Only Source)` → `Declarative ArgoCD Migration Job (rclone/rclone:1.76.0 sync + cryptographic checksum check)` → `seaweedfs-s3.seaweedfs.svc.cluster.local:8333 (Target)` → `Workload Cutover & DAG Artifact Verification` → `GitOps Prune of minio-tenant & minio-operator`.

### Retrospective Lessons Applied
* **Upstream Supply-Chain & Licensing Audit (3.4-R Improve):** Verified active FOSS licenses, public multi-arch container registries, and active upstream maintenance for SeaweedFS, Garage, and `rclone` prior to selection.
* **ArgoCD `v6.7.18` vs. Kubernetes `v1.36.1` Diff-Skew Guardrail (4.1 Improve):** Every new ArgoCD `Application` using `ServerSideApply=true` MUST include `argocd.argoproj.io/compare-options: ServerSideDiff=true` until ArgoCD is upgraded in Feature 4.4.
* **Native Helm Default & Loose Coupling (3.2 Improve, 3.4 Sustain):** Deploy the S3 engine via native ArgoCD Helm rendering decoupled from ESO secret/config manifests across Sync Waves `1` and `2`.
* **Container Base-Image Shell & Failure Mode Verification (3.4 Improve, 3.5 Sustain):** `rclone/rclone:1.76.0` is Alpine/BusyBox-based (`ENTRYPOINT ["rclone"]`); migration scripts MUST override `command: ["/bin/sh", "-eu", "-c"]` (avoiding bash-only `pipefail` flags on BusyBox `sh`) and avoid dot-notated `envFrom` secret keys.
* **Pure GitOps Ephemeral Validation (4.1, 4.2 Sustain):** Execute both the S3 data migration (`Phase 3`) and end-to-end Argo Workflows artifact verification (`Phase 4`) via temporary declarative ArgoCD `Application` manifests (`sync-wave: "3"`, `prune: true`) torn down via Git deletion.
* **Terminal Scrollback & Template Hygiene (3.5, 4.1 Improve):** Isolate every CLI command in its own markdown code block and use `-o go-template` whenever iterating over map keys (such as Longhorn `.status.diskStatus`).

---

## 2. Hardware, Storage, Tooling & Upstream Supply-Chain Pre-Flight Audit

### Upstream Supply-Chain & Version-Skew Findings

1. **Candidate A — SeaweedFS (`chrislusf/seaweedfs` — Verified Active FOSS):**
   * **License & Provenance:** **Apache-2.0** (permissive FOSS, zero proprietary/AGPL relicensing restrictions on core S3/Filer/Volume/Master). Official Helm repository at `https://seaweedfs.github.io/seaweedfs/helm` (chart `seaweedfs` `4.0.x` series tracking SeaweedFS `4.x` releases) and official public images on Docker Hub (`chrislusf/seaweedfs`). Note: `seaweedfs.image` must remain set to OSS `chrislusf/seaweedfs` (never `chrislusf/seaweedfs-enterprise`).
   * **Kubernetes `v1.36.1` Compatibility:** Uses standard `apps/v1` `StatefulSet`/`Deployment`, `v1` `Service`/`ConfigMap`/`Secret`, and `batch/v1` `Job` APIs (zero deprecated `v1` `Endpoints` or beta CRD skew).
   * **Downstream Multi-Epic Compatibility:**
     * **Epic 5.1 (`LGTM Stack` — Loki, Tempo, Mimir):** Haystack append-only volume packing stores millions of small observability chunks with $O(1)$ disk reads and ~24 bytes RAM/object, preventing ext4/XFS inode & random-IOPS thrashing on rotational SATA HDDs.
     * **Epic 5.3 (`Velero`) & Epic 6.1 (`CloudNativePG` `barman-cloud`):** Full multipart upload, bucket versioning, object lock, and path-style S3 support. *(Operational note recorded for Feature 6.1: newer Boto3/`aws-sdk-go-v2` clients using `aws-chunked` default CRC32 trailers may require `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` and `AWS_RESPONSE_CHECKSUM_VALIDATION=when_required`).*
     * **Epic 6.2 & 6.3 (`RStudio`, `VSCode`, `KubeFlow`):** Native S3 IAM (`s3.json`), POSIX Filer, and Apache Iceberg / Parquet lakehouse compatibility.

2. **Candidate B — Garage (`Deuxfleurs/garage` — Verified Active FOSS):**
   * **License & Provenance:** **AGPL-3.0** (Association Deuxfleurs non-profit commons). Official images on Docker Hub (`dxflrs/garage:v2.6.0`); official Helm chart at `https://garagehq.deuxfleurs.fr/_helm` (`0.10.7`), plus community operator `rajsinghtech/garage-operator` (`v0.8.x`).
   * **GitOps & Architectural Constraints:**
     * Official `deuxfleurs/garage` Helm chart boots `StatefulSet` pods in **`NO ROLE ASSIGNED`** state, requiring imperative `garage layout assign` + `garage layout apply` CLI execution (violating Core Invariant #2 on clean `root-app.yaml` DR rebuilds unless paired with a custom Admin API layout bootstrap Job or single-maintainer `rajsinghtech/garage-operator`).
     * Stores objects as individual hashed POSIX files on the underlying filesystem (higher random IOPS on rotational SATA HDDs under Loki/Mimir chunk churn) and omits S3 bucket versioning and S3 Object Lock.

3. **Migration Engine — `rclone` (`rclone/rclone:1.76.0` — Verified Active FOSS):**
   * **License & Registry:** **MIT License**; official multi-arch Alpine image `rclone/rclone:1.76.0` on Docker Hub (no third-party wrapper needed; eliminates `minio/mc` completely). Supports native S3-to-S3 streaming (`rclone sync` + `rclone check`) configured purely via `RCLONE_CONFIG_<REMOTE>_*` environment variables without writing temp credential files.

### Hardware, Longhorn Capacity & Tooling Guardrails
* **Cluster Node & Disk Envelope (`docs/hardware_inventory.csv`):**
  * `controlplane-1` (`10.10.10.51`): `20 GB` DDR3, `256 GB` SSD (`allowScheduling: false` for `etcd` isolation) + `931.5 GB` dedicated SATA HDD (`/var/mnt/longhorn-extra`).
  * `worker-1` (`10.10.10.52`): `12 GB` DDR4 (`11Gi` usable), `2 x 931.5 GB` SATA HDDs (`/var/lib/longhorn` + `/var/mnt/longhorn-extra`).
  * `worker-2` (`10.10.10.53`): **`8 GB` DDR3L**, **`465.8 GB` single SATA HDD** (`/var/lib/longhorn`).
* **Side-by-Side Coexistence Guardrail (Critical):** During Phases 2–4, `minio-tenant` (`4 x 50Gi` = `200Gi` PVCs, `400Gi` replicated) remains online simultaneously with the new FOSS S3 backend until migration and workload cutover are verified. Sizing initial SeaweedFS volumes at **`2 x 50Gi`** (`100Gi` usable S3 blob capacity, expandable online via Longhorn `allowVolumeExpansion: true` after MinIO's `200Gi` is reclaimed in Phase 5) + `5Gi` Filer metadata PVC + `2Gi` Master PVC guarantees `worker-2`'s `465.8 GB` HDD and `8 GB` RAM never hit Longhorn's `storageMinimalAvailablePercentage: 10` eviction threshold.
* **Local Tooling & Token Scopes:** Feature 4.3 requires **zero** OpenTofu runs or new host CLI binaries—all changes reconcile in-cluster via ArgoCD and existing ESO `ClusterSecretStore/gitlab-secret-store`. You will only add Masked GitLab CI/CD Variables in the GitLab Web UI prior to Phase 2. *(Phase 1 also checks exact latest chart patch tag from the upstream Helm index before locking `targetRevision`).*

---

## 3. Architectural Decisions (Locked at Gate Check)

### Decision 1: Core FOSS S3 Engine & Replication Topology (Maps to DoD #1 & ADR-0011) — **Option A Locked**

* **Selected: Option A (Ideal) — SeaweedFS (`Apache-2.0`) Modular Deployment via Native ArgoCD Helm (`replication: "000"` over 2-Replica Longhorn RWO PVCs)**
  * Deploys official `seaweedfs` Helm chart (`chrislusf/seaweedfs`) in namespace `seaweedfs` with modular roles: `master` (`1` replica, `2Gi` RWO PVC), `volume` (`2` replicas spread across worker fault domains via pod anti-affinity, `50Gi` RWO PVC each, `replication: "000"`), and `filer` (`1` replica, `5Gi` RWO LevelDB2 metadata PVC, bundled S3 gateway `filer.s3.enabled: true` on `8333/TCP` with `enableAuth: true` and `existingConfigSecret` hydrated by ESO).
  * **Pros:**
    * **Rotational HDD Optimization:** Haystack sequential volume packing eliminates small-file random-seek IOPS amplification ahead of Epic 5.1 (Loki/Tempo/Mimir) and Epic 6 (CNPG WAL segments & KubeFlow artifacts).
    * **Zero Double-Replication Penalty:** Setting SeaweedFS `replication: "000"` delegates block redundancy to Longhorn (`numberOfReplicas: 2`, `replicaSoftAntiAffinity: false`), avoiding 4x–6x HDD write amplification while preserving seamless node-loss recovery.
    * **100% Zero-Touch GitOps DR:** Rebuilds completely from `root-app.yaml` + ESO `s3.json` with zero manual layout assignment CLI steps.
    * **Broadest S3 API & Lakehouse Feature Set:** Supports multi-identity per-bucket IAM (`s3.json`), bucket versioning, object locking, and future ORSA Iceberg/Parquet workflows under permissive Apache-2.0 licensing.
  * **Operational Guardrails Carried Forward:**
    * Epic 5.2 Default-Deny `CiliumNetworkPolicy` must allow SeaweedFS HTTP + gRPC (`+10000`) ports (`9333`/`19333`, `8080`/`18080`, `8888`/`18888`, `8333`).
    * Epic 6.1 CloudNativePG `barman-cloud` S3 clients should include `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` and `AWS_RESPONSE_CHECKSUM_VALIDATION=when_required` if strict AWS SDK v2 `aws-chunked` trailer checks trigger.
* *(Rejected: Option B — Garage `v2.6.0` `AGPL-3.0`, due to either single-maintainer operator supply-chain risk or imperative layout bootstrap friction, POSIX small-file HDD overhead, and lack of S3 versioning/Object Lock).*

---

### Decision 2: Argo Workflows Hidden MinIO Purge & Artifact Repository Strategy (Maps to DoD #3 & #4) — **Option B Locked**

* **Selected: Option B (High-Compatibility) — Retain `quick-start-minimal.yaml` with Kustomize `$patch: delete` Overlays until Feature 4.4**
  * Keeps `quick-start-minimal.yaml` (`v3.5.4`) in [`infrastructure/bootstrap/argo-workflows/kustomization.yaml`](../../infrastructure/bootstrap/argo-workflows/kustomization.yaml) for Feature 4.3, removes the `pgsty/minio` `images:` override, applies Kustomize `$patch: delete` patches to strip `Deployment/minio`, `Service/minio`, and `Secret/my-minio-cred`, and applies a **Kustomize strategic merge patch (`patches:`)** to `ConfigMap/artifact-repositories` targeting `seaweedfs-s3.seaweedfs.svc.cluster.local:8333` (`argo-artifacts`) via ESO `argo-workflows-s3-creds`.
  * **Rationale:** Eliminates 100% of the `pgsty/minio` containers and plaintext `my-minio-cred` credentials immediately with zero risk of altering implicit `quick-start-minimal.yaml` ServiceAccount RBAC or `emissary` executor settings prior to Feature 4.4's planned workflow lifecycle upgrade and Epic 3 demo cleanup.
  * **Execution Guardrail for `Builder`:** Because `ConfigMap/artifact-repositories` already exists in `quick-start-minimal.yaml`, it MUST be registered under `patches:` (strategic merge), **not** `resources:`, to prevent Kustomize duplicate resource ID build failures.
* *(Deferred to Feature 4.4: Option A — Full upstream base manifest migration to production `install.yaml` / Helm alongside the Feature 4.4 lifecycle upgrade).*

---

### Decision 3: S3 Endpoint & Console UI Network Exposure (Maps to DoD #1, ADR-0012 & Epic 5.2 Zero-Trust) — **Option B Locked**

* **Selected: Option B (Workstation Convenience + Zero-Trust Admin Isolation) — Expose Only SigV4-Authenticated S3 API at `https://s3.lab.nkester.com`, Keep Unauthenticated Admin/Filer UIs `ClusterIP`-Only**
  * Adds `infrastructure/networking/ingress/seaweedfs-s3-ingress.yaml` (reconciled by `argocd/apps/ingress-routes.yaml` at Sync Wave `3`) routing `https://s3.lab.nkester.com` (`10.10.10.18` wildcard TLS) to `seaweedfs/seaweedfs-s3:8333` with `proxy-body-size: "0"`, `proxy-request-buffering: "off"`, and `proxy-buffering: "off"`.
  * Enforces cryptographic AWS Signature V4 (`enableAuth: true`) on every North-South S3 request (unauthenticated requests return HTTP `403 AccessDenied`), while keeping unauthenticated SeaweedFS Master (`:9333`) and Filer (`:8888`) Web UIs strictly `ClusterIP`-only (`kubectl port-forward` access only).
  * Requires zero OpenTofu/Cloud DNS changes because `*.lab.nkester.com` already resolves to `10.10.10.18`, and joins `argocd`, `longhorn`, and `workflows` in the Feature 4.4 Cilium Gateway API `HTTPRoute` migration inventory.
* *(Rejected: Option A — Strictly `ClusterIP`-only S3 API, in favor of native TLS-encrypted workstation CLI/IDE S3 access across VLAN 1 Wi-Fi).*

---

## 4. Phased Action Plan (Mapped to DoD)

### Phase 1: Read-Only Pre-Flight Audit (Storage Headroom, MinIO Inventory & Argo Workflows State)
* **Maps to DoD #1–#4 (Prerequisite):** Capture empirical cluster capacity, live MinIO bucket contents, exact upstream Helm chart revision, and live `argo-workflows` controller/RBAC configuration before writing any YAML.
* **Proposed Changes:** None (strictly read-only inspection).
* **Validation Block (Phase 1):**

Verify Longhorn per-node disk headroom (`storageMaximum`, `storageAvailable`, `storageScheduled`) to confirm side-by-side S3 migration capacity on `worker-2`:
```bash
kubectl get nodes.longhorn.io -n longhorn-system -o go-template='{{range .items}}{{.metadata.name}}{{"\n"}}{{range $k, $v := .status.diskStatus}}  {{$k}} -> max={{$v.storageMaximum}} avail={{$v.storageAvailable}} sched={{$v.storageScheduled}}{{"\n"}}{{end}}{{end}}'
```

Check node allocatable resources and current MinIO Tenant + Operator pod/PVC footprint:
```bash
kubectl get pods,pvc,svc -n minio-tenant -o wide
```

Check MinIO Operator CRDs and `helm.sh/resource-policy` annotations (to preempt orphaned CRDs in Phase 5):
```bash
kubectl get crd -l app.kubernetes.io/name=operator -o custom-columns=NAME:.metadata.name,POLICY:.metadata.annotations.helm\.sh/resource-policy
```

Audit live `argo-workflows` deployments, services, secrets, and ConfigMaps (confirming the hidden `minio` deployment, `argo-server` args, and `default` SA RoleBindings):
```bash
kubectl get deploy,svc,cm,secret,rolebinding -n argo-workflows
```

Inspect `argo-workflows` artifact repository and controller ConfigMaps:
```bash
kubectl get cm -n argo-workflows workflow-controller-configmap artifact-repositories -o yaml
```

---

### Phase 2: Deploy FOSS S3 Backend & Multi-Identity ESO Secret Configuration via ArgoCD
* **Maps to DoD #1:** *FOSS S3 backend deployed via ArgoCD.*
* **Pre-Step (Out-of-Band GitLab UI — Zero-Token-in-Git):** Create Masked, Protected=false (if `argocd-deploy` is unprotected, matching `MINIO_ROOT_*`) CI/CD Variables in GitLab (`Settings -> CI/CD -> Variables`):
  * `S3_ADMIN_ACCESS_KEY` & `S3_ADMIN_SECRET_KEY` (Admin & Velero/Migration identity)
  * `S3_ARGO_ACCESS_KEY` & `S3_ARGO_SECRET_KEY` (Least-privilege identity scoped to `argo-artifacts` bucket)
* **Proposed Changes:**
  * **`infrastructure/storage/seaweedfs/s3-external-secret.yaml` & `infrastructure/storage/seaweedfs/kustomization.yaml`**
    * **What it does:** Declares an `ExternalSecret` (`seaweedfs-s3-secret`) in namespace `seaweedfs` referencing `ClusterSecretStore/gitlab-secret-store` to template a multi-identity SeaweedFS `s3.json` configuration (`admin` with full `Admin/Read/Write/List/Tagging` actions, and `argo-workflows` restricted to `Read/Write/List` on bucket `argo-artifacts` via `Read:argo-artifacts`, `Write:argo-artifacts`, `List:argo-artifacts`).
    * **Why it is needed:** Enforces **Zero-Token-in-Git** and upgrades the platform from shared root S3 credentials to least-privilege, per-workload S3 IAM policies that hydrate automatically on cluster bootstrap.
  * **`argocd/apps/seaweedfs-config.yaml`** (`sync-wave: "1"`, `ServerSideApply=true`, `argocd.argoproj.io/compare-options: ServerSideDiff=true`)
    * **What it does:** Reconciles `infrastructure/storage/seaweedfs/` in Sync Wave `1` (creating namespace `seaweedfs` and hydrating `Secret/seaweedfs-s3-secret` before SeaweedFS pods start in Sync Wave `2`).
    * **Why it is needed:** Decouples secret/config lifecycle from the upstream Helm chart (preserving the proven 2-App GitOps pattern from Feature 3.4 and Feature 4.2) and prevents pod startup races waiting on `existingConfigSecret`.
  * **`argocd/apps/seaweedfs.yaml`** (`sync-wave: "2"`, native ArgoCD Helm chart `seaweedfs` from `https://seaweedfs.github.io/seaweedfs/helm`, `ServerSideApply=true`, `ServerSideDiff=true`)
    * **What it does:** Declaratively deploys SeaweedFS (`chrislusf/seaweedfs` OSS image) with `master` (`1` replica, `2Gi` Longhorn RWO PVC, `defaultReplication: "000"`), `volume` (`2` replicas with cross-node anti-affinity, `50Gi` Longhorn RWO PVC each), `filer` (`1` replica, `5Gi` Longhorn RWO PVC for embedded LevelDB2 metadata, `s3.enabled: true`, `s3.port: 8333`, `s3.enableAuth: true`, `s3.existingConfigSecret: "seaweedfs-s3-secret"`), and declarative bucket bootstrap (`test-bucket`, `velero-backups`, `argo-artifacts`), while keeping Master (`:9333`) and Filer (`:8888`) Services strictly `ClusterIP`.
    * **Why it is needed:** Satisfies **DoD #1** using native ArgoCD Helm rendering, avoids double-replication write amplification on SATA HDDs, fits cleanly alongside active MinIO PVCs on `worker-2`, and enables Prometheus metrics (`metricsPort`) ahead of Epic 5.1.
  * **`infrastructure/networking/ingress/seaweedfs-s3-ingress.yaml` & `infrastructure/networking/ingress/kustomization.yaml`** (Reconciled by `argocd/apps/ingress-routes.yaml`, `sync-wave: "3"`)
    * **What it does:** Declares TLS `Ingress/seaweedfs-s3` in namespace `seaweedfs` (`host: s3.lab.nkester.com` → `seaweedfs-s3:8333`, served by `ingress-nginx` wildcard default TLS cert `lab-nkester-com-wildcard-tls`, with `nginx.ingress.kubernetes.io/proxy-body-size: "0"`, `nginx.ingress.kubernetes.io/proxy-request-buffering: "off"`, and `nginx.ingress.kubernetes.io/proxy-buffering: "off"`).
    * **Why it is needed:** Implements **Decision 3 (Option B)**—provides authenticated Let's Encrypt HTTPS S3 access (`https://s3.lab.nkester.com`) across VLAN 1 Wi-Fi and VLAN 10 without buffering multipart/streaming uploads on NGINX pod disks, while keeping unauthenticated Master/Filer admin UIs strictly `ClusterIP`-isolated.
* **Validation Block (Phase 2):**

Verify `seaweedfs-config`, `seaweedfs`, and `ingress-routes` ArgoCD applications report `Synced` and `Healthy`:
```bash
kubectl get applications -n argocd seaweedfs-config seaweedfs ingress-routes
```

Verify ESO `ExternalSecret` in `seaweedfs` synced cleanly (`SecretSynced` / `Ready=True`):
```bash
kubectl get externalsecret -n seaweedfs -o custom-columns=NAME:.metadata.name,STATUS:.status.conditions[0].reason,READY:.status.conditions[0].status
```

Verify all SeaweedFS pods (`master`, `volume-0`, `volume-1`, `filer`) are `Running`/`Ready` across distinct nodes and all Longhorn RWO PVCs are `Bound`:
```bash
kubectl get pods,pvc,svc -n seaweedfs -o wide
```

Verify `Ingress/seaweedfs-s3` binds to Cilium VIP `10.10.10.18` and unauthenticated `curl` over Let's Encrypt TLS returns HTTP/2 `403` (proving AWS SigV4 authentication gate is active):
```bash
kubectl get ingress -n seaweedfs -o custom-columns=NAME:.metadata.name,HOSTS:.spec.rules[*].host,ADDRESS:.status.loadBalancer.ingress[*].ip
```

```bash
curl -sI https://s3.lab.nkester.com/ | head -n 5
```

---

### Phase 3: Declarative S3-to-S3 Data Migration & Cryptographic Verification
* **Maps to DoD #2:** *Data migration from MinIO completed.*
* **Proposed Changes:**
  * **`infrastructure/storage/s3-migration/` (`migration-external-secret.yaml`, `migration-job.yaml`, `kustomization.yaml`) & `argocd/apps/s3-migration.yaml`** (Temporary ArgoCD `Application`, `sync-wave: "3"`, `prune: true`, `ServerSideApply=true`, `ServerSideDiff=true`)
    * **What it does:** Hydrates a temporary `s3-migration-creds` `ExternalSecret` pulling both legacy `MINIO_ROOT_USER`/`MINIO_ROOT_PASSWORD` and new `S3_ADMIN_ACCESS_KEY`/`S3_ADMIN_SECRET_KEY` from GitLab, then runs a declarative `batch/v1` `Job` (`rclone/rclone:1.76.0`, `command: ["/bin/sh", "-eu", "-c"]`) that:
      1. Enumerates all buckets on `http://minio.minio-tenant.svc.cluster.local:9000` (and checks if any non-empty artifacts exist on `http://minio.argo-workflows.svc.cluster.local:9000`).
      2. Ensures target buckets (`test-bucket`, `velero-backups`, `argo-artifacts`, plus any discovered buckets) exist on `http://seaweedfs-s3.seaweedfs.svc.cluster.local:8333`.
      3. Executes `rclone sync` across every bucket followed by strict `rclone check --one-way` to verify 100% object count, size, and checksum parity (failing non-zero on any mismatch).
    * **Why it is needed:** Satisfies **DoD #2** deterministically via pure GitOps without imperative `kubectl run`/`exec` commands, using MIT-licensed `rclone` instead of deprecated `minio/mc`, and cleanly prunes all migration credentials and Job pods once `argocd/apps/s3-migration.yaml` is removed from Git.
* **Validation Block (Phase 3):**

Verify the `s3-migration` ArgoCD application syncs and the migration `Job` reaches `Complete` (`1/1` succeeded):
```bash
kubectl get application -n argocd s3-migration
```

```bash
kubectl get jobs,pods -n s3-migration
```

Inspect the `rclone sync` and cryptographic `rclone check` verification logs (`0 differences found`):
```bash
kubectl logs -n s3-migration job/s3-minio-to-seaweedfs-migration
```

Verify clean automated pruning after removing `argocd/apps/s3-migration.yaml` and `infrastructure/storage/s3-migration/` in Git:
```bash
kubectl get ns s3-migration
```

---

### Phase 4: Re-Route Dependent Workloads (`argo-workflows` & Velero Target Staging) + Ephemeral DAG Artifact Validation
* **Maps to DoD #3:** *Dependent workloads (Argo Workflows/Velero) re-routed to new S3 endpoint.*
* **Proposed Changes:**
  * **`infrastructure/bootstrap/argo-workflows/argo-s3-external-secret.yaml`**
    * **What it does:** Declares an `ExternalSecret` (`argo-workflows-s3-creds`) in namespace `argo-workflows` syncing `S3_ARGO_ACCESS_KEY` and `S3_ARGO_SECRET_KEY` from `ClusterSecretStore/gitlab-secret-store` into K8s `Secret/argo-workflows-s3-creds`.
    * **Why it is needed:** Replaces the upstream hardcoded plaintext `Secret/my-minio-cred` (`admin`/`password`) with Zero-Token-in-Git, bucket-scoped S3 credentials.
  * **`infrastructure/bootstrap/argo-workflows/minio-delete-patch.yaml`, `artifact-repositories-patch.yaml` & `infrastructure/bootstrap/argo-workflows/kustomization.yaml`**
    * **What it does:** Implements **Decision 2 (Option B)**: removes the `pgsty/minio` `images:` rewrite from `kustomization.yaml`, applies Kustomize `$patch: delete` patches removing bundled `Deployment/minio`, `Service/minio`, and `Secret/my-minio-cred` from `quick-start-minimal.yaml`, and applies a Kustomize strategic merge patch (`patches:`) updating `ConfigMap/artifact-repositories` (`workflows.argoproj.io/default-artifact-repository: default-v1`) to route all workflow S3 artifacts to `endpoint: seaweedfs-s3.seaweedfs.svc.cluster.local:8333`, `bucket: argo-artifacts`, `insecure: true`, using `Secret/argo-workflows-s3-creds`.
    * **Why it is needed:** Satisfies **DoD #3** by re-routing Argo Workflows to the new FOSS S3 backend and purging the last hidden `pgsty/minio` container from the cluster while preserving all implicit `quick-start-minimal.yaml` RBAC and executor configs until Feature 4.4.
  * **`infrastructure/bootstrap/s3-workflow-validation/` & `argocd/apps/s3-workflow-validation.yaml`** (Temporary ArgoCD `Application`, `sync-wave: "3"`, `prune: true`, `ServerSideDiff=true`)
    * **What it does:** Submits a declarative 2-step DAG `Workflow` (`s3-artifact-roundtrip-test`) in `argo-workflows` where Step 1 (`producer`) generates a SHA-256-stamped payload written to an `outputs.artifacts` file (uploaded to `seaweedfs-s3:8333/argo-artifacts`), and Step 2 (`consumer`) downloads that `inputs.artifacts` payload from S3 in a separate pod and verifies `sha256sum -c`.
    * **Why it is needed:** Existing `dag-workflow` and `knative-event-trigger` templates only pass stdout parameters (`inputs.parameters`), which never exercise S3! Only an explicit `outputs.artifacts` → `inputs.artifacts` DAG empirically proves DoD #3 end-to-end before MinIO is destroyed in Phase 5.
* **Validation Block (Phase 4):**

Verify `argo-workflows` syncs cleanly and zero `minio` pods/services remain in `argo-workflows`:
```bash
kubectl get application -n argocd argo-workflows
```

```bash
kubectl get deploy,pods,svc,externalsecret -n argo-workflows
```

Verify the `s3-artifact-roundtrip-test` `Workflow` reaches `Succeeded` and inspect consumer SHA-256 verification logs:
```bash
kubectl get workflow -n argo-workflows s3-artifact-roundtrip-test -o custom-columns=NAME:.metadata.name,STATUS:.status.phase,MESSAGE:.status.message
```

```bash
kubectl logs -n argo-workflows -l workflows.argoproj.io/workflow=s3-artifact-roundtrip-test -c main
```

Verify `https://workflows.lab.nkester.com` HTTPS UI/API remains reachable post-refactor:
```bash
curl -sI https://workflows.lab.nkester.com | head -n 5
```

*(Tear down `argocd/apps/s3-workflow-validation.yaml` via Git deletion once `Succeeded` is confirmed).*

---

### Phase 5: Clean Decommissioning of MinIO (`Phase 5-A`) & Documentation / ADR Re-Baseline (`Phase 5-B`)
* **Maps to DoD #4 & Governance:** *MinIO operator and tenant cleanly decommissioned, Longhorn `200Gi` capacity reclaimed, and ADR/architecture documentation updated.*
* **Sub-Phase 5-A (Runtime Decommissioning — Isolated from Docs Batch per Core Invariant #7):**
  * **`argocd/apps/minio-tenant.yaml` & `infrastructure/storage/minio/` [DELETE]**
    * **What it does:** Removes the `minio-tenant` ArgoCD `Application` (`resources-finalizer.argocd.argoproj.io` cascades deletion of `Tenant/minio`, `ExternalSecret/minio-creds`, `minio-tenant` pods, and `4 x 50Gi` PVCs whose `StorageClass/longhorn` `reclaimPolicy: Delete` automatically frees `400Gi` of replicated Longhorn disk blocks).
    * **Why it is needed:** Cleanly drains and reclaims data-plane resources *while* `minio-operator` is still running so any operator finalizers on `Tenant/minio` execute without deadlocking namespace termination.
  * **`argocd/apps/minio-operator.yaml` [DELETE]** *(plus temporary CRD cleanup manifest if Phase 1 reveals `helm.sh/resource-policy: keep` on `minio.min.io` CRDs)*
    * **What it does:** Removes the `minio-operator` Helm release and `minio-operator` namespace via ArgoCD pruning once `Tenant/minio` is completely gone.
    * **Why it is needed:** Completes **DoD #4** without leaving stuck finalizers or orphaned `minio.min.io` control-plane components in `etcd`.
* **Sub-Phase 5-B (ADR & Documentation Re-Baseline):**
  * **`docs/adr/0013-seaweedfs-s3-architecture.md` [NEW]** & update [docs/adr/0008-object-storage-minio.md](../adr/0008-object-storage-minio.md) (`Status: Superseded by ADR-0013`) and [docs/adr/README.md](../adr/README.md)
    * **What it does:** Records the final S3 engine selection, Haystack vs. Longhorn `replication: "000"` storage physics, multi-identity ESO `s3.json` IAM governance, and downstream Epic 5/6 integration contract (including Velero `velero-backups` and CNPG checksum settings).
    * **Why it is needed:** Maintains immutable ADR history linking ADR-0008 → ADR-0011 → ADR-0013.
  * **Architecture, Storage, Networking & Runbook Re-Baseline:** Refactor [docs/architecture/07-object-storage-foundation.md](../architecture/07-object-storage-foundation.md), [docs/architecture/README.md](../architecture/README.md), [docs/architecture/05-distributed-storage.md](../architecture/05-distributed-storage.md), [docs/architecture/09-ingress-and-tls.md](../architecture/09-ingress-and-tls.md), [infrastructure/storage/README.md](../../infrastructure/storage/README.md), `infrastructure/storage/seaweedfs/README.md`, [infrastructure/networking/README.md](../../infrastructure/networking/README.md), [infrastructure/bootstrap/argo-workflows/README.md](../../infrastructure/bootstrap/argo-workflows/README.md), [argocd/apps/README.md](../../argocd/apps/README.md), [docs/runbooks/cluster-access.md](../runbooks/cluster-access.md), and [docs/logs/epic-4.md](../logs/epic-4.md).
    * **What it does:** Updates all architecture diagrams, Sync Wave inventories, Active Routable Endpoints (`https://s3.lab.nkester.com` + internal `ClusterIP` admin port-forwards), Feature 4.4 Gateway API route inventory, and Epic 4 engineering logs to reflect the live SeaweedFS S3 topology (and retires obsolete `MINIO_ROOT_USER`/`MINIO_ROOT_PASSWORD` GitLab CI/CD Variables).
    * **Why it is needed:** Guarantees zero documentation drift ahead of Feature 4.4 (`Platform Lifecycle & Version Debt Remediation`) and `/retrospective` parity audit.
* **Validation Block (Phase 5):**

Verify zero MinIO ArgoCD applications, namespaces, pods, or `pgsty/minio` images exist anywhere in the cluster:
```bash
kubectl get applications -n argocd
```

```bash
kubectl get ns minio-tenant minio-operator
```

```bash
kubectl get pods -A -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{": "}{range .spec.containers[*]}{.image}{" "}{end}{"\n"}{end}' | grep -i minio || echo "Zero MinIO images active"
```

Verify `minio.min.io` CRDs are completely purged from the API server:
```bash
kubectl get crd | grep -i minio || echo "Zero MinIO CRDs remaining"
```

Verify Longhorn reclaimed the `4 x 50Gi` MinIO volumes and only healthy SeaweedFS volumes remain:
```bash
kubectl get volumes.longhorn.io -n longhorn-system -o custom-columns=NAME:.metadata.name,SIZE:.spec.size,STATE:.status.state,ROBUSTNESS:.status.robustness
```

---

## 5. Gate Check Status

* **Decision 1 (FOSS S3 Engine & Topology):** **Locked — Option A** (SeaweedFS `Apache-2.0` Modular Native Helm over 2-Replica Longhorn RWO PVCs, `replication: "000"`, ESO multi-identity `s3.json`).
* **Decision 2 (Argo Workflows Hidden MinIO Purge):** **Locked — Option B** (Retain `quick-start-minimal.yaml` until Feature 4.4; remove `pgsty/minio` image rewrite; strip `Deployment/minio`, `Service/minio`, and `Secret/my-minio-cred` via Kustomize `$patch: delete`; strategic-merge patch `ConfigMap/artifact-repositories` to `seaweedfs-s3:8333` via ESO `argo-workflows-s3-creds`).
* **Decision 3 (S3 Network Exposure):** **Locked — Option B** (Expose SigV4-authenticated S3 API at `https://s3.lab.nkester.com` via `ingress-routes` with streaming proxy annotations; keep unauthenticated Master `:9333` & Filer `:8888` UIs strictly `ClusterIP`-only).
* **Status:** **Phases 1–5 Complete — Ready for Feature 4.3 Closeout (`/security-screening` & `/retrospective`).**
