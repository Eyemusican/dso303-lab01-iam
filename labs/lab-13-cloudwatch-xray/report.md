# DSO303 Practical Report

**Student Name:** Tenzin Namgay
**Student ID:** 02230307
**Module:** DSO303 : Cloud Native Infrastructure
**Practical:** Lab 13 : Centralized Logging and Monitoring with CloudWatch and X-Ray

## 1. Aim / Objective

To add logs, metrics and traces to the USMS transcript pipeline: find the monitoring the course already made, set retention on every USMS log group and add a central one, write structured log events, turn log lines into metrics, publish custom metrics with dimensions, give the roles permission to send telemetry, instrument and trace the notifier, build X-Ray segments by hand, create a threshold alarm, an absence alarm and a composite alarm, build a dashboard, and prove that all of it survives a restart.

## 2. Introduction

CloudWatch Logs stores log events in streams inside log groups, and each group has one retention setting. CloudWatch metrics are numbers identified by a namespace, a name and the full set of dimensions, so every new dimension value is a new metric. A metric filter turns matching log lines into metric data points as they arrive. An alarm watches one metric and is OK, ALARM or INSUFFICIENT_DATA, and its missing data setting decides what an empty period means. A composite alarm watches other alarms. X-Ray builds a trace from segment documents that share a trace id: one segment per service, subsegments for the work inside it, annotations that can be searched and metadata that cannot. A sampling rule decides how many requests are traced. A dashboard is a JSON document of widgets.

## 3. Use Case

- The registrar's office needs to know within minutes when transcript notifications stop, not six hours later.
- When one transcript is slow, the team must be able to see which hop was slow: the upload, the function or the bucket.
- Logs have been kept forever since Lab 04, which is the most common avoidable monitoring cost, while the audit office needs some records for longer than a few weeks.
- A future alerting lab needs named alarms and a namespace it can attach notifications to.

## 4. System Architecture / Design

![Lab 13 architecture](../../diagrams/lab13-architecture.png)

An upload to usms-student-data under transcripts/ invokes usms-transcript-notifier through the alias live, which now points at version 4 (instrumented code, Active tracing). The function writes USMS_NOTIFY and USMS_SUMMARY lines to /aws/lambda/usms-transcript-notifier and publishes TranscriptsProcessed and TranscriptLagSeconds itself, with the permissions from USMSObservabilityWrite. The emitter script writes one log line to /usms/central/application, two metric data points and one segment, all with the same trace id. Two metric filters were planned to turn USMS_NOTIFY and ERROR lines into NotifyCount and CentralErrorCount. On Floci I published those by hand. usms-transcript-lag-high and usms-notify-silence watch the metrics, usms-transcript-pipeline-down would combine them, and usms-overview shows them. On Floci 2.0.1 the filters, the composite alarm, the dashboard and X-Ray exist only as documents in templates/.

## 5. Implementation Procedure

1. I started Docker and Floci, checked storage and verify-lab-10, sourced the 12 env files and probed which observability APIs this build supports.
2. I took the telemetry inventory, created /usms/central/application and set 30 or 14 days of retention on the five USMS log groups.
3. I wrote four structured events with millisecond timestamps (as JSON, because the shorthand failed) and a fifth that no filter should match.
4. I tested the filter patterns locally, tried to create both metric filters, and after they failed published NotifyCount and CentralErrorCount by hand as marked substitutes.
5. I published the custom metrics with and without dimensions and checked the statistics: SampleCount 2, Maximum 1.91.
6. I created USMSObservabilityWrite and attached it to the Lambda and EC2 roles.
7. I deployed the instrumented notifier as version 3, ran the rollback drill, turned on Active tracing and published version 4 behind live.
8. I built the parent, subsegment and downstream segment documents, validated them structurally, fixed and ran the emitter three times, and wrote the sampling rule document.
9. I created both alarms, watched Floci evaluate them, forced one into ALARM and back, evaluated the composite rule locally and checked the dashboard document.
10. I counted events by faculty with Path B, restarted Floci and compared the state, wrote configs/lab-13.env, the verify and cleanup scripts (cleanup not run), took the snapshot and did Exercises 1 to 5.

