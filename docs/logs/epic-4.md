# Epic 4: Core Infrastructure Services - Engineering Log

## Overview
Hardening, expansion, and lifecycle governance of shared cluster infrastructure services: distributed multi-disk block storage (Longhorn), automated TLS/Ingress routing (NGINX Ingress & cert-manager), FOSS S3 object storage migration (ADR-0011), and Plane 1/2/3 version debt remediation.

---

## Feature 4.1: Longhorn Distributed Storage

### Key Technical Decisions & Milestones

* **Declarative Multi-Disk Activation (`longhorn-config`, Sync Wave 2):**
  * Audited live Talos `UserVolumeConfig` (`u-longhorn-extra`, `/dev/sdb1`, `1.0 TB` XFS) mounts across `controlplane-1` (`10.10.10.51`) and `worker-1` (`10.10.10.52`) and extracted existing auto-generated `default-disk-080400000000` keys to preserve active MinIO PVCs without disruption.
  * Authored declarative `longhorn.io/v1beta2` `Node` CRs under `infrastructure/storage/longhorn/nodes/` reconciled via a dedicated ArgoCD `Application` (`argocd/apps/longhorn-config.yaml`, `ServerSideApply=true`, `ServerSideDiff=true`, `automated.prune: false`, `selfHeal: true`).
  * Registered `/var/mnt/longhorn-extra` (`10 GiB` reserved, tags: `hdd`, `dedicated`) on `controlplane-1` and `worker-1`, bringing `~1.86 TB` of consolidated SATA HDD capacity online in Longhorn.

* **Control Plane `etcd` SSD Isolation:**
  * Configured `allowScheduling: false` on `controlplane-1`'s primary OS/etcd SSD (`default-disk-080400000000`, 256 GB) while enabling scheduling on its dedicated 1.0 TB SATA HDD (`/var/mnt/longhorn-extra`). This establishes a 3-node physical fault domain pool with zero `etcd` fsync I/O contention.

* **Helm Values Alignment & Dead-File Cleanup:**
  * Aligned inline Helm values in `argocd/apps/longhorn.yaml` (`defaultSettings.replicaSoftAntiAffinity: false`, `longhornUI.replicas: 1`, `metrics.prometheus.enabled: true`) while retaining pinned chart `v1.6.2` (deferring version upgrades to Feature 4.4).
  * Removed orphaned Feature 3.2 Kustomize-Helm files (`values.yaml`, `namespace.yaml`) from `infrastructure/storage/longhorn/`.

