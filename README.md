# Project Bedrock

InnovateMart's first production deployment: the 11-service [Online Boutique](https://github.com/GoogleCloudPlatform/microservices-demo) (tag `v0.10.7`) on Amazon EKS in `us-east-1`. The infrastructure is written in Terraform, the cart is backed by ElastiCache for Redis, images are built by GitHub Actions and stored in Amazon ECR, traffic comes in through an Application Load Balancer, and Prometheus and Grafana provide monitoring.

| | |
|---|---|
| Student ID | `altsoebar0260052` |
| Region | `us-east-1` |
| Tag on every resource | `Project = barakat-2026-capstone` (provider `default_tags`) |
| Terraform state | `s3://bedrock-tfstate-altsoebar0260052/project-bedrock/terraform.tfstate` (S3 native locking) |

## Architecture

![Project Bedrock architecture](architecture.png)

| Layer | What runs there |
|---|---|
| Network | VPC `project-bedrock-vpc` (`10.0.0.0/16`). Public subnets `10.0.0.0/24` (us-east-1a) and `10.0.1.0/24` (us-east-1b) hold the ALB and the single NAT gateway. Private subnets `10.0.16.0/20` and `10.0.32.0/20` hold the EKS nodes, pod IPs and ElastiCache. |
| Compute | EKS `project-bedrock-cluster` 1.37 (STANDARD support, `API` authentication mode). Managed node group `bedrock-nodes`: 3 × t3.medium, AL2023 x86_64, in the private subnets. Add-ons: vpc-cni, coredns, kube-proxy, eks-pod-identity-agent. |
| Application | 11 Online Boutique deployments in namespace `online-boutique`, installed from the upstream Helm chart (`helm-chart/`, unmodified) as release `onlineboutique`. |
| Data | `cartservice` talks to ElastiCache `bedrock-cart-redis` (cache.t4g.micro, plain Redis on 6379, reachable only from `10.0.0.0/16`). The chart's in-cluster `redis-cart` is disabled. The connection string lives only in Secrets Manager (`project-bedrock/cart-redis`). |
| Images | 11 ECR repositories `project-bedrock/<service>` with scan on push and a keep-last-10 lifecycle policy. Every image is `linux/amd64` and tagged with the 40-character commit SHA. |
| Traffic | Internet → ALB (created by the AWS Load Balancer Controller from Ingress `boutique-ingress`, IP targets) → `frontend` Service → pods. |
| Access | IAM user `bedrock-dev-view`: `ReadOnlyAccess` in AWS, `AmazonEKSViewPolicy` in Kubernetes through an EKS access entry. No `aws-auth` ConfigMap. |
| Delivery | GitHub Actions authenticates with OIDC to role `bedrock-github-actions`; no stored AWS keys. `terraform.yml` plans on PRs and applies on `main` behind the `production` environment. `deploy.yml` builds, pushes and deploys. |
| Monitoring | kube-prometheus-stack (release `kps`, namespace `monitoring`). EKS control plane logs (`api`, `audit`, `authenticator`) go to CloudWatch Logs. |

Pod-level AWS access uses **EKS Pod Identity**: the Load Balancer Controller's service account `kube-system/aws-load-balancer-controller` is associated with role `bedrock-lbc` by Terraform, so it carries no IRSA annotation.

### Repository layout

```
terraform/            all infrastructure (S3 backend, emulator switch in providers.tf)
terraform/policies/   AWS Load Balancer Controller IAM policy (v3.7.1)
src/, helm-chart/     copied unmodified from microservices-demo v0.10.7
helm/values-eks.yaml  chart overrides for EKS (ElastiCache, no LoadBalancer Service)
k8s/ingress.yaml      ALB Ingress
monitoring/           kube-prometheus-stack values
scripts/              state-bucket bootstrap, monitoring install, repo self-check
evidence/             emulator rehearsal output, Grafana screenshot
.github/workflows/    terraform.yml, deploy.yml
```

## Prerequisites

- **Tools:** Git, Docker (4 CPUs, 8 GB memory, 20 GB disk), Terraform ≥ 1.11 (CI uses 1.16.6), AWS CLI v2, kubectl, Helm 3, jq.
- **AWS account:** root user has MFA. Work as an IAM user or SSO role with admin rights in `us-east-1`.
- **Budget:** `bedrock-budget` ($20 monthly, email at 80% of actual spend) is managed in `terraform/budget.tf`. Activate the `Project` cost allocation tag under Billing → Cost allocation tags so the tag filter matches spend. If you created the budget by hand first, import it:
  ```bash
  terraform -chdir=terraform import 'aws_budgets_budget.main[0]' 283083851962:bedrock-budget
  ```