## 6. Results and Evidence

### 6.1 CLI Output

The screenshots are images rendered from the exact terminal output of each command I ran.

The support probe and the real errors behind each UNSUPPORTED line.

![Probe](../../screenshots/lab13-step04-probe.png)
![Errors](../../screenshots/lab13-step04-errors.png)

The inventory: eight log groups, all on never expire except one, and the Lab 06 alarm.

![Inventory](../../screenshots/lab13-step05-inventory.png)

The page's shorthand failing on the JSON message, the same events sent as JSON, and five rows after my non matching line.

![Shorthand error](../../screenshots/lab13-step07-shorthand-error.png)
![Events](../../screenshots/lab13-step07-events.png)
![Five rows](../../screenshots/lab13-step07-yourturn.png)

The filter pattern tested locally, and the false positive that the plain ERROR pattern catches.

![Filter test](../../screenshots/lab13-step08-test-filter.png)
![False positive](../../screenshots/lab13-step08-yourturn.png)

The metric filters failing, the empty read back, and the synthetic NotifyCount read back.

![Filters](../../screenshots/lab13-step09-filters.png)
![Read back](../../screenshots/lab13-step10-readback.png)
![Fallback](../../screenshots/lab13-step10-fallback.png)

Custom metrics with and without dimensions, and the statistics for two observations.

![Metrics](../../screenshots/lab13-step11-verify.png)

The instrumented notifier deployed as version 3, and Floci ignoring the version during the rollback drill.

![Deploy](../../screenshots/lab13-step13-deploy.png)
![Rollback drill](../../screenshots/lab13-step13-yourturn.png)

X-Ray answering UnknownOperationException, and the ten structural checks on my documents.

![Segment](../../screenshots/lab13-step15-segment.png)
![Validation](../../screenshots/lab13-step16-validation.png)

The emitter sending to the wrong namespace on its first run, and the three runs after my fix.

![First run](../../screenshots/lab13-step17-emitter-first-run.png)
![Three runs](../../screenshots/lab13-step17-emitter.png)

Floci evaluating usms-transcript-lag-high by itself, and the forced ALARM with my snapshots.

![Evaluated](../../screenshots/lab13-step19-evaluated.png)
![Forced](../../screenshots/lab13-step20-force.png)

The composite rule evaluated locally, and the silence alarm firing on a real absence.

![Local OR](../../screenshots/lab13-step21-verify.png)
![Silence fired](../../screenshots/lab13-step21-silence-fired.png)

Insights not running the query, and Path B counting by faculty.

![Path A](../../screenshots/lab13-step23-patha-raw.png)
![Path B](../../screenshots/lab13-step23-pathb.png)

The final verify run.

![Verify part 1](../../screenshots/lab13-verify-1.png)
![Verify PASS=38 FAIL=11](../../screenshots/lab13-verify-2.png)

### 6.2 Console Verification

Floci has no web console, so I checked everything with describe, get and list calls.

Retention on every USMS log group and the tag on the central group.

![Retention](../../screenshots/lab13-step06-verify.png)

USMSObservabilityWrite on both roles, with three statements.

![Policy](../../screenshots/lab13-step12-verify.png)

The notifier versions, with 4 Active and live on 4.

![Tracing](../../screenshots/lab13-step14-verify.png)

Both alarms, and the stored missing data settings that the JSON API leaves out.

![Alarms](../../screenshots/lab13-step19-verify.png)
![Missing data](../../screenshots/lab13-step19-missing-data.png)

The dashboard document checked locally.

![Dashboard](../../screenshots/lab13-step22-summary.png)

The configuration before and after the restart.

![After restart](../../screenshots/lab13-step24-post-restart.png)

configs/lab-13.env with 28 populated values.

![lab-13.env](../../screenshots/lab13-step25-env.png)

The final state: live on 4, both alarms OK, versions kept and the bucket notification unchanged.

![Section 15](../../screenshots/lab13-section15-checks.png)

## 7. Analysis and Discussion

