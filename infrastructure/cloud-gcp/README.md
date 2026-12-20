# Cloud Edge & Disaster Recovery IaC (`infrastructure/cloud-gcp`)

Declarative OpenTofu root module managing Google Cloud Platform (`nkester-homelab-platform`) edge and disaster recovery resources for the bare-metal Kubernetes enclave (including the `lab.nkester.com.` Cloud DNS subzone, apex `lab.nkester.com. -> 10.10.10.18`, wildcard `*.lab.nkester.com. -> 10.10.10.18`, Knative `*.fn.lab.nkester.com. -> 10.10.10.17` `A` records, and least-privilege `cert-manager` DNS-01 IAM).

## Architectural Boundaries
* **Isolated Remote State (`homelab-cloud-gcp`):** Hard-pinned in [`init-state.sh`](./init-state.sh) to `/api/v4/projects/32259774/terraform/state/homelab-cloud-gcp`, strictly decoupled from `infrastructure/bootstrap` (`homelab-bootstrap`) so cloud DNS and Feature 5.3 Velero DR storage remain operable even if the physical cluster is offline.
* **Zero-Token-in-Git & Narrow State Token Scope:** Authenticates to GCP via local Application Default Credentials (`gcloud auth application-default login`) and to GitLab HTTP state via a Terraform-state-scoped PAT in `.env`. Service Account keys stay encrypted in remote state and are retrieved on demand (`tofu output -raw gcp_clouddns_sa_key_base64`) without writing `.json` files to disk.

## Usage

1. Copy or create an untracked `.env` file with your GitLab state credentials (`GITLAB_USER`, `GITLAB_PROJECT_ID=32259774`, `GITLAB_TOKEN`).
2. Initialize the remote GitLab HTTP state backend:
   ```bash
   bash ./init-state.sh
   ```
3. Review the plan and apply:
   ```bash
   tofu plan
   ```
   ```bash
   tofu apply
   ```
4. Retrieve the single-line Base64 Service Account key for GitLab CI/CD Variable `GCP_CLOUDDNS_SA_KEY`:
   ```bash
   tofu output -raw gcp_clouddns_sa_key_base64 && echo
   ```
