#!/usr/bin/env bash
# Runs the repository-side grading checks (Section 9) locally before submitting.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
ok()  { printf '  PASS  %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

echo "STD-01 required paths"
for p in README.md submission.json grading.json architecture.png \
  terraform/{backend,providers,variables,vpc,eks,ecr,elasticache,secrets,iam,budget,outputs}.tf \
  terraform/emulator.tfvars src helm-chart helm/values-eks.yaml k8s/ingress.yaml \
  monitoring/kps-values.yaml evidence/emulator-apply.txt evidence/emulator-replan.txt \
  evidence/grafana-boutique.png .github/workflows/terraform.yml .github/workflows/deploy.yml; do
  [ -e "$p" ] && ok "$p" || bad "$p missing"
done

echo "STD-02 / STD-03 json"
jq -e 'has("student_id") and has("full_name") and has("aws_account_id") and has("github_repo") and has("store_url")' submission.json >/dev/null && ok submission.json || bad submission.json
if [ -f grading.json ]; then
  jq -e '(keys|sort) == (["cluster_endpoint","cluster_name","ecr_repository_prefix","github_actions_role_arn","redis_endpoint","redis_secret_name","region","vpc_id"]) and ([.[].sensitive]|any|not)' grading.json >/dev/null && ok grading.json || bad "grading.json outputs"
fi

echo "EMU"
grep -q 'Apply complete!' evidence/emulator-apply.txt && grep -q project-bedrock-cluster evidence/emulator-apply.txt && ok EMU-03 || bad EMU-03
grep -q 'No changes.' evidence/emulator-replan.txt && ok EMU-04 || bad EMU-04
[ -z "$(git ls-files | grep -E 'emulator_override\.tf|emulator\.tfstate|\.tfstate')" ] && ok "EMU-05/INF-07 no state committed" || bad "state file tracked"

echo "DAT-06 redis endpoint only in grading.json"
if [ -f grading.json ]; then
  R=$(jq -r .redis_endpoint.value grading.json)
  hits=$(git grep -l -F "$R" -- . ':!grading.json' || true)
  [ -z "$hits" ] && ok DAT-06 || bad "DAT-06: $hits"
fi

echo "DEV-06 no AWS keys in history"
if git rev-parse HEAD >/dev/null 2>&1 && git log -p --all | grep -Eq '(AKIA|ASIA)[A-Z0-9]{16}'; then bad DEV-06; else ok DEV-06; fi

echo "CI-01 workflows"
for w in .github/workflows/terraform.yml .github/workflows/deploy.yml; do
  grep -q 'id-token: write' "$w" && grep -q role-to-assume "$w" && ! grep -qi aws-access-key-id "$w" && ok "$w" || bad "$w"
done

echo "DOC-01 README headings"
got=$(grep -E '^## ' README.md | grep -E '^## (Architecture|Prerequisites|Rehearsal on the AWS Emulator|Deploy|Pipeline|Teardown)$' | tr '\n' '|')
[ "$got" = "## Architecture|## Prerequisites|## Rehearsal on the AWS Emulator|## Deploy|## Pipeline|## Teardown|" ] && ok DOC-01 || bad "DOC-01: $got"

exit $fail
