# USMS Observability Plan

Tenzin Namgay (02230307), DSO303 Lab 13 Exercise 4. A design for the registrar's office, written after building the Lab 13 telemetry on Floci. There are no commands here. Where a number is my own judgement, I say so.

## 1. The four complaints and the layer that answers each

**"Nobody noticed for six hours that transcripts had stopped."** This is a metrics problem. The answer is an alarm on an absence: NotifyCount below 1 per five minutes, with missing data treated as breaching. Logs cannot help, because when the pipeline stops nobody writes a line. Traces cannot help either, because no request means no trace. The dashboard was green because empty graphs look calm, and only an alarm that counts silence as a failure would have fired. I saw this in the lab: usms-notify-silence went to ALARM by itself after 15 quiet minutes.

**"We could not tell whether it was the upload, the function or the bucket."** This is a traces problem, and it is the complaint with only one right answer. A trace with one segment for the notifier, a subsegment for the S3 call and a segment for the bucket shows which hop failed or was slow, for one specific transcript. Metrics only say that something is wrong in total, and logs from three services would need joining by hand (the trace id on every log line, which the lab added, is what makes that join possible at all).

**"The audit office asked who downloaded a transcript in March, and the logs were gone."** This is a logs problem, with retention. Who did what, to which object, needs one event per access, kept long enough. Metrics throw away the who, and traces are sampled and kept only 30 days on AWS. The fix is a separate audit log group with long retention and its own readers (section 2). One thing to check: S3 object reads are only recorded if CloudTrail data events are turned on for the bucket. I would confirm that in the CloudTrail documentation and in a test before promising March to anyone.

**"Monitoring costs more than the thing being monitored."** This is a design problem across all three layers: log groups with no retention, high cardinality dimensions, and queries that scan months of data. Section 5 deals with it.

## 2. Log group taxonomy

A log group is a unit of retention and of access, not a unit of component (Lab 13 Step 6). So I group by how long to keep and who may read.

| Log group | Holds | Retention | Readers | Where the number comes from |
|---|---|---|---|---|
| /usms/central/application | application events from every tier | 30 days | platform team | Lab 13 Step 6: long enough for "what happened last month" |
| /usms/ecs/enrolment | enrolment container output | 30 days | platform team | same class of data as the central group |
| /aws/lambda/usms-* | function runtime output | 14 days | platform team | Lab 13 Step 6: debugging data nobody reads after two weeks |
| /aws/codebuild/usms-* | build logs | 14 days | developers | my judgement: a build older than two weeks is rebuilt, not debugged |
| /usms/security/access | denied requests, IAM changes | 90 days | security team | my judgement: one academic term, so a problem found at term end can still be traced |
| /usms/audit/transcript-access | one event per transcript read or download | 400 days | audit office only | the audit question is about March, asked later in the year. 400 is the first allowed value above a full year (the Step 6 list of allowed values) |

The longest is the audit group, because the question arrives months after the event and nothing else can answer it. I would check the university's records policy before going below a year. It may require more, and that would change this number. The shortest are the function and build groups: they are noisy, large, and only useful while someone is fixing the problem.

The audit group exists only for the audit question. Only the audit office role may read it, and the platform team may write to it but not read it, so engineers cannot browse who downloaded what. On real AWS I would also encrypt it with its own KMS key. That is a real CloudWatch Logs feature, but Lab 13 Section 11 lists it as absent on Floci, so I could not test it here.

## 3. Service level indicators

| SLI | Target | Alarm or graph | Why |
|---|---|---|---|
| Share of uploaded transcripts that produce a notification within 5 minutes | 99.5% per week | **alarm** (through the silence alarm and a ratio alarm) | this is what a student notices: they uploaded and heard nothing. 99.5% is my judgement for a non critical service, to be measured first (section 7) |
| Notification latency, maximum per minute | under 2 s | **alarm** (usms-transcript-lag-high, 2 of 3 minutes) | 2 s is the Lab 13 threshold. My baseline had a maximum of 3.10 s from synthetic runs, so the number needs real traffic before it is trusted |
| Transcript download success rate at the edge (non 5xx responses) | 99.9% per day | **graph only** | slow failures show up in the first SLI anyway. On its own this one would page for a single bad object |

