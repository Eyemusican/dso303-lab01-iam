#!/usr/bin/env bash
# Lab 13 Exercise 3: are the USMS alarm thresholds defensible?
# For every alarm whose name begins usms- (metric AND composite), print one JSON
# document to stdout: the alarm's configuration plus what its metric actually did
# over the last 24 hours. stdout is valid JSON and nothing else; diagnostics go to stderr.
# Read-only. Works from any directory.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck disable=SC1091
source "$REPO_ROOT/configs/course.env"

exec python3 -c '
import datetime, json, subprocess, sys

def log(msg):
    print("usms-threshold-report: " + msg, file=sys.stderr)

def aws(*args):
    """Run the AWS CLI and return parsed JSON. Python calls aws.exe directly, so no shell path rewriting."""
    out = subprocess.run(["aws", *args, "--output", "json"], capture_output=True, text=True)
    if out.returncode != 0:
        log("aws %s failed: %s" % (args[1], out.stderr.strip().splitlines()[-1] if out.stderr.strip() else "?"))
        return None
    return json.loads(out.stdout or "null")

resp = aws("cloudwatch", "describe-alarms", "--alarm-name-prefix", "usms-",
           "--alarm-types", "MetricAlarm", "CompositeAlarm") or {}
metric_alarms = resp.get("MetricAlarms") or []
composites = resp.get("CompositeAlarms") or []
log("%d metric alarm(s), %d composite alarm(s) returned" % (len(metric_alarms), len(composites)))

now = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
start = (now - datetime.timedelta(hours=24)).strftime("%Y-%m-%dT%H:%M:%SZ")
end = now.strftime("%Y-%m-%dT%H:%M:%SZ")

BREACH = {
    "GreaterThanThreshold": lambda v, t: v > t,
    "GreaterThanOrEqualToThreshold": lambda v, t: v >= t,
    "LessThanThreshold": lambda v, t: v < t,
    "LessThanOrEqualToThreshold": lambda v, t: v <= t,
}

report = []
for a in metric_alarms:
    stat = a.get("Statistic")
    period = a.get("Period") or 60
    args = ["cloudwatch", "get-metric-statistics",
            "--namespace", a.get("Namespace", ""), "--metric-name", a.get("MetricName", ""),
            "--start-time", start, "--end-time", end, "--period", str(period),
            "--statistics", "Minimum", "Maximum", "Sum", "SampleCount"]
    if stat and stat not in ("Minimum", "Maximum", "Sum", "SampleCount"):
        args.append(stat)
    dims = a.get("Dimensions") or []
    if dims:                                   # the exact dimension set the alarm watches
        args += ["--dimensions"] + ["Name=%s,Value=%s" % (d["Name"], d["Value"]) for d in dims]
    points = (aws(*args) or {}).get("Datapoints") or []
    samples = sum(p.get("SampleCount", 0) for p in points)
    total = sum(p.get("Sum", 0) for p in points)
    observed = {
        "min": min((p["Minimum"] for p in points), default=None),
        "avg": round(total / samples, 4) if samples else None,
        "max": max((p["Maximum"] for p in points), default=None),
        "samples": samples,
    }
    test = BREACH.get(a.get("ComparisonOperator"))
    threshold = a.get("Threshold")
    breached = bool(test and stat and any(stat in p and test(p[stat], threshold) for p in points))
    if not points:
        log("%s: no data in the last 24 hours" % a["AlarmName"])
    report.append({
        "alarm": a["AlarmName"], "type": "metric",
        "namespace": a.get("Namespace"), "metric": a.get("MetricName"),
        "dimensions": {d["Name"]: d["Value"] for d in dims},
        "statistic": stat, "period": period,
        "evaluation_periods": a.get("EvaluationPeriods"),
        "datapoints_to_alarm": a.get("DatapointsToAlarm"),
        "threshold": threshold, "operator": a.get("ComparisonOperator"),
        "missing_data": a.get("TreatMissingData"),
        "state": a.get("StateValue"),
        "observed": observed,
        "threshold_ever_breached": breached,
    })

for c in composites:                           # a composite watches alarms, not a metric
    report.append({
        "alarm": c["AlarmName"], "type": "composite", "rule": c.get("AlarmRule"),
        "namespace": None, "metric": None, "dimensions": None, "statistic": None,
        "period": None, "evaluation_periods": None, "datapoints_to_alarm": None,
        "threshold": None, "operator": None, "missing_data": None,
        "state": c.get("StateValue"), "observed": None, "threshold_ever_breached": None,
    })

print(json.dumps(sorted(report, key=lambda r: r["alarm"]), indent=2))
'
