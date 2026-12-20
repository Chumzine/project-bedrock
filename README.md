# Project Bedrock

InnovateMart's first production deployment of the Online Boutique microservices (Google `microservices-demo`, tag `v0.10.7`) on Amazon EKS, built as code with Terraform, deployed with Helm and GitHub Actions (OIDC), backed by ElastiCache Redis and monitored with Prometheus and Grafana.

- Student ID: `bar0260279`
- Region: `us-east-1`
- Every AWS resource carries the tag `Project = barakat-2026-capstone` (set with `default_tags`).

## Architecture

![Project Bedrock architecture](architecture.drawio.png)

Traffic flows from the internet to an Application Load Balancer, which the AWS Load Balancer Controller creates from the `boutique-ingress` Ingress, to the `frontend` service on the EKS nodes. The 11 services run in the `online-boutique` namespace. The cart service stores carts in ElastiCache for Redis (`bedrock-cart-redis`) instead of the chart's in-cluster Redis. The Redis address is stored in Secrets Manager (`project-bedrock/cart-redis`) and passed to Helm at deploy time, so it is never committed.

| Layer | Implementation |
|---|---|
| Network | VPC `project-bedrock-vpc` (10.0.0.0/16), 2 public and 2 private subnets in us-east-1a and us-east-1b, 1 NAT gateway |
| Compute | EKS `project-bedrock-cluster` 1.37 (STANDARD support), node group `bedrock-nodes` (3 x t3.medium, AL2023 x86_64, private subnets) |
| Images | 11 ECR repositories `project-bedrock/<service>`, scan on push, lifecycle keeps the last 10 images |
| Data | ElastiCache Redis `bedrock-cart-redis` (cache.t4g.micro, 1 node, no transit encryption) in private subnets |
| Access | Read-only IAM user `bedrock-dev-view`, mapped with an EKS access entry (`AmazonEKSViewPolicy`) |
| Delivery | GitHub Actions with OIDC: `terraform.yml` and `deploy.yml` |
| Monitoring | kube-prometheus-stack (release `kps`, namespace `monitoring`) and EKS control plane logs in CloudWatch |

## Prerequisites

- An AWS account, working as an IAM user or SSO role (never root, MFA enabled on root)
- Git, Docker Desktop (WSL 2), Terraform 1.11 or later, AWS CLI v2, kubectl, Helm and jq
- A public GitHub repository for this project
- The state bucket created once by hand (the only resource made outside Terraform):

```bash
B=bedrock-tfstate-bar0260279
aws s3api create-bucket --bucket $B --region us-east-1
aws s3api put-bucket-versioning --bucket $B --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket $B --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

- The budget `bedrock-budget` ($20 monthly, email alert at 80%) was created by hand on day one and imported into Terraform (`terraform import 'aws_budgets_budget.main[0]' <account-id>:bedrock-budget`).
- Never commit access keys, passwords or the Redis endpoint. The Redis endpoint appears only in `grading.json`.

## Rehearsal on the AWS Emulator

Before spending money, the Terraform was rehearsed against the AWS Emulator running in Docker on port 9297.

1. Build and start the emulator (see the Dockerfile in the brief), then point the shell at it:

```bash
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE
export AWS_ENDPOINT_URL=https://127.0.0.1:9297
export AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
export AWS_CONFIG_FILE=~/.aws/emulator/9297/config
export AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
export AWS_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
aws sts get-caller-identity     # account 000000000000
```

2. The `use_emulator` variable (default `false`) switches `providers.tf` to a dynamic `endpoints` block that targets `https://127.0.0.1:9297`. The budget uses `count = var.use_emulator ? 0 : 1`.
3. A local-only `terraform/emulator_override.tf` replaces the S3 backend with local state. It is git-ignored, as are `emulator.tfstate*` and `.terraform-emulator/`.
4. Apply, then re-plan:

```bash
cd terraform
export TF_DATA_DIR=.terraform-emulator
terraform init
terraform apply -auto-approve -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-apply.txt
terraform plan -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-replan.txt
```

The evidence is committed: `evidence/emulator-apply.txt` ends in "Apply complete!" (66 resources) and `evidence/emulator-replan.txt` reports "No changes."

## Deploy

1. **Infrastructure** (from a laptop for the first apply, because it creates the GitHub OIDC role):

```bash
cd terraform
terraform init          # S3 backend, use_lockfile = true
terraform apply
aws eks update-kubeconfig --name project-bedrock-cluster --region us-east-1
kubectl get nodes       # 3 nodes Ready
terraform output -json > ../grading.json
```

2. **AWS Load Balancer Controller** (Pod Identity, no role annotation on the service account; chart 3.8.0 matches the IAM policy in `terraform/lbc_iam_policy.json`):