An SLI with no alarm is not wasted. It is what someone looks at during an incident and in the weekly review, and its history is what shows whether an alarm threshold is sensible (Exercise 3 found an alarm whose metric had no data at all). Alarming on everything trains people to ignore pages.

## 4. Alarms and missing data

| Alarm | Metric and rule | Missing data | Notifies |
|---|---|---|---|
| usms-notify-silence | NotifyCount Sum < 1 for 3 of 3 five minute periods | **breaching** | through the composite |
| usms-transcript-lag-high | TranscriptLagSeconds Maximum > 2 for 2 of 3 minutes | notBreaching | through the composite |
| usms-transcript-pipeline-down | ALARM(lag) OR ALARM(silence) | not applicable (composite) | **pages** on call |
| usms-central-errors-high (new) | CentralErrorCount Sum > 5 in 5 minutes, 2 periods | notBreaching | ticket |
| usms-enrolment-queue-high (Lab 06) | EnrolmentQueueDepth Average >= 100 | missing (default) | ticket |

The six hour outage would have been caught by usms-notify-silence within 15 minutes. A threshold alarm on a value could not catch it, because when the pipeline stops there are no values: no latency, no error count, nothing to compare with a threshold. Missing data is the outage, so only an alarm that treats missing data as breaching can see it. The 15 minute window is my judgement. Transcript uploads are rare at night, so at night it may fire with nothing wrong. Before going live I would look at a week of real NotifyCount data and widen the window, or keep it during office hours only.

## 5. Where the bill goes

Order of magnitude, from the cost points in Lab 13 Section 11 (I would check every figure against the current CloudWatch and X-Ray price pages before showing it to finance):

- **Log ingestion and storage** is usually the largest part. Every GB ingested is billed, and groups with no retention keep growing forever. Step 5 found every USMS group on never expire.
- **Custom metrics** are billed per distinct metric, which means per distinct dimension combination.
- **Insights queries** are billed per GB scanned, so a dashboard that runs a month long @message query on every refresh is expensive.
- Alarms, dashboards beyond the first few and X-Ray traces are smaller, as long as sampling is on.

The two changes with the largest effect are: (1) retention on every group, which stops storage growing without limit, and (2) keeping student ids out of metric dimensions, which stops the metric count growing with enrolment.

Cardinality of every proposed dimension:

| Dimension | Distinct values | Source |
|---|---|---|
| Faculty | about 8 | Lab 13 Step 11, "about eight values". In the lab the notifier also produced "evidence" from the path transcripts/evidence/, so the code must map unknown paths to a fixed value |
| Stage | 3 to 4 (notify, viewer-request, origin, render) | the stages that exist in Labs 10 and 13 |
| Service | 1 to 3 (enrolment, results, transcripts) | the services the course built |
| Student id | not a dimension | about 30,000 values (Lab 13 Step 11). It belongs in a log field and an X-Ray annotation |

So the custom metrics stay in the tens: 5 metric names times at most about 32 combinations, which is a few hundred at the very worst.

## 6. What I would not build yet

I would not build anomaly detection alarms yet. They learn a normal band from history, and USMS has no history: my only latency data is synthetic, from one afternoon. An anomaly band trained on that would be wrong. What would change my mind is two or three months of real NotifyCount and latency data that shows a clear daily and term pattern, so that a fixed threshold either pages every night or misses daytime slowdowns.

## 7. What I would measure before committing

- A real week of NotifyCount per five minutes, to set the silence window and the night behaviour.
- The real distribution of TranscriptLagSeconds, so the 2 s threshold sits above the normal maximum rather than at a number I picked.
- The GB per day each log group ingests, so the cost estimate in section 5 has real figures.
- Whether CloudTrail data events on usms-student-data record every transcript download, before promising the audit office a yearly answer.
