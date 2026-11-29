# Lab 10 Exercises

Tenzin Namgay, DSO303. Done on Floci 2.0.1 in Git Bash. Floci limitations are written where they happened.

## Exercise 1: extend the security header set

**Task:** add Content-Security-Policy: default-src 'self' to the origin-response function by editing the SECURITY_HEADERS object only, deploy it, publish version 2, keep version 1, and point the distribution config at version 2.

**What I did:**

- I added one entry to SECURITY_HEADERS in labs/lab-10-lambda-edge/edge-origin-response/index.mjs: 'content-security-policy' with value "default-src 'self'". The value is in double quotes because it has single quotes inside. No second block of code was added. node --check said syntax OK.
- I rebuilt the zip from inside the folder, ran update-function-code (this only changes $LATEST), and published version 2 with the description "Lab 10 Ex1 - adds Content-Security-Policy".
- list-versions-by-function showed $LATEST 1130 bytes, version 1 1092 bytes ("Lab 10 - initial edge release") and version 2 1130 bytes. Version 1 still has the old smaller code, so it was not deleted or overwritten.
- I changed only the origin-response association in templates/lab-10-distribution-config.json from :1 to :2. The viewer-request association stays on :1, and the file is still valid JSON.

Floci limitation: I invoked the function with no qualifier and with --qualifier 1. Both reported ExecutedVersion $LATEST and both returned five security headers. Floci ignores --qualifier on invoke (it did the same on get-function-configuration in Step 18) and always runs $LATEST. On real AWS, --qualifier 1 would run the frozen version 1 code and return four headers. So I used the CodeSize of each version (1092 against 1130) as my proof that version 1 still holds the original code. The lab's Section 11 says --qualifier works on Floci, but on my build it did not.

Result: $LATEST and version 2 have five security headers, version 1 is kept with the original four in its code, and the distribution config names origin-response version 2.

![Ex1 edit](../../screenshots/lab10-ex1-edit.png)
![Ex1 publish](../../screenshots/lab10-ex1-publish.png)
![Ex1 qualifier](../../screenshots/lab10-ex1-qualifier.png)
![Ex1 config](../../screenshots/lab10-ex1-config.png)

## Exercise 2: a dedicated edge execution role

**Task:** the edge functions never touch the bucket, so give them their own role usms-edge-exec-role with a new policy USMSEdgeBasic that only allows CloudWatch Logs writes on /aws/lambda/usms-edge-*, trusting lambda and edgelambda. Repoint both edge functions at it, publish new versions, and leave usms-lambda-exec-role alone.

**What I did:**

- I looked at the Lab 01 policies/usms-lambda-basic-policy.json first. It has two statements: logs writes on arn:aws:logs:us-east-1:000000000000:* and s3:GetObject on the bucket. For the edge I kept only the logs part.
- I wrote policies/usms-edge-basic-policy.json with one statement (logs:CreateLogGroup, logs:CreateLogStream, logs:PutLogEvents) on two resources: log-group:/aws/lambda/usms-edge-* for the group, and log-group:/aws/lambda/usms-edge-*:* where the trailing :* covers the streams. There are no s3 actions in it (grep counted 0).
- I created the customer managed policy USMSEdgeBasic, created usms-edge-exec-role with policies/trust-lambda-edge.json as it is (lambda.amazonaws.com and edgelambda.amazonaws.com), and attached the policy. Both are tagged Project=USMS. usms-lambda-exec-role still only has USMSLambdaBasic, so the notifier is not affected.
- I ran update-function-configuration --role on both edge functions and published new versions: usms-edge-viewer-request version 2 and usms-edge-origin-response version 3 (version 2 already came from Exercise 1).

Result from list-versions-by-function:

- usms-edge-viewer-request: $LATEST and 2 use usms-edge-exec-role, 1 uses usms-lambda-exec-role.
- usms-edge-origin-response: $LATEST and 3 use usms-edge-exec-role, 1 and 2 use usms-lambda-exec-role.

What happened to version 1's role: nothing. A published version freezes the code and the whole configuration, and the execution role is part of the configuration. When I changed the role, I only changed $LATEST, and only the versions I published after that carry the new role. Version 1 still points at usms-lambda-exec-role, which can also read the bucket. So if I roll back to version 1 (for example by pointing the distribution at :1 again), I also get the old, wider role back. A rollback brings back the old permissions as well as the old code, so I cannot delete or shrink usms-lambda-exec-role while any edge version that uses it might still be used.

