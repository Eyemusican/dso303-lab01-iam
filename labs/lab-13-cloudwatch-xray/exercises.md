# Lab 13 Exercises

Tenzin Namgay, DSO303. Done on Floci 2.0.1 in Git Bash. Floci limitations are written where they happened.

## Exercise 1: extract a value instead of counting events

**Task:** add a third metric filter, usms-transcript-seconds, on /usms/central/application that publishes TranscriptSecondsFromLogs from the seconds value in the USMS_EVENT lines, test it first, and leave usms-central-errors alone.

**What I did:**

- The USMS_EVENT prefix means the message is not pure JSON, so { $.seconds } cannot work. I chose the text dialect's positional extraction and changed what the emitter writes: it now repeats the seconds as a bare third token, so a line looks like `USMS_EVENT {...,"seconds":0.77,...} 0.77`. The pattern is `[marker="USMS_EVENT", payload, seconds]` with metricValue `$seconds`.
- test-metric-filter is UnsupportedOperation on Floci, so I tested the same rule locally (split on spaces, exactly 3 fields, field 1 is USMS_EVENT). A new emitter line matched with $seconds=0.77. The old line without the token, the ERROR line (4 fields) and the health check line (6 fields) did not match.
- put-metric-filter for usms-transcript-seconds also returned UnsupportedOperation. I did not touch usms-central-errors (it could not be created anyway).
- Substitute from Known Issues: I ran the emitter with science 0.77 and engineering 1.33, read the new lines from the log group, extracted field 3 and published each value as TranscriptSecondsFromLogs. get-metric-statistics then showed SampleCount 2, Minimum 0.77, Maximum 1.33 and Sum 2.1, the exact values I typed. The extraction route is synthetic, but the values are real.

What it cost: the value is now written twice in every line, and the pattern only works while the JSON has no spaces. A message with a space inside, like the Step 7 "render timeout" reason, changes the field count and silently stops matching. Step 23's Path B still works, because it reads the JSON object and ignores the trailing number.

TranscriptSecondsFromLogs and TranscriptLagSeconds measure the same thing by two routes: one parses what the code wrote in a log, the other is a number the code sends straight to CloudWatch. I would keep TranscriptLagSeconds. It has the Stage dimension the alarm needs, it does not depend on log format, and the notifier already publishes it itself (Step 19 showed its data point). The log route is the one I would use only for code I cannot change.

![Ex1 test](../../screenshots/lab13-ex1-test.png)
![Ex1 filter](../../screenshots/lab13-ex1-filter.png)
![Ex1 result](../../screenshots/lab13-ex1-result.png)

## Exercise 2: make the dashboard portable and add a widget

**Task:** generate templates/lab-13-dashboard.json from USMS_ACCOUNT_ID and AWS_REGION_COURSE, add a sixth widget with CentralErrorCount over three hours and a threshold line, put it again, and update verify-lab-13.sh.

**What I did:**

- I wrote labs/lab-13-cloudwatch-xray/generate-dashboard.sh. It sources course.env and lab-01.env, stops with a message if either value is missing, and writes the document with an unquoted heredoc, so the file holds values and the script holds no account id. grep found 0 literal account ids in the generator, and the three alarm ARNs in the output were built from the variables.
- Widget 6 sits at x 0, y 12, width 24, height 6, with "start": "-PT3H", Sum over 300 seconds and a horizontal line at 5. There is no alarm on CentralErrorCount, so 5 errors in 5 minutes is my own proposal, chosen by judgement, and the label says so.
- put-dashboard is UnsupportedOperation, so I could not get DashboardValidationMessages back. The local checks on the generated file said 6 widgets, grid width 24 and no overlap.
- I changed the verify check to "dashboard has 6 widgets" with a comment. The run stayed at PASS=38 FAIL=11, the same four dashboard checks failing only because Floci has no dashboard API.

A hard coded count is useful because it catches a widget that was lost by a put-dashboard that replaced the whole body. It is annoying because every planned change breaks the check until someone edits the script. Counting the widgets in the committed template and comparing that with the deployed body would catch the same mistake without the edit.

![Ex2 generate](../../screenshots/lab13-ex2-generate.png)
![Ex2 verify](../../screenshots/lab13-ex2-verify.png)

## Exercise 3: are these thresholds defensible?

**Task:** write scripts/utilities/usms-threshold-report.sh that prints one JSON document for every usms- alarm with its configuration, the observed min, avg, max and samples over 24 hours, and threshold_ever_breached.

**What I did:**

- The script finds the repository from ${BASH_SOURCE[0]}, sources course.env and runs python3. Python calls aws.exe directly, so Git Bash path rewriting never touches the arguments. It asks describe-alarms with --alarm-name-prefix usms- and both alarm types, so no alarm or metric name is hard coded. For each metric alarm it calls get-metric-statistics with the alarm's own namespace, metric, period, statistic and exact dimension set. Diagnostics go to stderr.
- A composite alarm gets type composite and nulls for every metric field. I could not run that branch, because Floci cannot create a composite alarm. describe-alarms returned 0 composite alarms, and the script says so on stderr.
- I ran it from /tmp. stdout was valid JSON with 3 objects, and stderr had the two diagnostic lines.