- **Budget email:** the address is a variable, not committed. Locally, put `budget_email = "you@example.com"` in `terraform/terraform.tfvars` (git-ignored). In GitHub, set the repository variable `BUDGET_EMAIL`.
- **State bucket (once):** `./scripts/bootstrap-state.sh` creates `bedrock-tfstate-altsoebar0260052` with versioning, Block Public Access and default encryption. It is the only resource created outside Terraform.

## Rehearsal on the AWS Emulator

Before spending money, the whole Terraform configuration is applied to the [AWS Emulator](https://github.com/aws/aws-emulator) on the laptop. The emulator accepts the same API calls as AWS but runs no workloads.

**The switch.** `variables.tf` declares `use_emulator` (bool, default `false`), and `emulator.tfvars` sets it to `true`. When it is true, `providers.tf` points ec2, eks, ecr, elasticache, iam, secretsmanager and sts at `https://127.0.0.1:9297` through a `dynamic "endpoints"` block, and sets `custom_ca_bundle`, `shared_credentials_files` and the `skip_*` flags to the emulator's files. When it is false, every one of those settings is `null`, so the provider behaves normally. The budget has `count = var.use_emulator ? 0 : 1`, because the emulator does not cover AWS Budgets.

**Local state only.** `terraform/emulator_override.tf` (git-ignored) replaces the S3 backend with `backend "local" { path = "emulator.tfstate" }`, so the rehearsal never touches the real state bucket.

```bash
# 1. Build and start the emulator (macOS: in Docker; loopback only, telemetry off)
docker build -t aws-emulator emulator/
mkdir -p ~/.aws/emulator/9297
docker run --rm -d --name aws-emulator --memory=2g -p 127.0.0.1:9297:9297 \
  -e HOME="$HOME" -v "$HOME/.aws/emulator:$HOME/.aws/emulator" \
  aws-emulator -p 9297 --telemetry off

# 2. Point this shell at it (and away from the real account)
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE
export AWS_ENDPOINT_URL=https://127.0.0.1:9297
export AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
export AWS_CONFIG_FILE=~/.aws/emulator/9297/config
export AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
export AWS_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
aws sts get-caller-identity          # Account must be 000000000000

# 3. Apply twice: the second plan must be empty
cd terraform
rm -f emulator.tfstate*              # emulator state is gone once the container stops
printf 'terraform {\n  backend "local" {\n    path = "emulator.tfstate"\n  }\n}\n' > emulator_override.tf
export TF_DATA_DIR=.terraform-emulator
terraform init
terraform apply -auto-approve -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-apply.txt
terraform plan -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-replan.txt

# 4. Clean up. Terraform loads *_override.tf no matter which TF_DATA_DIR is set,
#    so leaving this file in place points real-AWS runs at the emulator state.
rm -f emulator_override.tf emulator.tfstate*
unset TF_DATA_DIR
```

Result: [`evidence/emulator-apply.txt`](evidence/emulator-apply.txt) ends with `Apply complete! Resources: 69 added`, and [`evidence/emulator-replan.txt`](evidence/emulator-replan.txt) says `No changes.`

Design choices that keep the re-plan clean:
- `aws_elasticache_cluster` does not set `port`. AWS defaults to 6379, and the emulator picks a random port, so setting it would show a diff on every plan.
- Add-on versions are not pinned. EKS picks the default for 1.37.
- `coredns` depends on the node group, the same order that real EKS needs.

## Deploy

### 1. Infrastructure (first time, from the laptop)

The first apply has to come from the laptop, because it creates the OIDC role that the pipeline uses.

```bash
cd terraform
unset TF_DATA_DIR AWS_ENDPOINT_URL AWS_CA_BUNDLE AWS_SHARED_CREDENTIALS_FILE AWS_CONFIG_FILE
ls emulator_override.tf 2>/dev/null && echo "remove it first (see Rehearsal step 4)"
aws sts get-caller-identity                    # your real account, not 000000000000
terraform init -reconfigure                    # backend "s3"
terraform apply                                # ~11 minutes
terraform output -json > ../grading.json

aws eks describe-cluster --name project-bedrock-cluster \
  --query 'cluster.[status,version,upgradePolicy.supportType]'   # ["ACTIVE","1.37","STANDARD"]
aws eks update-kubeconfig --name project-bedrock-cluster --region us-east-1
kubectl get nodes                              # 3 nodes Ready
terraform plan                                 # No changes.
```

The identity that creates the cluster gets cluster-admin (`bootstrap_cluster_creator_admin_permissions = true`). The pipeline role gets its own access entry with `AmazonEKSClusterAdminPolicy`.

### 2. Developer access (`bedrock-dev-view`)

Terraform creates the user, attaches `ReadOnlyAccess` (and nothing else) and creates the EKS access entry with `AmazonEKSViewPolicy` (cluster scope). The password and access key are created by hand, so their secrets never enter Terraform state or Git:

```bash
aws iam create-login-profile --user-name bedrock-dev-view \
  --password '<strong password>' --no-password-reset-required
aws iam create-access-key --user-name bedrock-dev-view     # store it in a password manager, never in Git
aws configure --profile dev                                # paste that key, region us-east-1

aws sts get-caller-identity --profile dev                  # .../user/bedrock-dev-view
aws secretsmanager describe-secret --secret-id project-bedrock/cart-redis --profile dev   # works
aws eks update-kubeconfig --name project-bedrock-cluster --region us-east-1 --profile dev --alias dev --user-alias bedrock-dev-view
kubectl --context dev get pods -A                                  # works
kubectl --context dev auth can-i create deployments -n online-boutique   # no
kubectl --context dev auth can-i get secrets -n online-boutique          # no
```

Reading the secret value as `dev` is denied: `ReadOnlyAccess` does not include `secretsmanager:GetSecretValue`.

### 3. Application

Normally `deploy.yml` does all of this (see Pipeline): run it from the Actions tab with **Run workflow**. The steps, if run by hand from the repository root:

```bash
PREFIX=$(terraform -chdir=terraform output -raw ecr_repository_prefix)
TAG=$(git rev-parse HEAD)

# a. Images: all 11, linux/amd64, same 40-char tag
aws ecr get-login-password | docker login --username AWS --password-stdin "${PREFIX%%/*}"
for s in adservice checkoutservice currencyservice emailservice frontend loadgenerator \
         paymentservice productcatalogservice recommendationservice shippingservice; do
  docker buildx build --platform linux/amd64 --provenance=false -t "$PREFIX/$s:$TAG" --push "src/$s"
done
docker buildx build --platform linux/amd64 --provenance=false -t "$PREFIX/cartservice:$TAG" --push src/cartservice/src

# b. AWS Load Balancer Controller (credentials via Pod Identity, no SA annotation)
helm repo add eks https://aws.github.io/eks-charts && helm repo update eks
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system --version 3.7.1 \
  --set clusterName=project-bedrock-cluster --set region=us-east-1 \
  --set vpcId="$(terraform -chdir=terraform output -raw vpc_id)" \
  --set serviceAccount.create=true --set serviceAccount.name=aws-load-balancer-controller \
  --wait

# c. Online Boutique (Redis endpoint read from Secrets Manager, never committed)
REDIS=$(aws secretsmanager get-secret-value --secret-id project-bedrock/cart-redis \
  --query SecretString --output text)
helm upgrade --install onlineboutique ./helm-chart \
  -n online-boutique --create-namespace \
  -f helm/values-eks.yaml \
  --set images.repository="$PREFIX" \
  --set images.tag="$TAG" \
  --set cartDatabase.connectionString="$REDIS" \
  --wait --timeout 10m

# d. Ingress → ALB
kubectl apply -f k8s/ingress.yaml
ALB=$(kubectl get ingress boutique-ingress -n online-boutique \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl -s -o /dev/null -w '%{http_code}\n' "http://$ALB/_healthz"     # 200
kubectl get pods -n online-boutique                                # 11 Running, no redis-cart
```

### 4. Monitoring

```bash
./scripts/install-monitoring.sh          # kube-prometheus-stack as kps in monitoring
kubectl port-forward -n monitoring svc/kps-grafana 3000:80
```

Open <http://localhost:3000>, then **Dashboards → Kubernetes / Compute Resources / Namespace (Pods)** with namespace `online-boutique`. The screenshot is [`evidence/grafana-boutique.png`](evidence/grafana-boutique.png). `monitoring/kps-values.yaml` gives Grafana a 120-second liveness initial delay, so its first-start migrations (about 35 seconds) are not killed, and a 512Mi memory limit.

### 5. Self-check

`./scripts/check-repo.sh` runs the repository-side grading checks: required paths, JSON files, emulator evidence, no state or keys committed, the Redis endpoint only in `grading.json`, workflow auth, and README headings.

## Pipeline

Both workflows authenticate to AWS with **GitHub OIDC**. `permissions: id-token: write` lets the job request a token, and `aws-actions/configure-aws-credentials` exchanges it for `bedrock-github-actions` credentials (`role-to-assume`). The repository stores no AWS keys.

The role's trust policy (in `terraform/iam.tf`) accepts only:
- the federated principal `token.actions.githubusercontent.com`,
- `aud = sts.amazonaws.com`,
- `sub` like `repo:akanwealth-labs/project-bedrock:*`. This covers `:pull_request`, `:ref:refs/heads/main` and `:environment:production`.
- The same repository in GitHub's immutable subject format, `repo:akanwealth-labs@369396782/project-bedrock@1497376821:*`. Newer organizations send this form of `sub`, with the owner and repo IDs, instead of the classic one. Both patterns name only this repository.

### `terraform.yml`: infrastructure

Triggers on `pull_request` and on `push` to `main`, for changes under `terraform/**`.

| Event | Job | Steps |
|---|---|---|
| Pull request | `plan` | `terraform fmt -check` → `init` → `validate` → `plan`, then a PR comment whose first line is `### Terraform plan`. |
| Push to `main` | `apply` | Uses GitHub environment **`production`**, which requires my approval. Then `terraform apply -auto-approve`. |

A `concurrency` group keeps two runs from racing for the state lock.

### `deploy.yml`: build and release

Triggers on `push` to `main` under `src/**`, `helm/**` or `k8s/**`, and on `workflow_dispatch`.

1. **build:** an 11-way job matrix runs in parallel. Each job runs `docker/build-push-action` for `linux/amd64` and pushes to `project-bedrock/<service>:${{ github.sha }}`. Provenance is off, so each tag is a single amd64 manifest. Layers are cached per service in the GitHub Actions cache.
2. **deploy** (needs build): installs or upgrades the AWS Load Balancer Controller, recovers a release stuck in `pending-*`, reads the Redis connection string from Secrets Manager (masked in logs) and runs the exact `helm upgrade --install onlineboutique ...` command with `TAG=${{ github.sha }}`. It then applies `k8s/ingress.yaml`. The last step fails the run unless `http://$ALB/_healthz` returns 200 within 10 minutes.

### One-time GitHub setup

1. Repository → Settings → Environments → **New environment** `production` → **Required reviewers**: add yourself.
2. Settings → Secrets and variables → Actions → **Variables** → `BUDGET_EMAIL`.
3. Make one change under `terraform/` on a branch, open a PR, check for the `### Terraform plan` comment, merge it, and approve the `apply` job.

## Teardown

Do steps 1 to 3 at the end of **every** work session. Step 4 only after the grade is published.

1. **Delete the Ingress first**, then wait until the ALB is gone. Otherwise the ALB and its security groups stay behind and block VPC deletion.
   ```bash
   kubectl delete -f k8s/ingress.yaml
   aws elbv2 describe-load-balancers --query "LoadBalancers[?contains(LoadBalancerName,'onlinebo')].LoadBalancerName"   # repeat until []
   ```
2. **Uninstall the Helm releases.**
   ```bash
   helm uninstall kps -n monitoring
   helm uninstall onlineboutique -n online-boutique
   helm uninstall aws-load-balancer-controller -n kube-system
   ```
3. **Destroy the infrastructure** (~14 minutes).
   ```bash
   terraform -chdir=terraform destroy
   ```
   `bedrock-dev-view` has `force_destroy = true`, so its hand-made access key and login profile are removed with it. ECR repositories use `force_delete`, and the secret has a 0-day recovery window, so the next `apply` can reuse every name.
4. **After grading only:** delete any remaining `bedrock-dev-view` access key, then empty and delete the state bucket (it is versioned, so delete every version).
   ```bash
   aws iam list-access-keys --user-name bedrock-dev-view    # if the user still exists
   aws s3api delete-objects --bucket bedrock-tfstate-altsoebar0260052 \
     --delete "$(aws s3api list-object-versions --bucket bedrock-tfstate-altsoebar0260052 \
       --query '{Objects: [Versions, DeleteMarkers][][].{Key: Key, VersionId: VersionId}}' --output json)"
   aws s3api delete-bucket --bucket bedrock-tfstate-altsoebar0260052
   ```

Approximate cost while running: $0.34 an hour (about $8 a day). `bedrock-budget` emails at 80% of $20.
# project-bedrock
