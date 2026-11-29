#!/usr/bin/env bash
# Lab 10 Ex3 - edge-readiness report for every usms- Lambda function.
# Prints ONE JSON document on stdout. Diagnostics go to stderr. Read-only.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"
# shellcheck disable=SC1091
source "$REPO_ROOT/configs/course.env"

FUNCS_JSON=$(aws lambda list-functions \
  --query 'Functions[?starts_with(FunctionName, `usms-`)]' --output json)

NAMES=$(printf '%s' "$FUNCS_JSON" | python3 -c 'import json,sys; [print(f["FunctionName"]) for f in json.load(sys.stdin)]' | tr -d '\r')
echo "found $(printf '%s\n' "$NAMES" | grep -c . || true) usms- function(s)" >&2

COUNTS=""
for fn in $NAMES; do
  v=$(aws lambda list-versions-by-function --function-name "$fn" \
        --query "length(Versions[?Version!='\$LATEST'])" --output text)
  a=$(aws lambda list-aliases --function-name "$fn" --query 'length(Aliases)' --output text)
  echo "  $fn: $v published version(s), $a alias(es)" >&2
  COUNTS="${COUNTS}${fn} ${v} ${a}"$'\n'
done

FUNCS_JSON="$FUNCS_JSON" COUNTS="$COUNTS" python3 - << 'PY'
import json, os
funcs = json.loads(os.environ['FUNCS_JSON'])
counts = {}
for line in os.environ['COUNTS'].splitlines():
    if line.strip():
        n, v, a = line.split()
        counts[n] = (int(v), int(a))

report = []
for f in sorted(funcs, key=lambda x: x['FunctionName']):
    name = f['FunctionName']
    runtime = f.get('Runtime', '')
    memory = int(f.get('MemorySize', 0))
    timeout = int(f.get('Timeout', 0))
    env = (f.get('Environment') or {}).get('Variables') or {}
    vpc = (f.get('VpcConfig') or {}).get('SubnetIds') or []
    versions, aliases = counts.get(name, (0, 0))
    mem_cap, time_cap = (128, 5) if 'viewer' in name else (10240, 30)

    fails = []
    if not runtime.startswith(('nodejs', 'python')): fails.append('runtime ' + runtime)
    if env:              fails.append('has environment variables')
    if vpc:              fails.append('has VPC configuration')
    if versions < 1:     fails.append('no published version')
    if memory > mem_cap: fails.append('memory %d > %d' % (memory, mem_cap))
    if timeout > time_cap: fails.append('timeout %d > %d' % (timeout, time_cap))

    report.append({'name': name, 'runtime': runtime, 'memory': memory,
                   'timeout': timeout, 'versions': versions, 'aliases': aliases,
                   'env_vars': bool(env), 'edge_eligible': not fails,
                   'fails': fails})
print(json.dumps(report, indent=2))
PY