Results:

| Alarm | Metric | Rule | Observed in 24 h | Ever breached |
|---|---|---|---|---|
| usms-enrolment-queue-high | EnrolmentQueueDepth, Average | >= 100 | no data, 0 samples | false |
| usms-notify-silence | NotifyCount, Sum | < 1 | min 1.0, max 2.0, 2 samples | false |
| usms-transcript-lag-high | TranscriptLagSeconds, Maximum | > 2 | min 0.026, avg 0.93, max 3.1, 14 samples | true |

The finding: usms-enrolment-queue-high has no data at all in 24 hours, so its threshold of 100 has never been tested by anything. usms-notify-silence shows false even though it really fired in Step 21. It fired on missing data, and the data points it did get were all 1 or more. So for an absence alarm, "never breached" in the data says nothing. missing_data and datapoints_to_alarm come back null because Floci's JSON API leaves them out (Step 19), not because they are unset.

![Ex3 report](../../screenshots/lab13-ex3-report.png)

## Exercise 4: design the USMS observability plan

**Task:** a two to three page design document for the registrar's four complaints, with no commands.

**What I did:** I wrote [../../notes/lab-13-observability-plan.md](../../notes/lab-13-observability-plan.md). It maps each complaint to a layer, proposes six log groups with retention (the audit group at 400 days with its own readers), defines three SLIs, lists every alarm with its missing data policy, estimates the bill and names what I would not build yet. Every number says where it came from, and the ones that are my own judgement say so.

## Exercise 5: leave an alarm the next alerting lab can attach to

**Task:** write the alarm action draft with placeholder SNS ARNs, validate it without applying it, run the emitter at least five times, save a latency baseline and generate a readiness report.

**What I did:**

- python3 wrote outputs/lab-13-alarm-actions-draft.json from $USMS_ACCOUNT_ID and $AWS_REGION_COURSE. The composite pages (arn:aws:sns:us-east-1:000000000000:usms-oncall-page) and the two children open tickets (usms-platform-tickets), because the composite is the one alarm that notifies.
- Validation was one describe-alarms call for all three names. All 4 ARNs matched the six field pattern. usms-transcript-lag-high and usms-notify-silence exist. usms-transcript-pipeline-down does not, because PutCompositeAlarm is unsupported. The script printed "MISMATCH: alarm not found on this build" and I left it that way.
- I did not apply it. AlarmActions and OKActions are 0 on both alarms, and the page's check returned [].
- Five emitter runs: science 0.38, engineering 1.12, arts 0.64, science 2.05, engineering 0.91. outputs/lab-13-latency-baseline.json holds the real statistics for the session: 11 samples with max 3.10 in the first hour and 8 samples with max 2.05 in the second.
- outputs/lab-13-alerting-readiness.txt is made by one { ...; } | tee block, so I can run it again. It has the alarm names with their missing data policy (the CLI says None, the stored value from the Query API says notBreaching and breaching), the composite rule, the namespace and metric names, live 4 with Active tracing, xray no and insights no, the validation result, and the observed maximum of 3.10 s over 19 samples.
- git check-ignore -v shows .gitignore:1:outputs/* for the readiness file, the draft and the baseline. verify-lab-13.sh still reports PASS=38 FAIL=11, the same Floci limitations.

![Ex5 draft](../../screenshots/lab13-ex5-draft.png)
![Ex5 baseline](../../screenshots/lab13-ex5-baseline.png)
![Ex5 readiness](../../screenshots/lab13-ex5-readiness.png)

## Your turn notes from the steps

**Step 8, the false positive.** The plain pattern ERROR matched the Step 7 failure line and also `USMS_EVENT {"event":"transcript.processed","reason":"no ERROR here"}`, because the word ERROR appears in the reason text. The phrase "ERROR USMS_EVENT" only matches lines that start the event with ERROR, and it did not match the false positive. I would not accept the plain ERROR pattern in production, because any user text or error message that contains the word would raise CentralErrorCount. I would use the phrase, or better, a level field in the JSON. I tested this with my local matcher, because test-metric-filter is unsupported here.

**Step 10, empty versus zeroes.** An empty Datapoints list means nothing was published for that window at all, while a list full of zeroes means a filter was running and its defaultValue of 0 filled the quiet periods. My build only ever produced empty lists before the upload, because no filter exists here, and the one value after the upload was my synthetic NotifyCount.

**Step 13, rollback time.** A rollback of this deployment is one update-alias call, so it takes about a second and reaches the S3 trigger at once. The Lambda@Edge rollback in Lab 10 Step 11 needed a CloudFront distribution update that has to spread to every edge location, which takes minutes. On Floci I could not see the payload change, because invoking version 1 still ran the $LATEST code.
