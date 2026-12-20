# Infrastructure & IP Address Management (IPAM)

## 1. Local & Cloud-Edge DNS Schema
* **Internal Kubernetes Traffic:** `cluster.local`
* **North-South HTTPS Gateway (`10.10.10.18`):** `lab.nkester.com` & `*.lab.nkester.com` — ACME `DNS-01` subzone delegated from Squarespace (`nkester.com`) to Google Cloud DNS (`nkester-homelab-platform` / `lab-nkester-com`), with apex `lab.nkester.com.` and wildcard `*.lab.nkester.com.` `A` records pointing to `10.10.10.18` (see [ADR-0012](../../docs/adr/0012-ingress-tls-and-nginx-retirement.md) and [ADR-0014](../../docs/adr/0014-cilium-gateway-api-wireguard-and-forecastle-portal.md)).
* **Knative Kourier Serverless (`10.10.10.17`):** `*.fn.lab.nkester.com` (`<service>-<namespace>.fn.lab.nkester.com`, wildcard `A` record `*.fn.lab.nkester.com. -> 10.10.10.17` in Google Cloud DNS).
* **Upstream Forwarders:** `1.1.1.1` (Cloudflare) / `8.8.8.8` (Google)

## 2. IP Allocation: Analytic Enclave (VLAN 10)
**Subnet:** `10.10.10.0/24` | **Gateway:** `10.10.10.1`

### 2.1 Infrastructure Block
| Hostname | Role | IP Address | MAC Address | Allocation |
| :--- | :--- | :--- | :--- | :--- |
| **ER605** | Gateway | `10.10.10.1` | N/A | Static |
| **RBR50** | Orbi Base | `10.10.10.3` | [Logged in Router] | Static |
| **RBS50** | Orbi Satellite| `10.10.10.4` | [Logged in Router] | Static |
| **TL-SG108E** | Switch | `10.10.10.5` | [Logged in Router] | Static |

### 2.2 Kubernetes Bare-Metal Compute Block
| Hostname | Role | Hardware Model | IP Address | MAC Address | Allocation |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **controlplane-1** | Talos Control Plane | HP Compaq Pro 6300 SFF (20GB RAM, 256GB SSD + 931.5GB HDD) | `10.10.10.51` | `A0-48-1C-98-4E-E3` | Static (OS) / DHCP Reservation |
| **worker-1** | Talos Worker 01 | HP Pavilion 590-p0xxx (12GB RAM, Dual 931.5GB HDDs) | `10.10.10.52` | `F4-39-09-33-DC-F9` | Static (OS) / DHCP Reservation |
| **worker-2** | Talos Worker 02 | Lenovo ideacenter 310S-08IAP (8GB RAM, 465.8GB HDD) | `10.10.10.53` | `6C-4B-90-45-42-16` | Static (OS) / DHCP Reservation |

### 2.3 Kubernetes Virtual IP (VIP) & Routing Blocks
| Service | Purpose | IP / Range | Manager / Pool |
| :--- | :--- | :--- | :--- |
| **API Server VIP** | HA Control Plane | `10.10.10.10` | Talos Native L2 VIP |
| **Kourier Gateway** | Knative Serverless Ingress | `10.10.10.17` | Cilium LB IPAM (`kourier-lb-pool` `serviceSelector`) + L2 |
| **Cilium Gateway API** | Primary North-South HTTPS Gateway (`gateway-system`) | `10.10.10.18` | Cilium LB IPAM (`gateway-lb-pool` `serviceSelector`) + L2 |
| **Shared LB Pool** | Unallocated LoadBalancer VIPs | `10.10.10.19 - 10.10.10.25` | Cilium LB IPAM (`homelab-lb-pool`) |

### 2.4 CNI, East-West Encryption & Pod Networking Block
| Service | Purpose | IP / Range | Manager |
| :--- | :--- | :--- | :--- |
| **Pod CIDR** | eBPF Native Routing Range | `10.244.0.0/16` | Cilium IPAM |
| **WireGuard Mesh** | Transparent East-West Pod Encryption (`cilium_wg0`) | UDP `51871` | Cilium `1.20.5` / OpenTofu |
| **Hubble Relay** | Flow Telemetry Service | Port `4245/TCP` | Helm / OpenTofu |