I used list-versions-by-function to read each version's role, because Floci ignores --qualifier on get-function-configuration (Step 18). I did not change the distribution config in this exercise, since the task did not ask for it. In a real rollout I would point it at viewer-request:2 and origin-response:3 so the edge actually runs with the smaller role.

lab-10-cleanup.sh does not remove usms-edge-exec-role or USMSEdgeBasic, because they came from this exercise and not from the lab steps. At the end of the course I would detach the policy, delete the role and then delete the policy by hand.

Note for real AWS: Lambda@Edge writes logs in the region nearest the viewer, so a real policy would probably need other regions as well as us-east-1. I kept us-east-1 to match the Lab 01 shape and the lab's scope rule.

![Ex2 look](../../screenshots/lab10-ex2-look.png)
![Ex2 policy file](../../screenshots/lab10-ex2-policy-file.png)
![Ex2 role](../../screenshots/lab10-ex2-role.png)
![Ex2 versions](../../screenshots/lab10-ex2-versions.png)

## Exercise 3: an edge readiness report

**Task:** write scripts/utilities/usms-edge-report.sh that prints one JSON document with every usms- function (name, runtime, memory, timeout, published versions, aliases, env_vars, edge_eligible). edge_eligible is true only when the runtime is Node or Python, there are no env variables and no VPC, there is at least one published version, and memory and timeout are within 128/5 for a viewer function or 10240/30 otherwise.

How the script meets the constraints:

- No hard coded list: list-functions with a starts_with(FunctionName, `usms-`) filter finds the functions.
- Runs from any directory: REPO_ROOT comes from ${BASH_SOURCE[0]}, like usms-edge-simulate.sh. I ran it from ~ and from / and it worked both times.
- JSON on stdout only: the progress lines go to stderr with >&2, and only Python's json.dumps goes to stdout. With 2>/dev/null the output went through python3 -m json.tool without errors.
- Safe under set -u when a function has no Environment key: Python reads it with .get(...) or {}, so a missing key becomes an empty dict.
- The JSON is built in Python, not by joining strings in bash. I added one extra field, fails, that lists which rule each function breaks, so the report says why and not only false.

Bug I hit: the first run failed with InvalidParameterValueException: FunctionName contains invalid characters: usms-transcript-notifier. The name looked right, but my Python is the Windows build and prints lines ending in \r\n, so bash kept a hidden \r at the end of each name. set -e stopped the script, so no JSON came out. I added | tr -d '\r' to the NAMES line and it worked.

Result (saved to outputs/lab-10-edge-report.json):

- usms-edge-origin-response: nodejs20.x, 128 MB, 5 s, 3 versions, 0 aliases, no env vars, edge_eligible true.
- usms-edge-viewer-request: nodejs20.x, 128 MB, 5 s, 2 versions, 0 aliases, no env vars, edge_eligible true.
- usms-transcript-notifier: python3.12, 256 MB, 30 s, 2 versions, 1 alias, env vars set, edge_eligible false, fails: has environment variables.

The lab says the notifier should be false for two independent reasons, but with the rules it gives I only get one. It is Python, has no VPC, has published versions, and 256 MB and 30 s are inside the 10240/30 caps for a non viewer function (30 s is exactly the limit). The second reason is probably something outside these rules: S3 calls it through the live alias, and the edge refuses aliases, or simply that it is built to be triggered by S3 and not by a viewer request. I left the script matching the rules as written instead of forcing a second failure.

![Ex3 script](../../screenshots/lab10-ex3-script.png)
![Ex3 CRLF error](../../screenshots/lab10-ex3-crlf-error.png)
![Ex3 CRLF fix](../../screenshots/lab10-ex3-crlf-fix.png)
![Ex3 report part 1](../../screenshots/lab10-ex3-report-1.png)
![Ex3 report part 2](../../screenshots/lab10-ex3-report-2.png)

## Exercise 4: design the transcript delivery policy

**Task:** a one to two page design document, no commands. It is in notes/lab-10-edge-design.md.

Summary of my choices:

- The token check and URI lowercasing run at Lambda@Edge viewer-request, because they must run before the cache on every request, and a refused request never reaches the origin. A CloudFront Function would be cheaper if the tokens are HMAC signed, and I wrote down that I would check that first.
- The cache key is the lowercased URI only. No session token, cookies, query string or User-Agent, because a per login token would make every request a miss.
- For the five minute correction window I gave two options: s-maxage=300 with conditional revalidation (a 304 Not Modified means the file is not downloaded again), or a long s-maxage plus an invalidation triggered by a regional Lambda on S3 upload. Browser max-age stays at 300 or less either way, because browser copies cannot be invalidated.
- The refusal report comes from CloudFront standard logs in one S3 bucket, counted with a scheduled query, because edge function logs land in the region nearest each viewer.
- The wrong tool for the edge: surviving an unreachable origin. That is a CloudFront origin group with a replicated bucket, plus maybe stale-if-error, not code.
- What I would measure first: how often transcripts are corrected and how long invalidations take, the cache hit ratio, and how long the token check takes.

## Exercise 5: hand the S3 lab a bucket it can start from

**Task:** find and validate the Lab 09 bucket policy draft without applying it, upload the allow trace and confirm the notifier saw it, and write outputs/lab-10-s3-readiness.txt with a command sequence that can be run again.

Point 1, the draft: outputs/lab-09-bucket-policy-draft.json already existed from Lab 09 Exercise 5, so I did not generate a new one. It has 8 statements: six Allow statements, one per role that already had bucket access (usms-backup-operator-role, usms-ec2-app-role, usms-ecs-task-role, usms-eks-node-role, usms-lambda-exec-role, usms-transcripts-reader-role), DenyAnyRequestNotOverTls with Principal "*", and DenyEveryoneElse, which has no Principal key (it uses NotPrincipal).

Point 2, validation: my first validation script crashed with AttributeError: 'str' object has no attribute 'get', because I assumed every Principal was written as {"AWS": ...}. The TLS deny uses "*" and DenyEveryoneElse has no Principal at all. I fixed it to handle "*", {"AWS": ...} and a missing Principal, and to print one line per statement. Result: every bucket ARN is arn:aws:s3:::usms-student-data or arn:aws:s3:::usms-student-data/*, every role principal is an existing role, 0 mismatches. A "*" principal is only allowed in a Deny. I also compared the principals with the three roles that carry USMSStudentDataReadWrite (usms-ec2-app-role, usms-ecs-task-role, usms-eks-node-role): all three are in the draft, and three more roles are in it too. I reported that and did not change the draft. The result is in outputs/lab-10-policy-validation.txt.

Point 3, not applied: aws s3api get-bucket-policy --bucket usms-student-data fails with NoSuchBucketPolicy, which is correct. Applying it is the S3 lab's job.

Point 4, the trace: I checked outputs/lab-10-edge-trace.json was the allow run (viewer-request, origin, origin-response) and uploaded it to transcripts/evidence/lab-10-edge-trace.json. filter-log-events found no USMS_NOTIFY line, because Floci does not deliver S3 events or keep Lambda logs (Step 21). So I used the other option the lab allows, a direct invocation: I built an S3 ObjectCreated event for that exact key and size and invoked usms-transcript-notifier through --qualifier live. It returned 200 and processed 1 with the key transcripts/evidence/lab-10-edge-trace.json.

Point 5, the readiness file: I put the commands in scripts/utilities/lab-10-s3-readiness.sh, so the file is generated, not typed. It writes the bucket name and ARN, 3 objects under transcripts/, the notification usms-transcript-upload pointing at usms-transcript-notifier:live with filter prefix=transcripts/ suffix=.json, the published versions (viewer 1 and 2, origin-response 1, 2 and 3, notifier 1 and 2), CloudFront supported yes, bucket policy applied no, and the point 2 result. There is no timestamp in it, so I ran it twice and diff showed the two runs were identical. git check-ignore -v shows .gitignore:1:outputs/* covers it, so it stays out of git.

![Ex5 draft](../../screenshots/lab10-ex5-draft.png)
![Ex5 validate](../../screenshots/lab10-ex5-validate.png)
![Ex5 upload](../../screenshots/lab10-ex5-upload.png)
![Ex5 script](../../screenshots/lab10-ex5-script.png)
![Ex5 readiness](../../screenshots/lab10-ex5-readiness.png)