* **Empirical Validation (DoD #1 & DoD #2):**
  * **DoD #1 (All Disks Active):** Verified `longhorn` and `longhorn-config` both `Synced`/`Healthy`, all 3 Longhorn nodes `READY=True`, all 5 physical disks `Ready=True` (with `controlplane-1` OS/etcd SSD `allowScheduling=false`), and visual confirmation of `longhorn-extra` on `controlplane-1` and `worker-1` in the Longhorn UI (`http://localhost:8081`).
  * **DoD #2 (Cross-Node Replication):** Deployed a temporary GitOps validation workload (`argocd/apps/longhorn-validation.yaml` -> `2Gi` RWO PVC `longhorn-replication-test` / `pvc-b0d3e379-458c-45f9-ac1b-d31e186e2f7a`). Verified `STATE=attached`, `ROBUSTNESS=healthy`, `REPLICAS=2` synchronously running across **two distinct physical nodes** (`worker-1` and `controlplane-1`, both utilizing `/var/mnt/longhorn-extra`), and verified SHA-256 payload persistence (`/data/replication-verify.txt: OK`).
  * Declaratively removed `argocd/apps/longhorn-validation.yaml` and `infrastructure/storage/longhorn-validation/` in Phase 4 to prune temporary test resources via GitOps.

---

## Feature 4.2: Ingress & cert-manager

### Key Technical Decisions & Milestones

* **Hybrid Cloud DNS Subzone Delegation & Isolated OpenTofu State (`infrastructure/cloud-gcp/`):**
  * Established Google Cloud Identity Free Organization (`nkester.com`), `Platform-Infrastructure` Folder, and dedicated project `nkester-homelab-platform` managed via isolated GitLab HTTP OpenTofu state (`homelab-cloud-gcp`, hard-pinned `STATE_NAME` in `init-state.sh`).
  * Delegated *only* the `lab.nkester.com` subzone from Squarespace Domains (`NS` records) to Google Cloud DNS (`lab-nkester-com`), publishing wildcard `A` records (`*.lab.nkester.com -> 10.10.10.18` and `*.fn.lab.nkester.com -> 10.10.10.17`) for zero-config VLAN 1 Wi-Fi / VLAN 10 resolution with zero inbound WAN port forwarding.
  * Provisioned least-privilege GCP Service Account `cert-manager-dns01` (custom `certManagerDnsZoneLister` + zone-scoped `roles/dns.admin`), syncing its Base64 JSON key via Masked GitLab CI/CD Variable `GCP_CLOUDDNS_SA_KEY` → ESO `ExternalSecret` (`decodingStrategy: Base64`).
* **Automated Let's Encrypt Wildcard TLS (`cert-manager` `v1.21.3` — DoD #1):**
  * Deployed `cert-manager` `v1.21.3` (official Kubernetes `1.33–1.36` support) via native ArgoCD Helm (`argocd/apps/cert-manager.yaml`, Sync Wave `1`, `crds.enabled: true`, `ServerSideApply=true`, `ServerSideDiff=true`).
  * Configured `ClusterIssuer/letsencrypt-staging`, `ClusterIssuer/letsencrypt-prod` (`dns01.cloudDNS`), and wildcard `Certificate/lab-nkester-com-wildcard` (`*.lab.nkester.com`) into `ingress-nginx/lab-nkester-com-wildcard-tls` via `argocd/apps/cert-manager-config.yaml` (Sync Wave `2`), bound globally via `controller.extraArgs.default-ssl-certificate`.
* **Production HTTPS Routing, Deterministic VIP Pinning & NGINX Retirement Plan (DoD #2):**
  * Deterministically pinned Cilium L2 LoadBalancer VIPs (`10.10.10.17` for Knative Kourier and `10.10.10.18` for `ingress-nginx`) via `serviceSelector` pools in `infrastructure/networking/cilium-lb-ipam.yaml`.
  * Validated end-to-end public Let's Encrypt TLS termination via temporary `ingress-validation` app (pruned via Git), then deployed production HTTPS routes (`argocd.lab.nkester.com`, `longhorn.lab.nkester.com`, `workflows.lab.nkester.com`) via `argocd/apps/ingress-routes.yaml` (Sync Wave `3`).
  * Authored [ADR-0012](../adr/0012-ingress-tls-and-nginx-retirement.md) documenting the March 2026 `kubernetes/ingress-nginx` upstream retirement and scheduling migration to **Cilium Gateway API** in Feature 4.4, and added **Feature 5.4** (Internal PKI via `cert-manager` Private CA & `trust-manager`) to the roadmap.

---

## Feature 4.3: FOSS S3 Object Storage Migration (SeaweedFS)

### Key Technical Decisions & Milestones

* **SeaweedFS Modular Deployment (`4.56.0`, Apache-2.0 — DoD #1):**
  * Replaced deprecated MinIO ([ADR-0011](../adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md)) with official SeaweedFS native ArgoCD Helm (`argocd/apps/seaweedfs.yaml`, Sync Wave `2`) decoupled from ESO secret hydration (`argocd/apps/seaweedfs-config.yaml`, Sync Wave `1`).
  * Configured modular topology (`1 master` `2Gi`, `2 volume` `50Gi` with cross-node `podAntiAffinity` across `worker-1` and `controlplane-1`, `1 filer` `5Gi` LevelDB2, and `1` standalone `s3` gateway on `:8333`) with `replicationPlacement: "000"` so Longhorn (`numberOfReplicas: 2`) remains the sole replication layer without double-replication HDD write amplification.
  * Hydrated multi-identity `seaweedfs_s3_config` IAM via ESO (`admin` global + `argo-workflows` bucket-scoped to `argo-artifacts`), standardized on `region: homelab-local`, and exposed *only* the SigV4-authenticated S3 API at `https://s3.lab.nkester.com` (`403` on unauthenticated `GET /`) while isolating unauthenticated Master (`:9333`) and Filer (`:8888`) UIs to `ClusterIP`.
* **Declarative `rclone` Migration & Verification (DoD #2):**
  * Executed temporary Sync Wave `3` `s3-migration` `Job` (`rclone/rclone:1.76.0`, `runAsNonRoot: true`, `readOnlyRootFilesystem: true`, `RCLONE_CONFIG=/dev/null`) against `http://minio.minio-tenant.svc.cluster.local:80` → `http://seaweedfs-s3.seaweedfs.svc.cluster.local:8333`, confirming `0` unmigrated MinIO buckets and all 3 baseline buckets (`argo-artifacts`, `test-bucket`, `velero-backups`) verified on SeaweedFS (`MIGRATION_COMPLETE_OK`), then pruned via Git deletion.
* **`argo-workflows` Hidden MinIO Purge & S3 Roundtrip Proof (DoD #3):**
  * Stripped bundled sandbox `Deployment/minio`, `Service/minio`, and plaintext `Secret/my-minio-cred` from `quick-start-minimal.yaml` via Kustomize `$patch: delete` overlays, hydrated `argo-workflows-s3-creds` via ESO, and strategic-merge patched both `ConfigMap/artifact-repositories` and `ConfigMap/workflow-controller-configmap` to `seaweedfs-s3.seaweedfs.svc.cluster.local:8333` (`bucket: argo-artifacts`, `region: homelab-local`).
  * Verified end-to-end 2-step DAG artifact upload/download (`s3-seaweedfs-roundtrip-test`: `Succeeded`, `payload.txt: OK`, `S3_ARTIFACT_ROUNDTRIP_OK`) before pruning `s3-workflow-validation`.
* **Clean MinIO Decommissioning & ADR-0013 (DoD #4):**
  * Sequentially decommissioned `minio-tenant` (releasing `4 x 50Gi` Longhorn volumes to `detached` for verified UI reclamation) followed by `minio-operator`, confirming zero MinIO ArgoCD apps and zero active MinIO container images cluster-wide.
  * Authored [ADR-0013](../adr/0013-seaweedfs-s3-architecture.md) (superseding ADR-0008 and fulfilling ADR-0011) and re-baselined `07-object-storage-foundation.md`, `09-ingress-and-tls.md`, `cluster-access.md`, and storage/ArgoCD READMEs.
