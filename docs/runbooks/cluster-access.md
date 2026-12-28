# Operational Runbook: Cluster UI, API & Service Access

Centralized reference for accessing management UIs over automated Let's Encrypt HTTPS (`lab.nkester.com`, `*.lab.nkester.com`), extracting ephemeral session tokens, and running read-only service checks. Strictly adheres to the **Zero-Token-in-Git** policy—no credentials are stored here; all secrets are extracted dynamically from the cluster at runtime.

## Active Routable Endpoints Directory

| Service | Routable URL / Endpoint | VIP | Protocol / TLS | Namespace / Backend | Authentication |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Forecastle Launchpad** | `https://lab.nkester.com` | `10.10.10.18` | HTTPS (Cilium Gateway TLS 1.3) | `forecastle/forecastle:80` | LAN Isolation *(Feature 5.5 ExternalAuth)* |
| **ArgoCD UI & API** | `https://argocd.lab.nkester.com` | `10.10.10.18` | HTTPS (Cilium Gateway TLS 1.3) | `argocd/argocd-server:80` | `admin` + Secret password |
| **Argo Workflows UI & API** | `https://workflows.lab.nkester.com` | `10.10.10.18` | HTTPS (Cilium Gateway TLS 1.3) | `argo-workflows/argo-workflows-server:2746` | Ephemeral `Bearer` SA Token (`client` mode) |
| **Longhorn Storage UI** | `https://longhorn.lab.nkester.com` | `10.10.10.18` | HTTPS (Cilium Gateway TLS 1.3) | `longhorn-system/longhorn-frontend:80` | LAN Isolation *(Feature 5.5 ExternalAuth)* |
| **SeaweedFS S3 API** | `https://s3.lab.nkester.com` | `10.10.10.18` | HTTPS (Cilium Gateway TLS 1.3) | `seaweedfs/seaweedfs-s3:8333` | AWS SigV4 (`region: homelab-local`) |
| **Grafana Observability UI** | `https://grafana.lab.nkester.com` | `10.10.10.18` | HTTPS (Cilium Gateway TLS 1.3) | `monitoring/kube-prometheus-stack-grafana:80` | ESO Admin Credentials (`grafana-admin-credentials`) |
| **Knative Serverless (`fn`)** | `http://<svc>-<ns>.fn.lab.nkester.com` | `10.10.10.17` | HTTP (Kourier Envoy) | `knative-serving/kourier:80` | Workload-specific |
| **Kubernetes API Server** | `https://10.10.10.10:6443` | `10.10.10.10` | HTTPS (Talos Cluster PKI) | Control Plane (`controlplane-1`) | Client Cert (`kubeconfig`) |

---

## DNS Resolution (Zero-Config Across VLAN 1 Wi-Fi & VLAN 10 Ethernet)

Google Cloud DNS (`infrastructure/cloud-gcp/`) publishes apex and wildcard `A` records (`lab.nkester.com -> 10.10.10.18`, `*.lab.nkester.com -> 10.10.10.18`, and `*.fn.lab.nkester.com -> 10.10.10.17`), so laptops and mobile devices on VLAN 1 Wi-Fi or VLAN 10 Ethernet resolve all enclave UIs and serverless endpoints automatically without per-device `/etc/hosts` edits *(and non-routable RFC 1918 keeps both VIPs unreachable from the external WAN)*.

---

## 1. Forecastle Launchpad (LAN Service Discovery)

* **HTTPS Gateway URL:** `https://lab.nkester.com` *(Let's Encrypt TLS via Cilium Gateway `10.10.10.18`, `Referrer-Policy: no-referrer`)*
* **Namespace:** `forecastle` | **Backend Service:** `svc/forecastle` (`80/TCP`)
* **Discovery Scope:** Read-only `HTTPRoute` discovery strictly restricted to `namespace: gateway-system` (`crdEnabled: false`).

---

## 2. ArgoCD (GitOps Control Plane)

* **HTTPS Gateway URL:** `https://argocd.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`)*
* **Namespace:** `argocd` | **Backend Service:** `svc/argocd-server` (`80/TCP`, `--insecure` behind Gateway TLS + Cilium WireGuard E-W)
* **Username:** `admin`

Extract initial `admin` password:
```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 --decode && echo
```

*(Fallback port-forward if Gateway is under maintenance: `kubectl -n argocd port-forward svc/argocd-server 8080:80` → `http://localhost:8080`)*

---

## 3. Argo Workflows (DAG Orchestration)

* **HTTPS Gateway URL:** `https://workflows.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`)*
* **Namespace:** `argo-workflows` | **Backend Service:** `svc/argo-workflows-server` (`2746/TCP`, plain HTTP behind Gateway TLS + Cilium WireGuard E-W)