I achieved the objectives that Floci 2.0.1 can run, and I recorded the rest honestly. The log layer is complete: a central group, retention on every USMS group, structured events with the right timestamps, and an event count by faculty from Path B. The metric layer has all five metrics, with TranscriptsProcessed both with and without dimensions. The policy is on both roles, the notifier is instrumented and traced behind live, and both alarms are configured correctly in Floci's own store. verify-lab-13.sh ended at PASS=38 FAIL=11, and every one of the 11 failures is a feature this build does not have.

What I observed: retention, events and their order, custom metrics and their statistics, the policy, versions 3 and 4 with their tracing modes, the forced alarm change, and the configuration and data surviving a restart. The biggest surprise was that Floci evaluates metric alarms, which the page says it does not. usms-transcript-lag-high went to ALARM from two slow emitter runs, and usms-notify-silence fired after 15 minutes with no NotifyCount. That second one was the most useful thing I saw in the lab: an absence alarm doing exactly its job on real missing data. What I only recorded: the metric filters, the composite alarm, the dashboard, the sampling rule, the X-Ray traces and IAM enforcement.

Several problems came from my machine or the page, not from Floci. Git Bash rewrites /usms/... arguments, aws.exe and python add \r, the put-log-events shorthand breaks on JSON with commas, and a JMESPath in the verify script applied || to the whole list. One problem came from the course itself: lab-06.env and lab-13.env both export USMS_METRIC_NAMESPACE with different values, so the emitter's first run published into USMS/Enrolment. That data cannot be deleted, so it stays and I recorded it.

The notifier also showed the cardinality problem from Step 11 in real life: because the probe objects live under transcripts/evidence/, it published a Faculty dimension with the value "evidence", which is not a faculty at all.

## 8. Reflection

**What did I learn?** I learned that logs, metrics and traces answer different questions, that a missing data setting is a real design decision, and that an absence can only be caught by an alarm that treats it as breaching. I also learned what a metric's identity is (namespace, name and the exact dimension set), why a version freezes the tracing setting, and how a trace id joins a log line to a trace.

**What challenges did I face?** Most of the observability APIs were missing on this build, so I had to find a substitute for each one without passing off synthetic data as real. Debugging the None in describe-alarms took a while, until I saw that Floci stores the field and only drops it from one protocol.

**How would I apply this in the real world?** For USMS I would set retention on every log group on day one, keep student ids out of metric dimensions, alarm on the absence of notifications, page only on the composite alarm, and keep the dashboard and alarm definitions in version control like the templates in this lab.

**What would I like to explore next?** Real X-Ray traces from an instrumented SDK on real AWS, and the alerting lab that attaches SNS actions to these alarms.

## 9. Conclusion

The objectives of this lab were achieved as far as Floci 2.0.1 allows. I built the log and metric layers and saw them work, deployed and traced the notifier behind its alias, proved both alarms with a forced change and with Floci's own evaluation, and wrote every document for the parts Floci cannot run. The synthetic values are written down as synthetic.

I now think of monitoring as three separate tools with three costs, and of silence as a signal that has to be designed for. That matters for USMS, because the worst transcript outage is the one where nothing at all happens.

## 10. Appendix

- Exercises: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-13-notes.md](../../notes/lab-13-notes.md)
- Observability plan: [../../notes/lab-13-observability-plan.md](../../notes/lab-13-observability-plan.md)
- Handler: [transcript-notifier-v2/notifier.py](transcript-notifier-v2/notifier.py)
- Policy: [../../policies/usms-observability-write-policy.json](../../policies/usms-observability-write-policy.json)
- Templates: [../../templates/](../../templates/) (lab-13-*)
- Config: [../../configs/lab-13.env](../../configs/lab-13.env)
- Scripts: [../../scripts/utilities/usms-emit-telemetry.sh](../../scripts/utilities/usms-emit-telemetry.sh), [../../scripts/utilities/usms-threshold-report.sh](../../scripts/utilities/usms-threshold-report.sh), [../../scripts/utilities/verify-lab-13.sh](../../scripts/utilities/verify-lab-13.sh), [generate-dashboard.sh](generate-dashboard.sh), [../../scripts/cleanup/lab-13-cleanup.sh](../../scripts/cleanup/lab-13-cleanup.sh)
