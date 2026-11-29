# Lab 10 Working Notes

**Path: A** (CloudFront SUPPORTED). Floci stored the distribution but dropped both associations, so I also ran the Path B validation.

## Steps 1 and 2: environment and env files

- floci-up.sh started Floci in hybrid mode. My floci-storage-check.sh has no PASS=16 summary line, so I counted its lines: 5 [ok] and 0 [FAIL], the same as Lab 09.
- All nine env files were sourced (lab-01 to lab-09) and none was absent. whoami.sh showed arn:aws:iam::000000000000:root, so I am on Floci, not real AWS.
- USMS_BUCKET_NAME is usms-student-data and USMS_ACCOUNT_ID is 000000000000. USMS_ROLE_LAMBDA came out as the full ARN, because my lab-01.env stores roles as ARNs. Lab 10 uses it as a role name (--role-name), so I cut it down to usms-lambda-exec-role in this terminal with ${USMS_ROLE_LAMBDA##*/}, as in Lab 09, and left lab-01.env unchanged.

![Steps 1 and 2](../screenshots/lab10-step02-env.png)

## Steps 3 and 4: directories and support probe

- Step 3 made one folder per function under labs/lab-10-lambda-edge/ (edge-viewer-request, edge-origin-response, transcript-notifier), because each deployment archive is built from its own folder.
- Step 4 (outputs/lab-10-support-probe.txt): lambda list-functions, lambda list-layers, s3api list-buckets, logs describe-log-groups, cloudfront list-distributions and iam get-role were all SUPPORTED. The iam probe only worked because I had cut USMS_ROLE_LAMBDA down to the role name.
- CloudFront is SUPPORTED on my build, so I take Path A in Step 15: create the distribution and read the associations back from the API. Floci still does not run Lambda@Edge at real edge locations, so Step 16's simulator is what proves the two functions work together.

![Step 4 probe](../screenshots/lab10-step04-probe.png)

## Step 5: the origin bucket

- create-bucket made usms-student-data (Location /usms-student-data) with no LocationConstraint, because us-east-1 is the one region where it must be left out. head-bucket returned exit 0 for the first time in the course; in Lab 09 it was 404.
- Tags read back: Project=USMS, Tier=data, Lab=06 (the doc's own values).
- USMSStudentDataReadWrite names arn:aws:s3:::usms-student-data and arn:aws:s3:::usms-student-data/*, and its Deny on s3:DeleteBucket names the bucket again, so three ARNs. They now match a real bucket, so every role carrying that policy (usms-ec2-app-role, usms-ecs-task-role, usms-eks-node-role) has real permissions on a real resource. The policy was already correct, the bucket just did not exist before.
- Floci still does not evaluate IAM, so even a caller with no permissions could read the bucket here. What changed is IAM's data, not Floci's enforcement.

![Step 5 bucket](../screenshots/lab10-step05-bucket.png)

## Step 6: the execution role gets the edge principal

- Before: usms-lambda-exec-role (created 2026-08-21, MaxSession 3600) trusted only lambda.amazonaws.com and carried one policy, USMSLambdaBasic (logs and s3:GetObject), which is the whole budget for all three functions.
- policies/trust-lambda-edge.json lists lambda.amazonaws.com and edgelambda.amazonaws.com. CloudFront uses edgelambda to replicate and run the function at the edge, and leaving it out is the most common Lambda@Edge setup error. I used a quoted heredoc because it is a policy document and nothing should be expanded.
- update-assume-role-policy replaces the whole trust document, so both principals had to be listed; naming only edgelambda would have removed lambda and broken the role. Verify: 2 principals, and edgelambda.amazonaws.com is one of them.
- This replaced the scoped trust I gave this role in Lab 09 Exercise 2. I saved that version first to outputs/lab-10-lambda-trust-before.json as the undo. The Lab 09 IAM audit would now flag this role as HIGH again; verify-lab-09.sh does not check this role, so its score does not change. I followed the Lab 10 document because it is this lab's instruction.
- Floci stores trust policies but does not evaluate them. Real AWS refuses create-function if lambda.amazonaws.com cannot assume the role, and refuses the CloudFront association if edgelambda.amazonaws.com is missing.

![Step 6 trust](../screenshots/lab10-step06-trust.png)

## Step 7: the viewer-request handler

- labs/lab-10-lambda-edge/edge-viewer-request/index.mjs runs on every request before the edge cache. It lowercases the URI so one object has one cache entry, returns a 403 itself when the x-usms-student header is missing (so the origin is never contacted), and otherwise stamps the request with x-usms-edge viewer-request-allow;student=<id>.
- A CloudFront header is an array of {key, value} objects, so the code reads headers['x-usms-student'][0].value, not .value.
- I used a quoted heredoc because the code contains ${studentId.toLowerCase()} inside a template literal; an unquoted heredoc would have turned it into an empty string. node --check said syntax OK, the file has 55 lines, studentId appears 3 times, and line 51 still has ${studentId.toLowerCase()} intact.

![Step 7 handler](../screenshots/lab10-step07-handler.png)

## Step 8: package and create the viewer-request function

- I zipped index.mjs from inside its own folder with python3 -m zipfile, so the archive has one entry named index.mjs with no folder in front; zipping from the repo root would make Lambda report Cannot find module. The zip went to outputs/, which git ignores, because it is rebuilt from committed source. COURSE_ROOT was not set in my terminal, so I set it to /c/Users/Tenzin/aws-floci-course first.
- create-function made usms-edge-viewer-request with nodejs20.x, handler index.handler, role usms-lambda-exec-role, and the limits for a viewer trigger: 128 MB and 5 seconds. A viewer trigger function with more memory is not slow, it is rejected at association time. fileb:// reads the zip as binary; file:// would corrupt it.
- Readback: State Active, Version $LATEST. $LATEST is the mutable pointer the edge refuses (Step 11).

![Step 8 function](../screenshots/lab10-step08-function.png)

## Step 9: invoke the function with a real CloudFront event

- I wrote templates/lab-10-viewer-request-event.json, the event CloudFront would send at viewer request. The URI is upper case on purpose, the X-USMS-Student header is present, and 203.0.113.178 is a documentation address (RFC 5737).
- Floci limitation: my first invoke failed with Read timeout on endpoint URL, because Floci runs each function inside a Docker runtime image and public.ecr.aws/lambda/nodejs:20 was not on my machine. I pulled it with docker pull public.ecr.aws/lambda/nodejs:20 and added --cli-read-timeout 300 so the CLI waits for the cold start. Nothing else in the command changed.
- Allow path: StatusCode 200, FunctionError None, ExecutedVersion $LATEST. The uri came back lower case (/transcripts/2026/stu-00417.json) and a new x-usms-edge header read viewer-request-allow;student=stu-00417. The student id is filled in, so the quoted heredoc in Step 7 kept the template literal intact. The verify script printed viewer-request allow path: correct.
- StatusCode 200 only means Lambda ran my code. FunctionError would say Unhandled if the code threw.
- Your turn, deny path: I made templates/lab-10-viewer-request-denied.json with the X-USMS-Student header removed and requestId lab06-deny-0001. The invoke still gave 200 and Error None, because the function did not fail, it made a decision. The result is a response object: status 403, statusDescription Forbidden, x-usms-edge viewer-request-deny, and a JSON body saying transcript access requires an authenticated session. There is no uri key, so the request never reaches the origin.

![Step 9 allow invoke](../screenshots/lab10-step09-invoke-allow.png)
![Step 9 allow verify](../screenshots/lab10-step09-verify-allow.png)
![Step 9 deny event](../screenshots/lab10-step09-deny-event.png)
![Step 9 deny invoke](../screenshots/lab10-step09-invoke-deny.png)

## Step 10: read the function's logs

- --log-type Tail should return the last 4 KB of one synchronous invoke's log, base64 encoded in LogResult, and openssl base64 -d -A decodes it. CloudWatch Logs group /aws/lambda/<function-name> is the durable record.
- Floci limitation: on my build LogResult came back as None, so the decode printed a few junk characters (that is just the word None decoded as base64). describe-log-groups for /aws/lambda/usms-edge-viewer-request returned no group either.
- As the lab says, I recorded this in outputs/lab-10-support-probe.txt and used the returned payloads from Step 9 as my evidence that the function ran. On real AWS, a synchronous --log-type Tail invoke always carries LogResult with START, END and REPORT lines, and the group and stream are always created.
- This matters for Step 21, which depends on logs, so I will need the Section 10 fallback there.

![Step 10 logs limitation](../screenshots/lab10-step10-logs-limitation.png)

## Step 11: publish a version

- $LATEST is mutable, so CloudFront will not take it. An alias is refused too, because an alias is built to be moved. Only a numbered version is accepted, because it freezes the code and the configuration forever. CloudFront copies the function to many edge locations over a few minutes, and if the ARN could move during that, different locations could run different code.
- My terminal was new, so VIEWER_FN_ARN from Step 8 was gone. I read it back with get-function before running the lab's publish-version command.
- publish-version gave version 1, and the qualified ARN is arn:aws:lambda:us-east-1:000000000000:function:usms-edge-viewer-request:1.
- list-versions-by-function showed two rows, $LATEST and 1, both with CodeSize 1111, because version 1 is a snapshot of $LATEST.
- Floci limitation: Floci does not refuse a CloudFront association that points at $LATEST or an alias. Real AWS rejects it with InvalidLambdaFunctionAssociation. So I checked the rule myself with grep -qE ':[0-9]+$', and it printed that the ARN is version qualified.

![Step 11 publish](../screenshots/lab10-step11-publish.png)
![Step 11 verify](../screenshots/lab10-step11-verify.png)

## Step 12: the origin-response function

- A file served straight from a bucket has no Strict-Transport-Security, X-Content-Type-Options or cache policy of my own. I add them at origin-response, which runs after the origin replies and before CloudFront caches the object. The headers get stored with the object, so the function only runs on a cache miss. At viewer-response it would run on every request, cache hits too, for the same result.
- The handler sets four security headers (HSTS, nosniff, X-Frame-Options DENY, Referrer-Policy) and overwrites them every time, so whoever uploads an object cannot pick the frame policy for the whole distribution. Paths under /transcripts/ get Cache-Control public, max-age=300, s-maxage=3600: short at the viewer and long at the edge. Browsers check again after five minutes, but the edge can keep its copy for up to an hour, so a correction only reaches viewers in five minutes if I also invalidate it (Exercise 4 design, Option B).
- It also writes x-usms-edge-chain, which shows whether the viewer-request function ran first. Step 16 reads this. The heredoc was quoted again so ${upstream[0].value} stayed intact (line 45). node --check said syntax OK.
- I zipped index.mjs from inside its folder and created usms-edge-origin-response with the same role. I kept 128 MB and 5 seconds even though origin triggers allow 10,240 MB and 30 seconds, because the size should fit the work, not the limit. Readback: Active, index.handler, 128, 5, nodejs20.x.

![Step 12 handler](../screenshots/lab10-step12-handler.png)
![Step 12 function](../screenshots/lab10-step12-function.png)

## Step 13: invoke the origin-response function and publish it

- The origin-response event has a response object as well as the request, because by this point S3 has already answered. The request already carries the x-usms-edge header stamped by the viewer-request function. That is how edge functions pass information to each other: through the request itself. The ETag has escaped quotes because HTTP ETags are quoted, and json.tool said valid JSON.
- I added --cli-read-timeout 300 to the invoke for the cold start, same as Step 9. To fit one screenshot, I printed one line per header from the saved file instead of the full json.tool output. The content is the same.
- Result: Error None, Status 200, status 200 OK, and nine headers. The three from S3 (content-type, etag, server) survived, so the function adds to the response instead of replacing it. The four security headers were added, cache-control was public, max-age=300, s-maxage=3600, and x-usms-edge-chain read viewer-request-allow;student=stu-00417;origin-response. That is the first proof the two functions work together.
- I published version 1, so the qualified ARN is arn:aws:lambda:us-east-1:000000000000:function:usms-edge-origin-response:1. The verify script printed origin-response: 4 security headers + cache-control + chain marker.

![Step 13 invoke](../screenshots/lab10-step13-invoke.png)
![Step 13 publish](../screenshots/lab10-step13-publish.png)
![Step 13 verify](../screenshots/lab10-step13-verify.png)

## Step 14: check both functions against the Lambda@Edge restrictions

- Lambda@Edge has rules a regional Lambda does not have: the function must be in us-east-1, the runtime must be Node.js or Python, and it can have no environment variables, no VPC, no layers, no DLQ, no reserved concurrency and no function URL. It must also be referenced by a published version. Because env variables are not allowed, constants live in the code, which is why Steps 7 and 12 declare them at the top of the file.
- I made the mistake on purpose: I set USMS_STAGE=lab06 and USMS_AUTH_HEADER=x-usms-student on usms-edge-viewer-request, and the call succeeded. It succeeds on real AWS too, because env variables are a legal Lambda feature. CloudFront only rejects them later, when the function is associated (InvalidLambdaFunctionAssociation: The function cannot have environment variables). That is a different API call about a different resource, so the lab checks statically.
- I cleared them with --environment 'Variables={}', since there is no --no-environment flag. Then edge_eligibility checked six things on each function: no env variables, memory within the cap, timeout of 5 s or less, Node or Python runtime, no VPC, and at least one published version. Both functions got six ok lines each, saved with tee in outputs/lab-10-function-inventory.json.
- \$LATEST is escaped inside the double quoted --query, or the shell would expand it to nothing and the count would be off by one without any error.
- Verify: grep -c found 0 NO lines and printed 0 failures, both functions are edge eligible.

![Step 14 mistake](../screenshots/lab10-step14-mistake.png)
![Step 14 eligibility](../screenshots/lab10-step14-eligibility.png)
![Step 14 verify](../screenshots/lab10-step14-verify.png)

## Step 15: associate both functions with a CloudFront distribution

- The config has one origin (the usms-student-data bucket), a default cache behaviour (redirect to HTTPS, GET and HEAD only, TTL 0/300/3600) and two LambdaFunctionAssociations: viewer-request to usms-edge-viewer-request:1 and origin-response to usms-edge-origin-response:1. The cache key is the URI plus one header, x-usms-student, with no cookies and no query string, because every extra key part multiplies the stored copies of each object.
- This heredoc was unquoted on purpose, so $(date +%s) and both version ARNs were filled in. Both ARNs ended in :1. CallerReference is CloudFront's idempotency token. IncludeBody is only allowed on a request trigger, so the origin-response association does not have it.
- My Step 4 probe said CloudFront was SUPPORTED, so I took Path A. create-distribution made ETM8YVM6GBCVYQ with domain ETM8YVM6GBCVYQ.cloudfront.net, Enabled True, Status Deployed. Real AWS gives a lower case domain like d111abcdef8.cloudfront.net.
- Floci limitation: the association readback was empty. I sent Quantity 2 but the create reply and get-distribution both showed LambdaFunctionAssociations Quantity 0, so Floci kept the distribution record and dropped both functions without an error. Real AWS checks each association (region, version qualified ARN, no env variables, caps), keeps them, and copies the functions to every edge location.
- Because of that, I also ran the Path B structural validation on my config as evidence. It printed 11 ok checks and an empty errors list. I wrote it to outputs/lab-10-distribution-validation.json instead of outputs/lab-10-distribution.json, so it would not overwrite the Path A create reply.

![Step 15 config](../screenshots/lab10-step15-config.png)
![Step 15 create](../screenshots/lab10-step15-create.png)
![Step 15 verify](../screenshots/lab10-step15-verify.png)
![Step 15 associations dropped](../screenshots/lab10-step15-associations-dropped.png)
![Step 15 Path B validation](../screenshots/lab10-step15-pathb-validation.png)

## Step 16: run the edge chain end to end without CloudFront

- Floci has no request path (Step 15 showed it even drops the associations), so I wrote scripts/utilities/usms-edge-simulate.sh to build one. It calls the viewer-request function, checks if the result has a status key (a response means deny, so it stops), otherwise builds what the bucket would return and calls the origin-response function. It writes the trace to outputs/lab-10-edge-trace.json.
- The outer heredoc and the inner PY blocks are quoted, so $1, ${BASH_SOURCE[0]} and $(...) run when the script runs, not when it is written. REPO_ROOT comes from BASH_SOURCE, so the script works from any folder. configs/lab-10.env does not exist until Step 23, so || true and the default values cover that. bash -n said syntax OK.
- I ran the allow and deny events as two separate runs so each fits one screenshot. The lab runs them in one block with a line between them.
- Allow run: three stages, the uri was normalised to /transcripts/2026/stu-00417.json, status 200, and 8 headers. x-usms-edge-chain read viewer-request-allow;student=stu-00417;origin-response, which holds the first function's string plus the second function's marker. So both functions really ran, in order.
- Deny run: chain of one (viewer-request only), status 403, with headers content-type, cache-control no-store and x-usms-edge viewer-request-deny. An unauthenticated request costs one edge invocation and no origin traffic.
- Verify read the trace as chain viewer-request, decision deny. Then I restored the allow trace, because Exercise 5 uploads it.

![Step 16 script](../screenshots/lab10-step16-script.png)
![Step 16 allow](../screenshots/lab10-step16-allow.png)
![Step 16 deny](../screenshots/lab10-step16-deny.png)
![Step 16 verify](../screenshots/lab10-step16-verify.png)

## Step 17: the regional notifier

- The edge functions handle the request path. This third function reacts after a transcript lands in the bucket, and nobody is waiting for it, so it does not belong at the edge. My test for the edge is: does this have to happen before the viewer can be answered? Telling the registrar does not, so this is a regional function, in Python, and it can use environment variables.
- notifier.py reads USMS_BUCKET and USMS_NOTIFY_CHANNEL with os.environ.get (the grep showed lines 15 and 16), which the edge functions were not allowed to do. It decodes the key with unquote_plus because S3 URL encodes keys in the event, skips anything not under transcripts/, and prints a USMS_NOTIFY line. Later that line becomes an SNS publish.
- It tries head_object to show it can read the object. That is wrapped in try because Floci does not always give a Lambda container a route back to S3, and an unreachable endpoint is not a reason to fail the event. boto3 is imported inside the try for the same reason.
- I quoted the heredoc even though the file has no $ today, so a ${...} added later will not break without warning. py_compile said syntax OK and leaves __pycache__, which .gitignore excludes.

![Step 17 notifier](../screenshots/lab10-step17-notifier.png)

## Step 18: create the notifier, publish it, and give it an alias

- I created usms-transcript-notifier with python3.12, handler notifier.handler, 30 seconds and 256 MB, because no edge caps apply and it may wait on S3. It has environment variables USMS_BUCKET=usms-student-data and USMS_NOTIFY_CHANNEL=stdout. The --environment value was double quoted so $BUCKET expanded. python3.12 was accepted, so I did not need the runtime fallback.
- I published version 1 and made an alias called live pointing at it. The alias ARN ends in :live, not :1. Both are qualified, but only the alias can be repointed. S3 will call :live, so a deploy or rollback is one update-alias call and no trigger changes. The edge refuses aliases for the same reason this is useful: the pointer moves.
- list-aliases showed live pointing at 1. Floci limitation: get-function-configuration with --qualifier live returned Version $LATEST instead of 1. I checked with no qualifier, --qualifier 1 and --qualifier live, and all three gave $LATEST, while get-alias live gave 1. So Floci ignores --qualifier on this call, and the alias itself is correct. On real AWS it would report Version 1. The env variables were there, the same setting that was a mistake on the edge function in Step 14.
- Your turn: I published version 2 from $LATEST without changing the code, moved live to 2 with update-alias, and list-aliases showed live 2. Then I moved it back to 1 and list-aliases showed live 1. list-versions-by-function showed $LATEST, 1 and 2 the whole time, because repointing an alias never deletes a version. That is what makes rollback instant, and no trigger was touched.

![Step 18 alias](../screenshots/lab10-step18-alias.png)
![Step 18 verify](../screenshots/lab10-step18-verify.png)
![Step 18 qualifier check](../screenshots/lab10-step18-qualifier-check.png)
![Step 18 roll forward](../screenshots/lab10-step18-roll-forward.png)
![Step 18 roll back](../screenshots/lab10-step18-roll-back.png)

## Step 19: let S3 invoke the function

- The execution role says what the function's code may do. Nothing said who may call it. S3 calls the function as S3, so the function needs a resource based policy that allows s3.amazonaws.com.
- Allowing s3.amazonaws.com alone would let any bucket in any account trigger my function, which is the confused deputy problem. --source-arn and --source-account limit it to my bucket in my account, the same idea as the aws:SourceArn and aws:SourceAccount conditions I added to a trust policy in Lab 9. --qualifier live attaches the statement to the alias S3 will call, and the action is only lambda:InvokeFunction.
- add-permission returned Sid usms-s3-transcript-upload, Principal s3.amazonaws.com, Action lambda:InvokeFunction, Resource ending in :live, and an ArnLike condition on arn:aws:s3:::usms-student-data.
- Floci difference: I passed --source-account 000000000000 but the stored Condition only has the SourceArn part. The SourceAccount part was dropped. On real AWS both are stored. The verify script still printed resource policy: scoped to one bucket in one account, because it only checks for the bucket name. I did not need the remove-permission fix because the check passed.
- Floci limitation from the lab: Floci stores this policy but does not enforce it, so Step 20 would fire even with no permission. Real AWS checks it on every invoke, and a missing statement makes the notification fail silently because the function never runs. So the proof is reading the policy, not Step 20 working.

![Step 19 permission](../screenshots/lab10-step19-permission.png)
![Step 19 verify](../screenshots/lab10-step19-verify.png)

## Step 20: wire the bucket notification and fire it

- The notification belongs to the bucket and names the function. put-bucket-notification-configuration replaces every notification on the bucket, so on a bucket that already has some I would need to get, merge, then put. This bucket had none.
- The heredoc was unquoted so ${NOTIFIER_ALIAS_ARN} was filled in, and the ARN ends in usms-transcript-notifier:live. s3:ObjectCreated:* covers every way an object can arrive. The filter (prefix transcripts/, suffix .json) limits the trigger, so a function writing to its own bucket cannot trigger itself in a loop and get billed for every call.
- The upload loop picked outputs/lab-08-scaling-evidence.json, the first object Lab 08 promised, and put it at transcripts/evidence/lab-08-scaling-evidence.json with ETag "f169b9f87e79b42793342094b76680c2". That key matches the filter. A key that does not match fails just as silently as a missing permission.
- Verify: one notification row, usms-transcript-upload pointing at :live on s3:ObjectCreated:*, and one object under transcripts/evidence/ with size 2905. This is the first object in the course bucket.
- Because Floci does not enforce the Step 19 policy, this working does not prove the permission is right. Step 19's readback is that proof.

![Step 20 notification](../screenshots/lab10-step20-notification.png)
![Step 20 upload](../screenshots/lab10-step20-upload.png)
![Step 20 verify](../screenshots/lab10-step20-verify.png)

## Step 21: prove the notifier actually ran

- Setting up a trigger and uploading an object does not prove my code ran, so I looked for evidence. Part 1: describe-log-groups for /aws/lambda/usms-transcript-notifier returned nothing, and filter-log-events for USMS_NOTIFY found no lines.
- Floci limitation: this build stores the bucket notification but does not deliver S3 events, and it does not capture Lambda logs (same as Step 10). I recorded it in outputs/lab-10-support-probe.txt.
- Part 2 fallback: I wrote templates/lab-10-s3-event.json, a hand made ObjectCreated:Put event with the bucket filled in by an unquoted heredoc, and invoked the notifier with --qualifier live, the same way S3 would. LogResult was None again, so I did not pipe it into openssl like the lab does, because that would only add junk to the logs file. I read the returned object instead, as the troubleshooting section says. It returned processed 1 with the key transcripts/evidence/synthetic-probe.json. So my handler and permissions are right, and only delivery is missing on Floci. Without a log tail I could not see the USMS_NOTIFY line or Version: 1 in the START line.
- Your turn, the filter: I uploaded notes/ignore-me.json and transcripts/evidence/ignore-me.txt. No new USMS_NOTIFY line appeared, and list-objects-v2 showed all three objects, so the uploads worked. Floci does not deliver events, so I reasoned it out from the filter rules instead.
- notes/ignore-me.json is excluded by the prefix rule, because its key does not start with transcripts/.
- transcripts/evidence/ignore-me.txt is excluded by the suffix rule, because its key ends in .txt and not .json.
- transcripts/evidence/lab-08-scaling-evidence.json is the only one that matches both rules, so it is the only one that would trigger the notifier on real AWS.

![Step 21 no logs](../screenshots/lab10-step21-no-logs.png)
![Step 21 S3 event](../screenshots/lab10-step21-s3-event.png)
![Step 21 direct invoke](../screenshots/lab10-step21-direct-invoke.png)
![Step 21 filter](../screenshots/lab10-step21-filter.png)

## Step 22: restart Floci and read everything back

- I proved persistence by recording the state, restarting, and reading it back. Lambda keeps function code apart from metadata, and a build can keep one and lose the other, so the read back also runs the code.
- inventory listed the three usms functions with runtime and memory, version 1 of the viewer function, live pointing at 1, the three objects in the bucket and the usms-transcript-upload notification. I saved it to outputs/lab-10-pre-restart.txt.
- floci-down.sh is docker compose stop, so the state stays in C:/Users/Tenzin/floci-data. It is not docker compose down -v, which would delete the volumes. floci-up.sh brought it back in hybrid mode and whoami.sh showed account 000000000000.
- The same inventory after the restart went to outputs/lab-10-post-restart.txt, and diff printed IDENTICAL, every Lab 10 artefact survived the restart.
- Stronger check: I ran usms-edge-simulate.sh again. It still gave status 200, the security headers and x-usms-edge-chain viewer-request-allow;student=stu-00417;origin-response, so the code of both functions survived and they still work together. This also left the allow trace in outputs/lab-10-edge-trace.json for Exercise 5.

![Step 22 pre restart](../screenshots/lab10-step22-pre-restart.png)
![Step 22 restart](../screenshots/lab10-step22-restart.png)
![Step 22 post restart](../screenshots/lab10-step22-post-restart.png)
![Step 22 verify](../screenshots/lab10-step22-verify.png)

## Step 23: write configs/lab-10.env

- Until now every Lab 10 value only lived in my terminal, which is why I needed a resume block after the restart. This step writes them to configs/lab-10.env so the next lab can source it. It holds names, ARNs and IDs only, no secrets, so it is safe to commit.
- The heredoc is unquoted, so every $(...) runs now and the file holds real values. A quoted one would write command text that does nothing when sourced, and there would be no error. Across this lab I used << 'EOF' when the file had to hold exactly what I typed (Steps 6, 7, 12, 16, 17) and << EOF when values had to be filled in (Steps 15, 20, 21, 23).
- max_by with to_number picks the highest version as a number, because version strings would sort 10 before 9. grep with || echo not-created turns a None into an honest value.
- The file has 25 exports. Both edge version ARNs end in :1, the notifier alias is live with version 1, and because I took Path A the CloudFront lines are yes, ETM8YVM6GBCVYQ and ETM8YVM6GBCVYQ.cloudfront.net.
- Verify: 25 exports, all values populated, and it sources cleanly.

![Step 23 env](../screenshots/lab10-step23-env.png)
![Step 23 verify](../screenshots/lab10-step23-verify.png)

## Step 24: check what Git sees

- This lab made source files, templates, a config file and three zip archives, so before anything goes into the history I checked which of them should not be there.
- outputs/ is still ignored by .gitignore:1:outputs/*, both outputs/usms-edge-viewer-request.zip and outputs/lab-10-edge-trace.json are ignored, and git ls-files outputs/ only lists .gitkeep. The only .env showing is configs/lab-10.env, which is meant to be committed.
- Problem found: the lab says the __pycache__ that py_compile made in Step 17 is excluded by .gitignore, but on my repo it was not. git status showed labs/lab-10-lambda-edge/transcript-notifier/__pycache__/notifier.cpython-314.pyc as untracked, so it would have gone into the commit. I added __pycache__/ and *.pyc to .gitignore (lines 19 and 20), and git check-ignore now names line 19. I did not delete the file, git just stops seeing it.
- I had saved the screenshots in labs/lab-10-lambda-edge/ by mistake, so I moved them to screenshots/ before the commit. I commit at the end of the lab, after Section 8, with the files named one by one instead of git add -A, so I do not rely on the ignore rules alone.

![Step 24 git check, retaken after the pycache fix](../screenshots/lab10-step24-git-check.png)
![Step 24 pycache fix](../screenshots/lab10-step24-pycache-fix.png)

## Section 8: verification and cleanup scripts

- scripts/utilities/verify-lab-10.sh is read only and runs 51 checks: environment, origin bucket, execution role, both edge functions, the notifier, the S3 notification, the CloudFront association config, and git hygiene. Several of them stand in for rules Floci does not enforce: no env variables on edge functions, version qualified association ARNs, and a resource policy scoped to one bucket.
- First run: PASS=46 FAIL=5. Four failures were the execution role checks, because my configs/lab-01.env stores USMS_ROLE_LAMBDA as a full ARN and get-role needs only the name (the same thing I fixed by hand at the start of Lab 10). The fifth was no secret is tracked: the check failed on any tracked file under outputs/, but outputs/.gitkeep is supposed to be tracked, and the lab's own Step 24 expects git ls-files outputs/ to show it.
- I fixed both inside the script: line 17 strips the ARN to the role name with ${ROLE_NAME##*/}, and the secret check now ignores outputs/.gitkeep but still fails on any other file in outputs/. The second run gave PASS=51 FAIL=0, the lab's target.
- Two checks I want to understand, not only pass: viewer handler kept its template literal catches the unquoted heredoc bug from Step 7, which would deploy and run but stamp an empty student id. Every associated ARN is version qualified stands in for the check real CloudFront does and Floci does not.
- scripts/cleanup/lab-10-cleanup.sh is written for the end of the course and I did not run it. It deletes in order: the bucket notification first (stop the traffic before the target), the distribution, the resource policy statement, the alias, then the three functions (an unqualified delete-function removes every version), then it empties the bucket and deletes it. It asks me to type DELETE USMS EDGE FUNCTIONS first, and it leaves usms-lambda-exec-role alone because that belongs to Lab 01. bash -n said syntax OK.

![Verify script written](../screenshots/lab10-verify-script.png)
![Verify first run](../screenshots/lab10-verify-first-run.png)
![Verify fix](../screenshots/lab10-verify-fix.png)
![Verify part 1](../screenshots/lab10-verify-1.png)
![Verify part 2](../screenshots/lab10-verify-2.png)
![Cleanup script written](../screenshots/lab10-cleanup-script.png)

## Section 14: review questions

**1. Moving the whole enrolment API to Lambda@Edge "because it will be faster".**

The first argument is the data. Enrolment reads and writes the database, and the database lives in one region inside usms-vpc. An edge function cannot even be attached to a VPC, and every database call it makes still has to travel back to that one region. A request that needs three database calls would make three long trips from the edge instead of three short ones inside the region, so it gets slower, not faster. The second argument is how the edge is run: no environment variables, a 5 second viewer limit, every change has to be a published version that takes minutes to copy to every edge location, and the logs end up spread across many regions. That makes a busy API much harder to deploy, roll back and debug. They would be right for work that can be answered from the request alone, without the database. Checking a token, redirecting, rejecting bad requests early or serving something that can be cached are faster at the edge because they save the trip to the origin.

**2. CloudFront Functions compared with Lambda@Edge.**

CloudFront Functions run a small JavaScript runtime (cloudfront-js-2.0), only at viewer request and viewer response, with a time limit under a millisecond, very little memory and no network calls. They are much cheaper, roughly a sixth of the request price of Lambda@Edge. Lambda@Edge runs Node.js or Python at all four trigger points, can run for seconds, can make network calls and can read the request body, but costs more and takes longer to deploy. Adding /index.html to a URI is a simple string change on every request, so I would use a CloudFront Function at viewer request. Checking a JWT signature depends on how it is signed: CloudFront Functions can do HMAC, so an HS256 token works there, but an RS256 token needs Lambda@Edge at viewer request. Fetching a per user redirect from DynamoDB needs a network call, which CloudFront Functions cannot make, so it has to be Lambda@Edge, best at origin request so it only runs on a cache miss.

**3. Security headers at origin-response instead of viewer-response.**

origin-response runs after the origin answers and before the object is cached, so the headers are stored with the object and the function runs once per cache miss. viewer-response runs every time a response goes back to a viewer, including every cache hit, so it runs far more often for the same output and costs more. viewer-response would be forced when a header has to be different for each viewer or each request, for example a new CSP nonce or a request id on every response. If that value were added at origin-response it would be cached and every viewer would get the same one, which defeats the point.

**4. The notifier's execution role compared with its resource policy.**

They answer two different questions, so they are not redundant. The resource policy on usms-transcript-notifier:live answers who may call the function: it lets s3.amazonaws.com call lambda:InvokeFunction, and S3 is the one making that call. The execution role answers what the function's code may do once it is running: Lambda gives the code usms-lambda-exec-role credentials, and the code then calls S3 itself with s3:GetObject (the head_object check). If I delete the resource policy, S3 is no longer allowed to invoke the function, so uploads trigger nothing, silently, because the function never runs and leaves no log. If I delete the s3:GetObject permission from the role, the function still runs on every upload, but the head_object call is denied, so readable comes back false and read_error is ClientError (S3 refused it with AccessDenied). Floci enforces neither, which is why I had to read both policies to check them.

**5. --source-arn and --source-account in Step 19.**

Without them, the statement trusts s3.amazonaws.com in general. Someone in another AWS account could make their own bucket, point its notification at my function's ARN, and S3 would invoke my function for them, because S3 is allowed to. They could then feed my function fake transcript events and run up my bill. That is the confused deputy problem: S3 is the deputy with permission, and it ends up acting for the wrong person. --source-arn limits it to events from arn:aws:s3:::usms-student-data, and --source-account limits it to my account. The account check matters too, because bucket names are global, and if my bucket were ever deleted someone else could create a bucket with the same name. In Lab 09 I did the same thing on the trust policy of usms-lambda-exec-role with the aws:SourceArn and aws:SourceAccount conditions. Step 6 of this lab replaced that trust policy with the two principal version, so those conditions are gone from the role now, and the Step 19 statement is the only confused deputy guard left on the notifier. They are the same idea: when an AWS service acts on my behalf, I say which of my resources and which account it is allowed to act for. On Floci the stored statement only kept the SourceArn part, which I noted in Step 19.

**6. Environment variables on an edge function in Step 14.**

The update-function-configuration call succeeded because environment variables are a normal, legal Lambda feature. Lambda does not know the function will be used at the edge. The validation happens in CloudFront, when the function is associated with a distribution in create-distribution or update-distribution, which is a different API call about a different resource. Only then does AWS reject it with InvalidLambdaFunctionAssociation. So the mistake is only caught late, maybe minutes later, in the middle of a deployment. That means I have to check edge rules myself before associating, which is what edge_eligibility in Step 14 and verify-lab-10.sh do. It is the same lesson as the rest of this lab: a command that succeeds only proves the service accepted it, not that it did what I meant. In Step 15 create-distribution succeeded but Floci dropped both associations, and in Step 20 the notification would work even without the Step 19 permission. In both cases I only knew the real state by reading it back.

## Section 15: keep and clean up

- I kept everything the lab lists: usms-student-data and its objects under transcripts/evidence/, the three functions with their versions, alias live on version 1, the resource policy on :live, the bucket notification, the two principal trust on usms-lambda-exec-role, the distribution ETM8YVM6GBCVYQ, configs/lab-10.env and the scripts. I also kept usms-edge-exec-role and USMSEdgeBasic from Exercise 2.
- There was nothing to clean up. The Step 14 environment variables were already removed in Step 14, and I moved live back to version 1 in Step 18. The outputs/ evidence files stay on my laptop and are not committed. I did not run lab-10-cleanup.sh.

## Commit

- I committed Lab 10 as "Updating lab 10" (e0f6517), 101 files, with the paths named one by one instead of git add -A. My scratch file ac.md and the ignored __pycache__ folder stayed out, and I did not touch any Lab 08 or Lab 09 file.