### Interactive UI Login (1-Hour Ephemeral Operator Token)
Mint a short-lived token for the least-privilege `ServiceAccount/argo-operator` (read/submit workflows, pod logs, and events; zero `secrets` access) and paste the **entire output including the `Bearer ` prefix** into the UI login box at `https://workflows.lab.nkester.com`:
```bash
printf 'Bearer %s\n' "$(kubectl create token argo-operator -n argo-workflows --duration=1h)"
```

### CI/CD Submitter Token (`gitlab-ci-runner`)
Extract the scoped CI submission token (`workflows: [get, list, watch, create]`, read-only `workflowtemplates`) to update GitLab CI/CD Variable `ARGO_WORKFLOW_TOKEN` after any Plane 1 cluster rebuild:
```bash
kubectl get secret gitlab-ci-runner-token -n argo-workflows -o jsonpath='{.data.token}' | base64 --decode && echo
```

### Submitting `knative-event-trigger` via HTTPS Gateway REST API
```bash
TOKEN=$(kubectl get secret gitlab-ci-runner-token -n argo-workflows -o jsonpath='{.data.token}' | base64 --decode | tr -d '\r\n')
curl -f -X POST "https://workflows.lab.nkester.com/api/v1/workflows/argo-workflows/submit" \
  -H "Authorization: Bearer ${TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{"resourceKind":"WorkflowTemplate","resourceName":"knative-event-trigger"}'
```

---

## 4. Knative Serving (Kourier Gateway)

* **Namespace:** `knative-serving` | **LoadBalancer VIP:** `10.10.10.17` (Pinned via `CiliumLoadBalancerIPPool/kourier-lb-pool`)
* **External Domain:** `*.fn.lab.nkester.com` (`<svc>-<ns>.fn.lab.nkester.com` → `10.10.10.17` in Google Cloud DNS) | **Internal DNS:** `http://<svc>.<ns>.svc.cluster.local`

List all Knative Services and Revisions:
```bash
kubectl get ksvc,revision -A
```

---

## 5. Longhorn (Distributed Block Storage UI)

* **HTTPS Gateway URL:** `https://longhorn.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`)*
* **Namespace:** `longhorn-system` | **Backend Service:** `svc/longhorn-frontend` (`80/TCP`)

*(Fallback port-forward if Gateway is under maintenance: `kubectl -n longhorn-system port-forward svc/longhorn-frontend 8081:80` → `http://localhost:8081`)*

---

## 6. SeaweedFS FOSS S3 Object Storage (ADR-0013)

* **External HTTPS S3 API:** `https://s3.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`; AWS SigV4 required; `region: homelab-local`)*
* **In-Cluster S3 API:** `http://seaweedfs-s3.seaweedfs.svc.cluster.local:8333`
* **Namespace:** `seaweedfs` | **Provisioned Buckets:** `test-bucket`, `velero-backups`, `argo-artifacts`, `lgtm-loki`, `lgtm-tempo`, `lgtm-mimir`
* **Admin UIs (`ClusterIP`-Only — No Native Auth):** Master (`:9333`) and Filer (`:8888`) are intentionally isolated from North-South Gateway routing.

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

## 7. Grafana & LGTM Observability Stack (ADR-0015)

* **HTTPS Gateway URL:** `https://grafana.lab.nkester.com` *(Let's Encrypt Wildcard TLS via `10.10.10.18`, `Referrer-Policy: no-referrer`)*
* **Namespace:** `monitoring` | **Backend Service:** `svc/kube-prometheus-stack-grafana` (`80/TCP`)
* **Pre-Provisioned Datasources:** Prometheus (live 48h), Mimir (30d SeaweedFS S3), Loki (30d logs), Tempo (30d OTLP traces)
* **In-Cluster OTLP Collector:** `alloy.monitoring-agents.svc.cluster.local:4317` (gRPC) / `:4318` (HTTP)

Extract ESO-hydrated Grafana admin credentials (`admin-user` / `admin-password`):
```bash
kubectl get secret -n monitoring grafana-admin-credentials -o jsonpath='{.data.admin-user}' | base64 --decode
```

```bash
kubectl get secret -n monitoring grafana-admin-credentials -o jsonpath='{.data.admin-password}' | base64 --decode
```

Fallback port-forwards if Gateway is under maintenance (Grafana `http://localhost:3000`, Prometheus `http://localhost:9090`):
```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
```

```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090
```

---

## 8. Core Cluster Health Checks (Read-Only)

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

Verify Let's Encrypt wildcard `Certificate`, Cilium `Gateway`, and `HTTPRoute` bindings:
```bash
kubectl get certificate,gateway,httproute -n gateway-system
```

Verify Cilium WireGuard East-West encryption peers across nodes:
```bash
kubectl -n kube-system exec ds/cilium -- cilium-dbg encrypt status
```
