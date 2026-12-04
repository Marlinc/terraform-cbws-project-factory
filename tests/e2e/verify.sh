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

check "project display name is set" \
  jq -e '.displayName == "project-factory e2e"' <<<"$project_json"

for service in iam.cbws.xyz compute.cbws.cloud; do
  check "service ${service} is enabled" \
    jq -e --arg s "$service" '.services[] | select(.config.name == $s and .state == "SERVICE_STATE_ENABLED")' <<<"$services_json"
done

check "workload service account exists" \
  jq -e --arg e "$workload" '[.. | .email? // empty] | index($e) != null' <<<"$accounts_json"

check "workload service account has exactly the image-user role on the project" \
  jq -e --arg m "serviceAccount:${workload}" \
  '[.bindings[] | select(.members | index($m)) | .role] == ["services/compute.cbws.cloud/roles/image-user"]' <<<"$policy_json"

check "impersonator can generate tokens for the workload account" \
  jq -e --arg m "$impersonator" \
  '.bindings[] | select(.role == "services/iam.cbws.xyz/roles/service-account-token-generate") | .members | index($m) != null' <<<"$sa_policy_json"

if [ "$failures" -gt 0 ]; then
  echo "${failures} check(s) failed"
  exit 1
fi
echo "all checks passed"