```bash
helm repo add eks https://aws.github.io/eks-charts && helm repo update
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system --version 3.8.0 \
  --set clusterName=project-bedrock-cluster --set region=us-east-1 \
  --set vpcId=$(terraform -chdir=terraform output -raw vpc_id) \
  --set serviceAccount.create=true --set serviceAccount.name=aws-load-balancer-controller \
  --wait --timeout 5m
```

3. **Application**: run the `deploy` workflow (Actions, Run workflow). It builds the 11 images for linux/amd64 tagged with the commit SHA, reads the Redis connection string from Secrets Manager and runs:

```bash
helm upgrade --install onlineboutique ./helm-chart -n online-boutique --create-namespace \
  -f helm/values-eks.yaml --set images.repository="$PREFIX" --set images.tag="$TAG" \
  --set cartDatabase.connectionString="$REDIS" --wait --timeout 10m
kubectl apply -f k8s/ingress.yaml
```

4. **Monitoring**:

```bash
helm upgrade --install kps oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace -f monitoring/kps-values.yaml --wait --timeout 10m
kubectl port-forward -n monitoring svc/kps-grafana 3000:80
```

Grafana's liveness probe has a 120 second initial delay and a 512Mi memory limit (`monitoring/kps-values.yaml`). The screenshot `evidence/grafana-boutique.png` shows the 11 Boutique pods.

5. **Developer access** (Stage 5): `bedrock-dev-view` has only `ReadOnlyAccess`, an EKS access entry with `AmazonEKSViewPolicy` (cluster scope) and no `aws-auth` edits. The console password and the access key were created by hand with the AWS CLI so they never enter Terraform state or Git.

The shop URL is recorded in `submission.json` as `store_url`.

## Pipeline

Both workflows authenticate to AWS with GitHub OIDC (`aws-actions/configure-aws-credentials` with `role-to-assume`). No AWS keys are stored in the repository or in GitHub secrets.

- **`.github/workflows/terraform.yml`** runs for changes under `terraform/**`. On pull requests it runs `terraform fmt -check`, `validate` and `plan`, then posts the plan as a comment starting with `### Terraform plan`. On push to `main` the apply job uses the `production` GitHub environment, which requires my approval.
- **`.github/workflows/deploy.yml`** runs on pushes to `main` that change `src/**`, `helm/**` or `k8s/**`, and on manual dispatch. A matrix job builds and pushes all 11 images (`--platform linux/amd64`, tag `${{ github.sha }}`). A second job runs the Helm deploy from step 3 above, applies the Ingress, and fails unless `http://<alb>/_healthz` returns 200.

### Notes

- **Shared OIDC provider.** An AWS account can have only one GitHub OIDC provider per URL, and this account already had one for another project. Terraform therefore reads it with a `data` source instead of creating it, so `terraform destroy` never removes it. The role `bedrock-github-actions` trusts that provider with `aud = sts.amazonaws.com` and a `sub` limited to this repository only.
- **Subject format.** GitHub currently issues `sub` claims in the form `repo:<owner>@<owner-id>/<repo>@<repo-id>:...`. The trust policy allows both that form (with this repository's exact IDs) and `repo:<owner>/<repo>:*`.

## Teardown

Run steps 1 to 3 at the end of every work session. Run all four only after the grade is published. Skipping step 1 leaves the ALB and its security groups behind, and they block VPC deletion.

1. Delete the Ingress, then wait until the ALB has disappeared from the EC2 console (Load Balancers):

```bash
kubectl delete -f k8s/ingress.yaml
```

2. Uninstall the Helm releases:

```bash
helm uninstall kps -n monitoring
helm uninstall onlineboutique -n online-boutique
helm uninstall aws-load-balancer-controller -n kube-system
```

3. Destroy the infrastructure:

```bash
cd terraform && terraform destroy
```

4. After the grade is published: delete the access key of `bedrock-dev-view` if Terraform did not (`aws iam list-access-keys --user-name bedrock-dev-view`, then `delete-access-key`), then empty and delete the state bucket:

```bash
B=bedrock-tfstate-bar0260279
aws s3api delete-objects --bucket $B --delete "$(aws s3api list-object-versions --bucket $B --output json --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}')"
aws s3api delete-objects --bucket $B --delete "$(aws s3api list-object-versions --bucket $B --output json --query '{Objects: DeleteMarkers[].{Key:Key,VersionId:VersionId}}')"
aws s3api delete-bucket --bucket $B
```

To bring the stack back: `terraform apply`, reinstall the Load Balancer Controller, then run the `deploy` workflow. ECR repositories are deleted with their images on destroy, so the deploy run rebuilds them.
