# Operational Runbook: Cluster UI, API & Service Access

Centralized reference for accessing management UIs over automated Let's Encrypt HTTPS (`*.lab.nkester.com`), extracting ephemeral session tokens, and running read-only service checks. Strictly adheres to the **Zero-Token-in-Git** policy—no credentials are stored here; all secrets are extracted dynamically from the cluster at runtime.

## Active Routable Endpoints Directory

| Service | Routable URL / Endpoint | VIP | Protocol / TLS | Namespace / Backend | Authentication |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **ArgoCD UI & API** | `https://argocd.lab.nkester.com` | `10.10.10.18` | HTTPS (Let's Encrypt Wildcard) | `argocd/argocd-server:80` | `admin` + Secret password |
| **Argo Workflows UI & API** | `https://workflows.lab.nkester.com` | `10.10.10.18` | HTTPS (Let's Encrypt Wildcard) | `argo-workflows/argo-server:2746` | `Bearer` SA Token |
| **Longhorn Storage UI** | `https://longhorn.lab.nkester.com` | `10.10.10.18` | HTTPS (Let's Encrypt Wildcard) | `longhorn-system/longhorn-frontend:80` | Enclave Network Isolation |
| **SeaweedFS S3 API** | `https://s3.lab.nkester.com` | `10.10.10.18` | HTTPS (Let's Encrypt Wildcard) | `seaweedfs/seaweedfs-s3:8333` | AWS SigV4 (`region: homelab-local`) |
| **Knative Serverless (`fn`)** | `http://<svc>-<ns>.fn.lab.nkester.com` *(e.g. `http://helloworld-go-default.fn.lab.nkester.com`)* | `10.10.10.17` | HTTP *(TLS in Feature 4.4)* | `knative-serving/kourier:80` | Workload-specific |
| **Kubernetes API Server** | `https://10.10.10.10:6443` | `10.10.10.10` | HTTPS (Talos Cluster PKI) | Control Plane (`controlplane-1`) | Client Cert (`kubeconfig`) |

---

## DNS Resolution (Zero-Config Across VLAN 1 Wi-Fi & VLAN 10 Ethernet)

Google Cloud DNS (`infrastructure/cloud-gcp/`) publishes wildcard `A` records (`*.lab.nkester.com -> 10.10.10.18` and `*.fn.lab.nkester.com -> 10.10.10.17`), so laptops and mobile phones on VLAN 1 Wi-Fi or VLAN 10 Ethernet resolve all enclave UIs and serverless endpoints automatically without per-device `/etc/hosts` edits *(and non-routable RFC 1918 keeps both VIPs unreachable from the external WAN)*.

> [!TIP]
> Remove any manual `10.10.10.18 ...` lines added during Feature 4.2 testing from `/etc/hosts` once `dig argocd.lab.nkester.com +short` returns `10.10.10.18`, keeping `/etc/hosts` solely as an optional fallback during extended ISP/WAN outages.

---

## 1. ArgoCD (GitOps Control Plane)

* **HTTPS Ingress URL:** `https://argocd.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`)*
* **Namespace:** `argocd` | **Backend Service:** `svc/argocd-server` (`80/TCP`, `--insecure` behind TLS termination)
* **Username:** `admin`

Extract initial `admin` password:
```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 --decode && echo
```

*(Fallback port-forward if Ingress is under maintenance: `kubectl -n argocd port-forward svc/argocd-server 8080:80` → `http://localhost:8080`)*

---

## 2. Argo Workflows (DAG Orchestration)

* **HTTPS Ingress URL:** `https://workflows.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`)*
* **Namespace:** `argo-workflows` | **Backend Service:** `svc/argo-server` (`2746/TCP`, re-encrypted via `backend-protocol: HTTPS`)

Extract Bearer token (for UI login or REST API calls — **also update GitLab CI/CD Variable `ARGO_WORKFLOW_TOKEN` with this output after any Plane 1 cluster rebuild**):
```bash
kubectl get secret gitlab-ci-runner-token -n argo-workflows -o jsonpath='{.data.token}' | base64 --decode && echo
```

### Executing `knative-event-trigger` from the Argo Workflows UI

1. Open **`https://workflows.lab.nkester.com`** in your browser and authenticate with `Bearer <TOKEN>` from above.
2. *(Optional)* In a terminal, watch `helloworld-go` scale from `0` -> `2/2 Running` -> `0`:
```bash
kubectl get pods -n default -l serving.knative.dev/service=helloworld-go -o wide -w
```
3. In the left navigation bar, select **Workflow Templates** → click **`knative-event-trigger`** → click **Submit**.
4. Leave `target_url` set to the default (`http://helloworld-go.default.svc.cluster.local`) and click **Submit**.
5. Inspect the execution status and HTTP response logs:
```bash
kubectl get workflows -n argo-workflows --sort-by=.metadata.creationTimestamp
```
```bash
kubectl logs -n argo-workflows -l workflows.argoproj.io/workflow=<WORKFLOW_NAME> -c main
```

### Submitting `knative-event-trigger` via HTTPS Ingress REST API (No Browser Required)

```bash
TOKEN=$(kubectl get secret gitlab-ci-runner-token -n argo-workflows -o jsonpath='{.data.token}' | base64 --decode | tr -d '\r\n')
curl -f -X POST "https://workflows.lab.nkester.com/api/v1/workflows/argo-workflows/submit" \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{"resourceKind":"WorkflowTemplate","resourceName":"knative-event-trigger"}'
```

---

## 3. Knative Serving (Kourier Gateway)

* **Namespace:** `knative-serving` | **LoadBalancer VIP:** `10.10.10.17` (Pinned via `CiliumLoadBalancerIPPool/kourier-lb-pool`)
* **External Domain:** `*.fn.lab.nkester.com` (`<svc>-<ns>.fn.lab.nkester.com` → `10.10.10.17` in Google Cloud DNS) | **Internal DNS:** `http://<svc>.<ns>.svc.cluster.local`

Invoke `helloworld-go` externally through Kourier VIP (resolves automatically via Cloud DNS):
```bash
curl -i http://helloworld-go-default.fn.lab.nkester.com
```

List all Knative Services and Revisions:
```bash
kubectl get ksvc,revision -A
```

---

## 4. Longhorn (Distributed Block Storage UI)

* **HTTPS Ingress URL:** `https://longhorn.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`)*
* **Namespace:** `longhorn-system` | **Backend Service:** `svc/longhorn-frontend` (`80/TCP`)

*(Fallback port-forward if Ingress is under maintenance: `kubectl -n longhorn-system port-forward svc/longhorn-frontend 8081:80` → `http://localhost:8081`)*

---

## 5. SeaweedFS FOSS S3 Object Storage (ADR-0013)

* **External HTTPS S3 API:** `https://s3.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`; AWS SigV4 required; `region: homelab-local`)*
* **In-Cluster S3 API:** `http://seaweedfs-s3.seaweedfs.svc.cluster.local:8333`
* **Namespace:** `seaweedfs` | **Provisioned Buckets:** `test-bucket`, `velero-backups`, `argo-artifacts`
* **Admin UIs (`ClusterIP`-Only — No Native Auth):** Master (`:9333`) and Filer (`:8888`) are intentionally isolated from North-South Ingress.

