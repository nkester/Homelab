# Architecture Blueprint: Object Storage Foundation (SeaweedFS S3)

## 1. Abstract
* **Purpose:** Provisions an enterprise, strictly FOSS (`Apache-2.0`) S3-compatible object storage layer using modular **SeaweedFS** (`4.56.0`) backed by Longhorn distributed block storage, serving Argo Workflows artifacts, Velero DR backups, LGTM observability chunks, CloudNativePG WAL archives, and ORSA analytics pipelines.
* **Platform Tier:** Layer III (Management / Shared Infrastructure Services)
* **Owner:** Platform Engineering
* **Supersedes:** MinIO Operator & Tenant ([ADR-0008](../adr/0008-object-storage-minio.md) → [ADR-0011](../adr/0011-minio-foss-deprecation-and-s3-migration-strategy.md) → [ADR-0013](../adr/0013-seaweedfs-s3-architecture.md))

---

## 2. Logical Design & System Concepts

### 2.1 SeaweedFS vs. Longhorn Separation of Concerns
| Component | Longhorn (CSI Block Engine) | SeaweedFS (S3 Object Engine) |
| :--- | :--- | :--- |
| **Platform Layer** | Layer III (Block Storage CSI) | Layer III (S3 Object Storage & Haystack Engine) |
| **Storage Interface** | Raw Block / XFS-Ext4 Volume (`RWO` PVC) | HTTP/HTTPS S3 REST API (`GET`, `PUT`, `LIST`, Multipart) |
| **Redundancy Role** | **2x Synchronous Cross-Node Replication** (`replicaSoftAntiAffinity: false`) | **`replication: "000"`** (1 logical copy; avoids 4x write amplification) |
| **HDD I/O Pattern** | Block-level iSCSI across 3-node fault domain pool | Haystack append-only superblocks ($O(1)$ needle index, sequential I/O) |
| **Relationship** | **Underlying Provider:** Supplies RWO PVCs to Master, Volume, and Filer pods | **Consumer:** Serves multi-client S3 REST endpoints over Longhorn PVCs |

### 2.2 Visual Architectural Interaction

```mermaid
flowchart TD
    subgraph External["North-South Workstation Access (VLAN 1 / VLAN 10)"]
        CLI["Workstation S3 Client (rclone / aws / DuckDB)<br/>https://s3.lab.nkester.com (SigV4 + Let's Encrypt TLS)"]
        NGINX["ingress-nginx (VIP: 10.10.10.18)<br/>proxy-body-size: 0 | buffering: off"]
    end

    subgraph L4["Layer IV: Cluster Workloads"]
        ArgoWF["Argo Workflows<br/>(Bucket: argo-artifacts | region: homelab-local)"]
        Future["Epic 5/6 Consumers<br/>(LGTM, Velero, CNPG, RStudio, KubeFlow)"]
    end

    subgraph L3_S3["Layer III: SeaweedFS Modular S3 (Namespace: seaweedfs)"]
        ESO["ESO ExternalSecret: seaweedfs-s3-secret<br/>(Multi-Identity seaweedfs_s3_config IAM)"]
        S3GW["seaweedfs-s3 Deployment (:8333)<br/>Stateless SigV4 S3 Gateway"]
        Filer["seaweedfs-filer-0 (:8888 ClusterIP Only)<br/>LevelDB2 Metadata (5Gi RWO PVC)"]
        Master["seaweedfs-master-0 (:9333 ClusterIP Only)<br/>Volume Placement (2Gi RWO PVC)"]
        Vol0["seaweedfs-volume-0 (:8080 - worker-1)<br/>Haystack Blobs (50Gi RWO PVC)"]
        Vol1["seaweedfs-volume-1 (:8080 - controlplane-1)<br/>Haystack Blobs (50Gi RWO PVC)"]
    end

    subgraph L3_Block["Layer III: Longhorn CSI (2x Synchronous Block Replicas)"]
        LH["Longhorn Engine (3-Node Fault Domain Pool)<br/>controlplane-1 | worker-1 | worker-2"]
    end

    CLI --> NGINX -->|"SigV4 Auth Only"| S3GW
    ArgoWF -->|"http://seaweedfs-s3.seaweedfs.svc.cluster.local:8333"| S3GW
    Future --> S3GW
    ESO -.->|"Mounted IAM JSON"| S3GW
    S3GW --> Filer
    Filer --> Master
    Filer --> Vol0 & Vol1
    Master & Filer & Vol0 & Vol1 --> LH
```

---

## 3. Implementation Details

