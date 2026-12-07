# Lab 13: Centralized Logging and Monitoring with CloudWatch and X-Ray

Tenzin Namgay (02230307), DSO303

## Where to find everything

- Report: [report.md](report.md)
- Exercises 1 to 5: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-13-notes.md](../../notes/lab-13-notes.md)
- Observability plan (Exercise 4): [../../notes/lab-13-observability-plan.md](../../notes/lab-13-observability-plan.md)
- Screenshots: [../../screenshots/](../../screenshots/) (all files start with lab13-)
- Architecture diagram: [../../diagrams/lab13-architecture.png](../../diagrams/lab13-architecture.png)

## Result

I added the three telemetry layers to the transcript pipeline: a retained central log group, custom metrics with alarms, and X-Ray segment documents. I also wrote down which parts Floci 2.0.1 could really run and which were only recorded.

- Logs: /usms/central/application with 30 days, 30 days on /usms/ecs/enrolment and 14 days on the three /aws/lambda/usms-* groups. No USMS group is left on never expire. Five events in the central group with millisecond timestamps, plus the emitter's lines.
- Metrics: all five metrics in USMS/Application, and TranscriptsProcessed both with and without dimensions. NotifyCount and CentralErrorCount were published by hand because Floci has no metric filters, and they are marked synthetic.
- IAM: USMSObservabilityWrite with 3 statements, attached to usms-lambda-exec-role and usms-ec2-app-role.
- Notifier: version 3 is instrumented, version 4 is traced (Active), and live points at 4. My numbers are one higher than the page because Lab 10 had already made version 2. Versions 1 to 4 are all kept.
- Alarms: usms-transcript-lag-high (Maximum, notBreaching) and usms-notify-silence (breaching). Floci evaluated both by itself: lag-high fired from my 2.4 s and 3.1 s runs, and silence fired after 15 quiet minutes. I also proved a forced ALARM and the restore. Both are OK now.
- Composite, dashboard and sampling rule: the documents are written and checked, but Floci has no API for them. The OR rule was evaluated locally.
- verify-lab-13.sh: PASS=38 FAIL=11. All 11 are Floci limitations (see below). verify-lab-10.sh is still PASS=51 FAIL=0.
- I wrote the cleanup script but did not run it. The Section 13.1 assessment is done in class and is not part of this folder.

## Files in this lab

- [transcript-notifier-v2/notifier.py](transcript-notifier-v2/notifier.py) (the instrumented handler, versions 3 and 4)
- [generate-dashboard.sh](generate-dashboard.sh) (Exercise 2)
- [../../policies/usms-observability-write-policy.json](../../policies/usms-observability-write-policy.json)
- [../../templates/lab-13-metric-data.json](../../templates/lab-13-metric-data.json)
- [../../templates/lab-13-segment-parent.json](../../templates/lab-13-segment-parent.json), [../../templates/lab-13-segment-subsegments.json](../../templates/lab-13-segment-subsegments.json), [../../templates/lab-13-segment-downstream.json](../../templates/lab-13-segment-downstream.json)
- [../../templates/lab-13-sampling-rule.json](../../templates/lab-13-sampling-rule.json)
- [../../templates/lab-13-dashboard.json](../../templates/lab-13-dashboard.json) (six widgets, generated in Exercise 2)
- [../../configs/lab-13.env](../../configs/lab-13.env) (28 exports, no secrets)
- [../../scripts/utilities/usms-emit-telemetry.sh](../../scripts/utilities/usms-emit-telemetry.sh)
- [../../scripts/utilities/usms-threshold-report.sh](../../scripts/utilities/usms-threshold-report.sh) (Exercise 3)
- [../../scripts/utilities/verify-lab-13.sh](../../scripts/utilities/verify-lab-13.sh)
- [../../scripts/cleanup/lab-13-cleanup.sh](../../scripts/cleanup/lab-13-cleanup.sh) (written, not run)
- project/checkpoint-01/ was created in Step 3 and is still empty. The project appendix is a separate individual submission.

## Floci support path

The Step 4 probe found logs, metrics, alarms and Lambda working, and metric filters, Insights, dashboards and X-Ray missing. This matches the Known Issues page for Lab 13, so I used its substitute for each feature and recorded every synthetic value in outputs/lab-13-support-probe.txt.

What did not work and what I did instead:

- PutMetricFilter, TestMetricFilter and DescribeMetricFilters are UnsupportedOperation. I tested patterns with a small local matcher and published NotifyCount, CentralErrorCount and TranscriptSecondsFromLogs by hand from the real log lines. This is 3 verify failures.
- describe-alarms through the JSON API leaves out TreatMissingData and DatapointsToAlarm, even though Floci stores them (the Query API returns notBreaching and breaching). This is 2 verify failures.
- PutCompositeAlarm is unsupported, so I evaluated the OR rule from the two child states. 2 verify failures.
- The dashboard API is unsupported. I checked the document locally: 6 widgets, width 24, no overlap. 4 verify failures.
- describe-alarm-history is unsupported, so I saved describe-alarms snapshots, as Known Issues says.
- X-Ray answers UnknownOperationException for every call. The segment documents passed all 10 structural checks, and the sampling rule document has all 11 fields.
- start-query answers but does not run the query (it returns the raw events), so Path B gave the faculty counts.
- --qualifier is ignored on get-function-configuration and invoke, and every version runs the $LATEST code, so the Step 13 rollback could not show the old payload.
- On my machine, Git Bash rewrites /usms/... arguments and aws.exe adds \r. I put MSYS_NO_PATHCONV=1 in front of single aws logs commands and added tr -d '\r', and the scripts use a small aws() wrapper for the same thing.
- The page's put-log-events shorthand breaks on the commas in the JSON messages, so I sent the events as JSON. This is not a Floci problem.
- configs/lab-06.env also exports USMS_METRIC_NAMESPACE (USMS/Enrolment), so the emitter's first run published into the wrong namespace. The emitter now unsets it before reading lab-13.env.
- floci snapshot save returned HTTP 400, so I used the tar fallback.
- The screenshots in this lab are images rendered from the exact terminal output of each command I ran; the raw text is kept in outputs/lab-13-shots/.