Verify SigV4 authentication gate on external HTTPS S3 endpoint (unauthenticated `GET /` must return `403`):
```bash
curl -s -o /dev/null -w "%{http_code}\n" https://s3.lab.nkester.com/
```

Port-forward SeaweedFS Master UI (`http://localhost:9333`) or Filer UI (`http://localhost:8888`) for local admin inspection:
```bash
kubectl -n seaweedfs port-forward svc/seaweedfs-master 9333:9333
```

```bash
kubectl -n seaweedfs port-forward svc/seaweedfs-filer 8888:8888
```

Inspect active SeaweedFS pods, PVCs, and services:
```bash
kubectl get pods,pvc,svc -n seaweedfs -o wide
```

---

## 6. Core Cluster Health Checks (Read-Only)

Verify all Talos nodes and Kubernetes API readiness:
```bash
kubectl get nodes -o wide
```

Verify all ArgoCD applications are `Synced` and `Healthy`:
```bash
kubectl get applications -n argocd
```

Verify Cilium LoadBalancer VIP allocations (`10.10.10.17–10.10.10.25`):
```bash
kubectl get svc -A --field-selector spec.type=LoadBalancer
```

Verify Let's Encrypt wildcard `Certificate` and active HTTPS `Ingress` routes:
```bash
kubectl get certificate,ingress -A
```
