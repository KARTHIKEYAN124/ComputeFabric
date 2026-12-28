#!/usr/bin/env bash
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
mkdir -p build
tf() { terraform -chdir=infra "$@"; }
backend() {
 tf init -reconfigure -input=false -backend-config="bucket=$TF_STATE_BUCKET" -backend-config="use_lockfile=true"
}
setup() {
 python3.11 -m venv .venv
 source .venv/bin/activate
 pip install -q -r app/api/requirements.txt -r app/worker/requirements.txt -r lambdas/requirements.txt ruff pytest httpx matplotlib
}
case "$1" in
validate)
 terraform fmt -check -recursive bootstrap
 terraform fmt -check -recursive infra
 tf init -backend=false
 tf validate
 tflint --recursive
 checkov -d infra --quiet --framework terraform --compact --skip-check "$(cut -d' ' -f1 docs/checkov.txt | paste -sd, -)"
 setup
 ruff check app lambdas loadtest tests
 python -m pytest tests
 ;;
plan)
 backend
 tf plan -input=false -no-color >build/plan
 grep -E '^(Plan:|No changes)' build/plan >build/summary
 ;;
destroy)
 setup
 backend
 tf destroy -input=false -auto-approve
 ;;
deploy)
 setup
 backend
 release="$TF_VAR_app_version"
 bucket="s3://$TF_VAR_artifacts_bucket"
 zip -qr build/app.zip app -x '*__pycache__*'
 aws s3 cp build/app.zip "$bucket/app/$release/app.zip"
 curl -fsSL https://truststore.pki.rds.amazonaws.com/us-east-1/us-east-1-bundle.pem -o build/rds.pem
 for fn in fast_task reaper approval_request approve; do
   dir="build/$fn"
   mkdir -p "$dir"/{lambdas,app/common,app/worker/tasks}
   pip install -q -r lambdas/requirements.txt -t "$dir"
   cp lambdas/"$fn"/handler.py build/rds.pem "$dir"
   cp lambdas/database.py "$dir/lambdas/"
   cp app/common/config.py "$dir/app/common/"
   cp app/worker/tasks/monte_carlo.py "$dir/app/worker/tasks/"
   (cd "$dir" && zip -qr "../$fn.zip" .)
   aws s3 cp "build/$fn.zip" "$bucket/lambdas/$release/$fn.zip"
 done
 tf apply -input=false -auto-approve
 if [[ "$(tf output -raw academy_sql_queue)" == true ]]; then
   python scripts/rollout.py "$release" "$TF_VAR_artifacts_bucket"
 else
 declare -A ids
 for output in api_group worker_group; do
   group=$(tf output -raw "$output")
   ids[$group]=$(aws autoscaling start-instance-refresh --auto-scaling-group-name "$group" --preferences '{"MinHealthyPercentage":50,"InstanceWarmup":120,"SkipMatching":true}' --query InstanceRefreshId --output text)
 done
 deadline=$((SECONDS+900))
 for group in "${!ids[@]}"; do
   while true; do
     status=$(aws autoscaling describe-instance-refreshes --auto-scaling-group-name "$group" --instance-refresh-ids "${ids[$group]}" --query 'InstanceRefreshes[0].Status' --output text)
     echo "$group $status"
     case "$status" in
       Successful) break ;;
       Pending|InProgress|Baking) ;;
       *) exit 1 ;;
     esac
     ((SECONDS < deadline)) || exit 1
     sleep 15
   done
 done
 fi
 if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
   printf '[Portal](%s) | [CloudWatch](%s)\n' "$(tf output -raw public_url)" "$(tf output -raw dashboard)" >> "$GITHUB_STEP_SUMMARY"
 fi
 ;;
smoke)
 backend
 url=$(tf output -raw public_url)
 curl -fsS --retry 10 --retry-all-errors --retry-delay 6 "$url/health" | jq -e '.status=="ok"'
 code=$(curl -sS -o build/task -w '%{http_code}' -H 'Content-Type: application/json' -d '{"type":"monte_carlo_pi","params":{"samples":10000}}' "$url/tasks")
 [[ "$code" == 202 ]]
 id=$(jq -er .task_id build/task)
 deadline=$((SECONDS+120))
 while ((SECONDS < deadline)); do
   row=$(curl -fsS --max-time 10 "$url/tasks/$id")
   if jq -e '.status=="done"' <<<"$row" >/dev/null; then
     curl -fsS "$(jq -er .result_url <<<"$row")" | jq -e '.estimate>0'
     exit 0
   fi
   sleep 3
 done
 exit 1
 ;;
loadtest)
 setup
 backend
 url=$(tf output -raw public_url)
 start=$(date -u +%FT%TZ)
 [[ "${DURATION:-20}" =~ ^[0-9]+$ ]] || exit 1
 deadline=$((SECONDS+60*${DURATION:-20}))
 flags=()
 if [[ "${MIX:-true}" == true ]]; then flags+=(--mix); fi
 python loadtest/submit.py --url "$url" --count "${COUNT:-1000}" "${flags[@]}"
 while ((SECONDS < deadline)); do
   sleep 15
   if curl -fsS "$url/stats" | jq -e '.depth+.inflight+.queued+.running==0' >/dev/null; then break; fi
 done
 while ((SECONDS < deadline)); do
   if curl -fsS "$url/stats" | jq -e '.workers==1 and .depth==0 and .inflight==0' >/dev/null; then break; fi
   sleep 30
 done
 sleep 90
 namespace=AWS/SQS
 if [[ "$(tf output -raw academy_sql_queue)" == true ]]; then namespace=ComputeFabric; fi
 python loadtest/export_metrics.py --start "$start" --queue-namespace "$namespace"
 ;;
*) exit 2 ;;
esac