### 3.1 Decoupled ArgoCD 2-App Pattern
SeaweedFS is deployed via two ArgoCD Applications to guarantee Secret hydration before pod startup:
* **`argocd/apps/seaweedfs-config.yaml` (Sync Wave `1`):** Tracks `infrastructure/storage/seaweedfs/` (`CreateNamespace=true`, `ServerSideApply=true`, `ServerSideDiff=true`). Hydrates `Secret/seaweedfs-s3-secret` (data key `seaweedfs_s3_config`) via ESO `ClusterSecretStore/gitlab-secret-store`.
* **`argocd/apps/seaweedfs.yaml` (Sync Wave `2`):** Native ArgoCD Helm release (`https://seaweedfs.github.io/seaweedfs/helm`, chart `seaweedfs` `4.56.0` / `appVersion: 4.56`, `ServerSideApply=true`, `ServerSideDiff=true`).
* **`infrastructure/networking/ingress/seaweedfs-s3-ingress.yaml` (Sync Wave `3` via `ingress-routes`):** Exposes `https://s3.lab.nkester.com` → `seaweedfs-s3:8333` with `proxy-body-size: "0"`, `proxy-request-buffering: "off"`, and `proxy-buffering: "off"`.

### 3.2 Multi-Identity Zero-Token-in-Git IAM Governance
Credentials never touch Git. GitLab CI/CD Variables (`S3_ADMIN_ACCESS_KEY`, `S3_ADMIN_SECRET_KEY`, `S3_ARGO_ACCESS_KEY`, `S3_ARGO_SECRET_KEY`, `S3_LGTM_ACCESS_KEY`, `S3_LGTM_SECRET_KEY`) hydrate `seaweedfs_s3_config` with least-privilege scoping:
* **`admin`:** `["Admin", "Read", "Write", "List", "Tagging"]` (cluster administration, migration, Velero DR bucket management).
* **`argo-workflows`:** `["Read:argo-artifacts", "Write:argo-artifacts", "List:argo-artifacts"]` (strictly isolated to `argo-artifacts`; hydrated separately into `argo-workflows/argo-workflows-s3-creds`).
* **`lgtm-observability`:** `["Read/Write/List"]` strictly scoped to `lgtm-loki`, `lgtm-tempo`, and `lgtm-mimir` (hydrated separately into `monitoring/lgtm-s3-credentials` for Mimir, Loki, and Tempo).

### 3.3 Baseline Buckets & Region Convention
* **Standardized Region:** `homelab-local` (explicit non-AWS identifier satisfying AWS SigV4 signing scope).
* **Provisioned Buckets:** `test-bucket`, `velero-backups` (pre-staged for Feature 5.3 Velero DR), `argo-artifacts` (active Argo Workflows artifact repository), `lgtm-loki` (30d Loki TSDB chunks), `lgtm-tempo` (30d Tempo OTLP traces), and `lgtm-mimir` (30d Mimir Prometheus metrics blocks).
* **Online Expansion:** Volume PVCs (`2 x 50Gi` initially) use `storageClassName: longhorn` (`allowVolumeExpansion: true`) and can scale vertically online or horizontally by incrementing `volume.replicas`.

---

## 4. Resilience & Failure Domains

* **Cross-Node Volume Anti-Affinity:** `seaweedfs-volume` configures preferred `podAntiAffinity` across `kubernetes.io/hostname`, placing `volume-0` (`worker-1`) and `volume-1` (`controlplane-1`) on separate physical chassis.
* **Block-Level Node Survivability:** Every Master (`2Gi`), Filer (`5Gi`), and Volume (`2 x 50Gi`) PVC is backed by Longhorn `numberOfReplicas: 2` (`replicaSoftAntiAffinity: false`). Loss of any single bare-metal node leaves surviving block replicas online across the remaining two nodes.
* **WAN Outage Tolerance:** All S3 traffic (East-West pod-to-pod and North-South LAN) continues uninterrupted during WAN outages; ESO caches hydrated secrets in `etcd`.

---

## 5. Security Posture

* **Strict Auth Isolation:** Standalone `seaweedfs-s3` (`:8333`) enforces AWS Signature V4 (`enableAuth: true`; unauthenticated `GET /` returns HTTP `403`). Unauthenticated Master (`:9333`) and Filer (`:8888`) admin UIs have zero Ingress routes and are reachable strictly via `ClusterIP` (`kubectl port-forward`).
* **Zero-Token-in-Git:** All S3 access/secret keys are masked GitLab CI/CD Variables hydrated by ESO.
* **Epic 5.2 Network Policy Port Matrix:** `9333`/`19333` (Master HTTP/gRPC), `8080`/`18080` (Volume HTTP/gRPC), `8888`/`18888` (Filer HTTP/gRPC), `8333` (S3 API), `9327` (Prometheus metrics).

---

## 6. Verification & Validation (DoD)

Verify ArgoCD applications are `Synced` and `Healthy`:
```bash
kubectl get applications -n argocd seaweedfs-config seaweedfs ingress-routes
```

Verify ESO secret hydration (`SecretSynced` / `True`):
```bash
kubectl get externalsecret -n seaweedfs -o custom-columns=NAME:.metadata.name,STATUS:.status.conditions[0].reason,READY:.status.conditions[0].status
```

Verify SeaweedFS pods, Longhorn RWO PVCs, and Services:
```bash
kubectl get pods,pvc,svc -n seaweedfs -o wide
```

Verify North-South HTTPS TLS + AWS SigV4 authentication gate (must return `403`):
```bash
curl -s -o /dev/null -w "%{http_code}\n" https://s3.lab.nkester.com/
```
