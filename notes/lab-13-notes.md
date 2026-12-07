# Lab 13 Working Notes

**Path: B for Logs Insights, structural validation for X-Ray.** Floci 2.0.1 has no metric filters, no dashboards, no composite alarms, no alarm history and no X-Ray API, so I used the Known Issues substitutes for each and wrote down which values are synthetic.

## Section 2: prerequisites

- floci-storage-check.sh gave 5 [ok] lines and no PASS=16 line, the same as Labs 09 to 12.
- verify-lab-10.sh gave PASS=51 FAIL=0 before I touched the notifier.

![Prerequisites](../screenshots/lab13-prereq-checks.png)

## Steps 1 and 2: start Floci and source the env files

- Docker Desktop was not running, so I started it first. floci-up.sh said Floci is up at http://localhost:4566 and every storage check line was [ok], with FLOCI_STORAGE_MODE=hybrid.
- Step 2 sourced all 12 env files and whoami.sh showed account 000000000000.
- The verify printed usms-student-data, usms-transcript-notifier and /aws/lambda/usms-transcript-notifier. The lambda role came out as a full ARN, because lab-01.env stores USMS_ROLE_* as ARNs. Every time a role name is needed in this lab I cut it with ${USMS_ROLE_LAMBDA##*/}.

![Step 1](../screenshots/lab13-step01-floci.png)
![Step 2](../screenshots/lab13-step02-env.png)

## Step 3: directories

- mkdir made labs/lab-13-cloudwatch-xray/transcript-notifier-v2 and project/checkpoint-01, and the test printed "source tree ready". The lab folder already existed from the course template with only a .gitkeep.

![Step 3](../screenshots/lab13-step03-dirs.png)

## Step 4: support probe

- SUPPORTED: describe-log-groups, list-metrics, describe-alarms and get-function-configuration.
- UNSUPPORTED: describe-metric-filters, describe-queries, list-dashboards, get-sampling-rules and get-service-graph. The page says the metric filter line must say SUPPORTED, so I read the real errors. The logs ones are UnsupportedOperation, list-dashboards is "not supported by CloudWatch JSON" and the X-Ray ones are UnknownOperationException. This matches the Known Issues page for Lab 13, so I followed its substitutes instead of stopping.
- So Step 23 takes Path B and Steps 15 to 18 validate the segment documents instead of sending them.

![Step 4 probe](../screenshots/lab13-step04-probe.png)
![Step 4 errors](../screenshots/lab13-step04-errors.png)

## Step 5: inventory (Checkpoint 1)

- 8 log groups. Every one had retention None except /usms/ecs/enrolment, which already had 7 days from an earlier lab. storedBytes was 0 for all of them, because Floci does not count bytes.
- Alarms: usms-enrolment-queue-high in OK (the page expected INSUFFICIENT_DATA) plus the four TargetTracking alarms that Lab 06's scaling policies made.
- Namespaces USMS/Enrolment and USMS/Probe. Dashboards: the list call failed.
- Floci limitation: no AWS published metrics. Nothing in AWS/Lambda or AWS/ECS, only what the course published.

![Step 5](../screenshots/lab13-step05-inventory.png)

## Step 6: central log group and retention (Checkpoint 2)

- Git Bash rewrites any argument that starts with /, so /usms/central/application would reach aws.exe as C:/Program Files/Git/usms/... I put MSYS_NO_PATHCONV=1 in front of each aws logs call that takes a log group name. I also added tr -d '\r' before the grep, or '^0$' never matches the Windows output.
- set_retention set 30 days on /usms/central/application and /usms/ecs/enrolment and 14 days on the notifier and both edge groups. Both edge groups exist on my machine.
- The table shows no /usms/ or /aws/lambda/usms- group on None. /aws/codebuild/*, /aws/ecr/registry and /ecs/usms-enrolment are still None, but they are outside the rule.
- tag-resource worked on the log group ARN and list-tags-for-resource showed Lab 08 and Project USMS.

![Step 6 retention](../screenshots/lab13-step06-retention.png)
![Step 6 verify](../screenshots/lab13-step06-verify.png)

## Step 7: log events (Checkpoint 3)

- The page's put-log-events failed with ParamValidation: "Expected: ',', received: '"'". The shorthand reads the commas inside the JSON message as field separators. This is not a Floci problem, it would fail the same way on real AWS.
- I sent the same four messages with the same offsets as a JSON list (python wrote outputs/lab-13-step07-events.json, then --log-events file://). The timestamps are milliseconds from python3. rejectedLogEventsInfo was null.
- filter-log-events showed four rows in time order, 1796610680521 to 1796610684521, so the units were right.
- Your turn: I sent "health-check ok from usms-web-01 status 200" with a later timestamp. It came back null and filter-log-events counted 5 rows.

![Step 7 shorthand error](../screenshots/lab13-step07-shorthand-error.png)
![Step 7 events](../screenshots/lab13-step07-events.png)
![Step 7 verify](../screenshots/lab13-step07-verify.png)
![Step 7 your turn](../screenshots/lab13-step07-yourturn.png)

## Step 8: test a filter pattern

- test-metric-filter is UnsupportedOperation on this build, so the tee wrote nothing useful.
- I wrote a small local matcher, outputs/lab-13-filter-local.py, for the text dialect (all terms must appear, case sensitive, quoted phrases, ? and -). It is a stand in, not CloudWatch. USMS_NOTIFY against the four notifier lines matched only message 1, as the page expects. Its JSON output is outputs/lab-13-filter-test.json.
- Your turn: ERROR matched only message 4 of my Step 7 lines, but it also matched the false positive line with "no ERROR here". The quoted phrase "ERROR USMS_EVENT" matched message 4 and not the false positive. My note is in exercises.md.

![Step 8](../screenshots/lab13-step08-test-filter.png)
![Step 8 your turn](../screenshots/lab13-step08-yourturn.png)

## Step 9: metric filters (Checkpoint 4)

- Both put-metric-filter calls and describe-metric-filters returned UnsupportedOperation. No filter exists on this build. I wrote it in the support probe file.

![Step 9](../screenshots/lab13-step09-filters.png)

## Step 10: prove the filter (Checkpoint 5)

- The upload returned an ETag and the direct invoke returned FunctionError None. The notifier log group got two new USMS_NOTIFY lines: one for lab-13-probe-object.json, which came from the S3 notification, and one for synthetic-probe.json from the direct invoke. So S3 delivered the event this time, which it did not do in Lab 10.
- get-metric-statistics for NotifyCount printed nothing, because no filter runs.
- Fallback: I published NotifyCount=2 by hand and wrote in the support probe that it is synthetic. The table then showed Sum 2.0 and SampleCount 1.0. So I have the downstream data but no proof that a filter works.
- Your turn: a window that ended 20 minutes ago returned [], and the window with the upload returned Sum 2.0.

![Step 10 perturb](../screenshots/lab13-step10-perturb.png)
![Step 10 read back](../screenshots/lab13-step10-readback.png)
![Step 10 fallback](../screenshots/lab13-step10-fallback.png)
![Step 10 your turn](../screenshots/lab13-step10-yourturn.png)

## Step 11: custom metrics and dimensions (Checkpoint 6)

- Both shorthand calls and the file:// call printed nothing, and the template printed valid JSON. It is one of the unquoted heredocs, and its 4 Timestamp lines all hold 2026-12-07T02:34:04Z.
- list-metrics showed EdgeDenyCount {Stage}, NotifyCount (none), TranscriptLagSeconds {Stage} and TranscriptsProcessed twice with Faculty,Stage plus once with (none).
- The statistics were SampleCount 2.0, Sum 2.33, Average 1.165, Maximum 1.91, the same as the page. I had to recompute END, because the Step 10 END was before these points.
- CentralErrorCount can only come from the missing filter. I counted ERROR lines with filter-log-events --filter-pattern ERROR (1) and published that number (Known Issues substitute, synthetic). After that all five metrics existed.

![Step 11 publish](../screenshots/lab13-step11-publish.png)
![Step 11 verify](../screenshots/lab13-step11-verify.png)
![Step 11 CentralErrorCount](../screenshots/lab13-step11-central-errors.png)

## Step 12: USMSObservabilityWrite (Checkpoint 7)

- The policy is valid JSON and create-policy returned arn:aws:iam::000000000000:policy/USMSObservabilityWrite. It is attached to usms-lambda-exec-role and usms-ec2-app-role. I used the role names, not the ARNs from lab-01.env.
- The Lambda role has USMSLambdaBasic and USMSObservabilityWrite, the EC2 role has USMSStudentDataReadWrite and USMSObservabilityWrite, and the document has 3 statements.
- Floci limitation: IAM is not enforced, so I judged the policy by reading it. The log ARNs end in :* and PutMetricData has the cloudwatch:namespace condition.

![Step 12 policy](../screenshots/lab13-step12-policy.png)
![Step 12 verify](../screenshots/lab13-step12-verify.png)

## Step 13: instrument the notifier

- notifier.py is 129 lines, written with the quoted heredoc, and py_compile said syntax OK. The screenshot shows the key lines. The full heredoc is too long for one image, so its raw text is kept in outputs/lab-13-shots/.
- update-function-code gave CodeSize 2112, the waiter worked, and publish-version gave **3**, not 2. Lab 10's Your turn had already made version 2 (a copy of version 1). So live went from 1 to 3. My "version 2" from the page is 3 and my "version 3" is 4 everywhere below.
- Verify: get-function-configuration --qualifier live said $LATEST, the same Floci limitation as Lab 10 (it ignores --qualifier). LogResult was the string None, so openssl printed a few junk bytes. The payload had processed 1, a trace_id (the request id fallback, because there is no _X_AMZN_TRACE_ID) and seconds 0.6754. The USMS_SUMMARY line is in the notifier log group, so I read it there instead.
- Your turn: I moved live to 1 and invoked through the alias. ExecutedVersion was $LATEST and the payload still had trace_id. Invoking usms-transcript-notifier:1 said ExecutedVersion 1 and still returned trace_id. So Floci runs the $LATEST code for every version and cannot show the different payload. On real AWS the second call would return the Lab 10 shape. list-versions showed $LATEST, 1, 2 and 3 the whole time, and live went back to 3.

![Step 13 handler](../screenshots/lab13-step13-handler.png)
![Step 13 deploy](../screenshots/lab13-step13-deploy.png)
![Step 13 verify](../screenshots/lab13-step13-verify.png)
![Step 13 qualifier limitation](../screenshots/lab13-step13-qualifier-limit.png)
![Step 13 your turn](../screenshots/lab13-step13-yourturn.png)

## Step 14: active tracing (Checkpoint 8)

- update-function-configuration showed Tracing Active, publish-version gave 4 and live moved to 4.
- The verify said Tracing Active (from $LATEST, see above) and 1 for the policy count. list-versions-by-function shows 4 Active and 1, 2 and 3 PassThrough, so the version froze the tracing setting.
- Floci limitation: there is no X-Ray daemon, and the payload's trace_id is still the request id.

![Step 14](../screenshots/lab13-step14-tracing.png)
![Step 14 verify](../screenshots/lab13-step14-verify.png)

## Step 15: first segment

- The python made trace 1-6b161be9-4a3d9a67f9565dbe30a0a341 with segment a50ec99361e1c1d8, and appended both to outputs/lab-13-trace-ids.txt. I piped python through tr -d '\r' and opened the ids file with newline="\n", because Windows python would add \r to the template and the ids file.
- put-trace-segments returned UnknownOperationException: "Unknown operation: POST /TraceSegments". This build has no X-Ray at all.

![Step 15](../screenshots/lab13-step15-segment.png)

## Step 16: subsegments and the downstream service (Checkpoint 9)

- Both documents are valid JSON. The subsegment document reuses id a50ec99361e1c1d8 and has s3-head-object (aws, 18 ms), render-pdf (remote, 74 ms) and cloudwatch-put-metric-data (aws, 11 ms). The downstream segment 14c6889640d449ac names a50ec99361e1c1d8 as its parent_id.
- The send, get-trace-summaries and batch-get-traces all failed with UnknownOperationException.
- I ran the structural validation instead: 10 ok lines and an empty errors list, saved to outputs/lab-13-trace-summaries.json.

![Step 16 documents](../screenshots/lab13-step16-documents.png)
![Step 16 read back](../screenshots/lab13-step16-readback.png)
![Step 16 validation](../screenshots/lab13-step16-validation.png)

## Step 17: search, service graph and the emitter (Checkpoint 10)

- Both filter expressions and get-service-graph failed with UnknownOperationException, so I have no 1 then 0 and no graph.
- First run of the page's emitter: the log failed with the same shorthand error as Step 7. Worse, the metric went to **USMS/Enrolment**, because configs/lab-06.env exports USMS_METRIC_NAMESPACE=USMS/Enrolment and lab-13.env did not exist yet. That run left TranscriptsProcessed and TranscriptLagSeconds 0.51 in USMS/Enrolment, and CloudWatch metrics cannot be deleted.
- My fixes, each with a comment: unset USMS_METRIC_NAMESPACE before sourcing lab-13.env, send the log event as JSON, MSYS_NO_PATHCONV=1 on the two aws logs calls, and tr -d '\r' on the python output. I did not touch lab-06.env.
- The three runs (science 0.51, engineering 2.40, engineering 3.10) each printed log ok, metric ok USMS/Application and trace SKIPPED.
- Verify: 5 lines in the ids file (Step 15, the broken first run and the three runs), 7 USMS_EVENT events (4 from Step 7 plus 3), and the last trace id is in its log line too.

![Step 17 search](../screenshots/lab13-step17-search.png)
![Step 17 first run](../screenshots/lab13-step17-emitter-first-run.png)
![Step 17 fixes](../screenshots/lab13-step17-emitter-fix.png)
![Step 17 three runs](../screenshots/lab13-step17-emitter.png)
![Step 17 verify](../screenshots/lab13-step17-verify.png)

## Step 18: sampling rule

- get-sampling-rules and create-sampling-rule are UnknownOperationException, so the "unsupported" and "not retrievable" lines printed. templates/lab-13-sampling-rule.json is valid JSON with all 11 fields, and that document is the deliverable.
- Priority 1000 beats the Default rule at 10000. The reservoir of 2 a second means quiet hours are always traced, and FixedRate 0.10 keeps the cost flat when traffic grows.

![Step 18](../screenshots/lab13-step18-sampling.png)

## Step 19: two alarms

- Both put-metric-alarm calls printed nothing. The table showed the right metric, statistic, threshold and operator, but Missing was **None** for both.
- I looked closer. Floci stores treatMissingData correctly (its data file and the CloudWatch Query protocol both say notBreaching and breaching, plus DatapointsToAlarm 2 and 3). Only its JSON responses, which AWS CLI 2.36 uses, leave those fields out. That is a Floci limitation, and it fails two verify checks.
- Surprise: this build **does evaluate metric alarms**. The page says it does not. A minute later both alarms had moved from INSUFFICIENT_DATA to OK with evaluation reasons. At 02:41 UTC usms-transcript-lag-high went to ALARM by itself with "Threshold Crossed: 2 datapoint(s) breaching", from my emitter runs (Maximum 2.4 at 08:39 and 3.1 at 08:40 local time). It went back to OK at 02:45 once those minutes left the window.
- The 08:36 data point with 6 samples came from the instrumented notifier itself, so its boto3 put_metric_data really reached Floci.

![Step 19 alarms](../screenshots/lab13-step19-alarms.png)
![Step 19 verify](../screenshots/lab13-step19-verify.png)
![Step 19 missing data](../screenshots/lab13-step19-missing-data.png)
![Step 19 evaluated](../screenshots/lab13-step19-evaluated.png)

## Step 20: force the alarm (Checkpoint 11)

- I waited until both alarms were OK, so the forced change would be clear.
- set-alarm-state ALARM worked: State ALARM with my reason, since 08:45:30 local.
- describe-alarm-history is UnsupportedOperation. As Known Issues says, I saved describe-alarms snapshots, one JSON line each, to outputs/lab-13-alarm-history.json: OK at 02:45:28, ALARM at 02:45:35 with my reason, OK at 02:45:46 after the restore.
- set-alarm-state OK put it back.

![Step 20 force](../screenshots/lab13-step20-force.png)
![Step 20 restore](../screenshots/lab13-step20-restore.png)

## Step 21: the composite alarm

- put-composite-alarm is UnsupportedOperation, and describe-alarms --alarm-types CompositeAlarm returned null.
- Known Issues substitute: I read both child states and evaluated the OR rule myself. OK and OK gave OK. With usms-notify-silence forced to ALARM it gave ALARM, and after the restore OK again. The page's describe of the composite returned null each time.
- At 03:00 UTC usms-notify-silence went to ALARM **by itself**: "missing datapoints treated as breaching: 3 datapoint(s) breaching". Nobody had published NotifyCount for 15 minutes, which is exactly what this alarm is for. I did not force it.
- In the real system the usms-notify-count filter would publish NotifyCount each time the notifier runs. So I uploaded a real transcript, counted the new USMS_NOTIFY lines (1) and published NotifyCount=1 by hand (synthetic, written in the support probe). Floci moved the alarm to OK at 03:05:05 once that period closed.

![Step 21 composite](../screenshots/lab13-step21-composite.png)
![Step 21 local OR](../screenshots/lab13-step21-verify.png)
![Step 21 silence fired](../screenshots/lab13-step21-silence-fired.png)
![Step 21 silence OK](../screenshots/lab13-step21-silence-ok.png)

## Step 22: dashboard

- templates/lab-13-dashboard.json is valid JSON. put-dashboard, list-dashboards and get-dashboard are all UnsupportedOperation, so the page's python check got nothing to read.
- Known Issues substitute (terminal summary): I ran the same checks on the committed document. 5 widgets, types alarm, metric and text, grid width 24, no overlap.

![Step 22](../screenshots/lab13-step22-dashboard.png)
![Step 22 summary](../screenshots/lab13-step22-summary.png)

## Step 23: query the logs

- Path A: start-query returned a query id and get-query-results said Complete at once, but Floci did not run the query. It returned the 5 raw events in the window, including the health check line that the filter should drop, with only @timestamp, @message and @ptr. The page's table printed None rows.
- Path B gave the answer: science 4, engineering 3. That is 3 science lines from Step 7 plus 1 emitter run, and 1 engineering line plus 2 runs.
- The verify showed retention 30 but Bytes 0, because Floci never fills storedBytes.

![Step 23 Path A](../screenshots/lab13-step23-patha.png)
![Step 23 Path A raw](../screenshots/lab13-step23-patha-raw.png)
![Step 23 Path B](../screenshots/lab13-step23-pathb.png)

## Step 24: restart

- Before: 9 log groups with their retention, 5 metric names, the alarms and the notifier on $LATEST Active. The metric filter and dashboard sections are empty, with the Floci errors on stderr.
- floci-down.sh (compose stop) and floci-up.sh, then whoami said Floci.
- After: diff printed nothing and "CONFIGURATION IDENTICAL". Data before=1 after=1, so this build keeps metric data too. get-alias still said 4.

![Step 24 before](../screenshots/lab13-step24-pre-restart.png)
![Step 24 restart](../screenshots/lab13-step24-restart.png)
![Step 24 after](../screenshots/lab13-step24-post-restart.png)

## Step 25: configs/lab-13.env

- 28 exports, all values populated, sources cleanly, 0 \r characters. I added tr -d '\r' to each lookup and MSYS_NO_PATHCONV=1 to the log stream lookup.
- USMS_NOTIFIER_VERSION_INSTRUMENTED=3, USMS_NOTIFIER_VERSION_TRACED=4, alias 4, tracing Active, USMS_XRAY_SUPPORTED=no and USMS_INSIGHTS_SUPPORTED=no. USMS_XRAY_LAST_TRACE_ID holds the last emitter id, which was never sent to X-Ray.

![Step 25](../screenshots/lab13-step25-env.png)

## Section 8: verify and cleanup

- verify-lab-13.sh is the page's script. The first run gave PASS=29 FAIL=20.
- Fixes for my machine, each with a comment: an aws() wrapper with MSYS_NO_PATHCONV=1 and tr -d '\r', role names cut from the lab-01.env ARNs, and the outputs/.gitkeep exception that Labs 10 to 12 also needed.
- One fix is for the page itself. metric_dims used Metrics[].join(...) || `NONE`, but the || applies to the whole list, so an empty dimension set prints an empty string and never NONE. Metrics[].[join(...) || `NONE`][] applies it to each metric.
- Final run: **PASS=38 FAIL=11**. All 11 are Floci 2.0.1 limitations: 3 metric filter checks (PutMetricFilter unsupported), 2 missing data checks (stored, but not returned by the JSON API), 2 composite checks (PutCompositeAlarm unsupported) and 4 dashboard checks (dashboard API unsupported).
- scripts/cleanup/lab-13-cleanup.sh is the page's script plus the same aws() wrapper, so it works in Git Bash at the end of the course. bash -n said syntax OK. I did not run it.

![Verify first run](../screenshots/lab13-verify-first-run.png)
![Verify fixes](../screenshots/lab13-verify-fix.png)
![Verify part 1](../screenshots/lab13-verify-1.png)
![Verify part 2](../screenshots/lab13-verify-2.png)
![Cleanup script](../screenshots/lab13-cleanup-script.png)

## Section 16: checks and snapshot

- verify-lab-10 PASS=51 FAIL=0, verify-lab-13 PASS=38 FAIL=11, 28 exports, AlarmActions [] and live 4.
- floci snapshot save failed with HTTP 400 ("Snapshot API not available"), as in Lab 12. I used the filesystem fallback: floci-down.sh, tar of floci-data to ~/floci-data-lab-13.tar.gz (1001365 bytes, outside the repo), floci-up.sh. After the restart live was 4 and both alarms were OK.

![Section 16 checks](../screenshots/lab13-section16-checks.png)
![Section 16 snapshot](../screenshots/lab13-section16-snapshot.png)

## Section 14: review questions

**1. "We have logs, so we do not need metrics."**

First, a metric is cheap to read and a log is expensive. An alarm or a graph reads a few numbers per period, while answering the same question from logs means scanning every event again each time, and on real AWS an Insights query is billed per GB scanned. Second, a metric can be alarmed on directly, and it can show an absence: usms-notify-silence fired in this lab because nothing arrived. A log search finds lines that exist, but nothing is written when transcripts stop, so there is nothing to search. The colleague is right when the question is new and one off, like "what did student stu-00417 see last Tuesday". Then nobody made a metric for it, and the logs are the only place that has the detail.

**2. Metric filter or put-metric-data.**

A filter is not retroactive: it only counts events from the moment it exists. It needs no code change, so a new measurement is a new filter, and it works on code that is not mine, like the Lambda runtime's REPORT lines or a vendor's log. The cost is a billed metric and the risk that someone renames the marker string and the metric quietly drops to zero. put-metric-data is not retroactive either, needs a code change for every new measurement, and only works where I own the code, but it can send exact values and dimensions. For "how many transcript downloads happened" I would use a filter, because a download already writes a log line and a count needs nothing more. For "how long the render took" I would publish from the code, because the timing only exists inside the code, and putting it in the log just to parse it back out is fragile (Exercise 1 showed how fragile).

**3. notBreaching versus breaching.**

If usms-transcript-lag-high treated missing data as breaching, every quiet night with no uploads would page someone about slow transcripts that do not exist. If usms-notify-silence used notBreaching, it would treat the silence as fine and could never fire, because the only time it has no data is the time it is meant to catch. The incident the second catches and the first cannot is the one in Exercise 4: S3 stops invoking the notifier (for example a later lab replaces the bucket notification). No transcript is processed, so there is no latency data at all, and the lag alarm sees nothing slow. I saw this in Step 21, when the silence alarm went to ALARM on its own after 15 minutes with no NotifyCount. During that outage the dashboard would look green and calm: empty graphs, no red line crossed, and a NotifyCount single value of 0 or no data.

**4. Dimension versus annotation.**

A metric dimension is part of the metric's identity. It is built for fast aggregation and alarms over a small set of values, and every new value is a new billed metric, so the cost grows with the number of distinct values. An X-Ray annotation is indexed so I can search for single traces with a filter expression, and many distinct values are fine because they are stored per trace, not as new time series. With a dimension I ask "what is the total or maximum for this group over time", and with an annotation I ask "show me the traces where this was true". The faculty is a dimension: there are about eight values and I want a graph per faculty. The student id is an annotation: thirty thousand values would be thirty thousand metrics, but finding one student's slow trace is exactly what annotations are for. The origin's HTTP status is a dimension (or the recognised http.response.status field), because there are only a few codes and I want to alarm on 5xx counts. The renderer name is an annotation (or metadata if I never search for it), because it describes one request, and if it ever matters for alarms I would add it as a dimension then.

**5. Why tracing needed its own version.**

A published version freezes both the code and the configuration, as Lab 10 Step 11 said, and TracingConfig is configuration. Version 3 was published with PassThrough, so it stays PassThrough forever, and turning tracing on only changes $LATEST. If I had changed TracingConfig and left the alias on version 3, then $LATEST would be traced but the S3 trigger, which calls live, would keep running the untraced version 3. Nothing would show an error, and there would simply be no traces. That is why I published version 4. list-versions-by-function in Step 14 shows it: 4 is Active and 3 is still PassThrough.

**6. What forcing an alarm proves.**

Forcing the alarm proves that it exists, can be addressed by name, can hold the ALARM state with my reason, and can go back to OK. Here it also proved that my snapshot file records the change, because the history API is missing. It does not prove that the threshold, statistic or period would ever move the alarm by themselves, or that anyone gets told. On real AWS the same test would also fire the alarm actions, so I would see the SNS message, the page and the runbook link arrive, and that is the part worth testing even when I trust the threshold, because a correct threshold that notifies nobody is the same as no alarm. It is the same rule as everywhere in this course: set-alarm-state returning nothing only shows the call was accepted. The proof is reading the state back, and on this build I could also see Floci move both alarms by itself from real data, which a forced state can never show.

## Section 15: keep and clean up

- I kept the KEEP column: the central log group and all retention settings, USMSObservabilityWrite on both roles, the notifier versions 1 to 4 with live on 4 (the traced version), both alarms, the templates, usms-emit-telemetry.sh, verify-lab-13.sh, configs/lab-13.env and the outputs/lab-13-* files.
- Not kept, because Floci cannot create them: the two metric filters, the composite alarm, the dashboard and the sampling rule. Their documents are in templates/ and in this file.
- Cleaned up: nothing. The forced states from Steps 20 and 21 were restored in those steps, and the final check shows live on 4 with both alarms OK. I did not delete notifier version 1.
- usms-notify-silence will go to ALARM by itself again after 15 minutes with no NotifyCount. That is real behaviour on this build, not a forced state.
- I did not run lab-13-cleanup.sh.

![Section 15 checks](../screenshots/lab13-section15-checks.png)

## Commit

- I checked git status before staging: nothing from outputs/, no zip, no __pycache__, no dist/, and no access key id anywhere in the Lab 13 files.
- I staged only the Lab 13 files by name and left my Lab 08 and Lab 09 changes and the scratch files out. diagrams/lab13-architecture.json is only for the diagram tool, and I delete it after I export the PNG. I commit and push after reviewing the list.

![Step 26 git check](../screenshots/lab13-step26-git.png)
