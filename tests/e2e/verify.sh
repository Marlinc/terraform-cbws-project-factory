#!/usr/bin/env bash
# Checks the project that tests/e2e/main.tf created, through the CBWS API.
#
# Usage: verify.sh <project-id> <organization-uuid> <impersonator-member>
set -euo pipefail

project=$1
organization=$2
impersonator=$3
workload="e2e-workload@${project}.iam-sa.cbws.xyz"
failures=0

check() {
  local name=$1
  shift
  if "$@" >/dev/null; then
    echo "ok   - ${name}"
  else
    echo "FAIL - ${name}"
    failures=$((failures + 1))
  fi
}

project_json=$(cbws projects get "$project" -f json)
policy_json=$(cbws projects get-iam-policy "$project" -f json)
services_json=$(cbws -p "$project" services list -f json)
accounts_json=$(cbws -p "$project" iam service-accounts list -f json)
sa_policy_json=$(cbws -p "$project" iam service-accounts get-iam-policy e2e-workload -f json)

check "project is in organization ${organization}" \
  jq -e --arg o "organizations/${organization}" '.organization == $o' <<<"$project_json"

expected_parent=${E2E_PARENT:-organizations/${organization}}
check "project parent is ${expected_parent}" \
  jq -e --arg p "$expected_parent" '.parent == $p' <<<"$project_json"

check "project display name is set" \
  jq -e '.displayName == "project-factory e2e"' <<<"$project_json"

for service in iam.cbws.xyz; do
  check "service ${service} is enabled" \
    jq -e --arg s "$service" '.services[] | select(.config.name == $s and .state == "SERVICE_STATE_ENABLED")' <<<"$services_json"
done

check "workload service account exists" \
  jq -e --arg e "$workload" '[.. | .email? // empty] | index($e) != null' <<<"$accounts_json"

check "workload service account has exactly the service-account-user role on the project" \
  jq -e --arg m "serviceAccount:${workload}" \
  '[.bindings[] | select(.members | index($m)) | .role] == ["services/iam.cbws.xyz/roles/service-account-user"]' <<<"$policy_json"

check "impersonator can generate tokens for the workload account" \
  jq -e --arg m "$impersonator" \
  '.bindings[] | select(.role == "services/iam.cbws.xyz/roles/service-account-token-generate") | .members | index($m) != null' <<<"$sa_policy_json"

# The checks above read configuration. The checks below use it: they act as
# the workload account through the impersonation grant. The caller must be the
# impersonator passed to this script. The token is never printed.
token=$(cbws iam service-accounts generate-access-token "$workload" 2>/dev/null || true)
check "impersonator can mint a token for the workload account" test -n "$token"

workload_id=$(jq -r --arg e "$workload" '.[] | select(.email == $e) | .uniqueId' <<<"$accounts_json")
token_sub=$(cut -d. -f2 <<<"$token" | tr '_-' '/+' | base64 -d 2>/dev/null | jq -r '.sub' 2>/dev/null || true)
check "the token acts as the workload account" test -n "$workload_id" -a "$token_sub" = "$workload_id"

# The workload account holds no role that grants projects.cbws.xyz/Project/get,
# so reading the project must fail with PermissionDenied (gRPC code 7). Any
# other result proves nothing.
denied() {
  local body
  body=$(curl -s -H "Authorization: Bearer ${token}" "https://projects.cbws.cloud/v1alpha1/projects/${project}")
  jq -e '.code == 7 and (.message | contains("Project/get denied"))' <<<"$body"
}
check "the workload account cannot read the project" denied

if [ "$failures" -gt 0 ]; then
  echo "${failures} check(s) failed"
  exit 1
fi
echo "all checks passed"
