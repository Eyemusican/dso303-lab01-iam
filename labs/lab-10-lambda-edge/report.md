# DSO303 Practical Report

**Student Name:** Tenzin Namgay
**Student ID:** 02230307
**Module:** DSO303 : Cloud Native Infrastructure
**Practical:** Lab 10 : Edge Functions with AWS Lambda

## 1. Aim / Objective

To create the USMS transcripts bucket and put code on the transcript request path with Lambda@Edge (an auth gate at viewer-request and security headers at origin-response), react to transcript uploads with a regional Lambda function, and check every edge rule that Floci does not enforce, so the same configuration would be accepted on real AWS.

## 2. Introduction

AWS Lambda runs code without servers: a function is a ZIP of code plus configuration, and every change can be frozen as a numbered version, with an alias as a movable name that points at one. Lambda@Edge runs Node.js or Python functions inside CloudFront at four trigger points (viewer request, origin request, origin response, viewer response), copied to edge locations close to the viewer. That brings strict rules: the function must be created in us-east-1, it can have no environment variables or VPC, viewer triggers are capped at 128 MB and 5 seconds, and CloudFront only accepts a published version, never $LATEST or an alias. Work that nobody is waiting for, like reacting to an upload, belongs in a normal regional function instead. Every function needs two kinds of permission: an execution role for what its code may do, and a resource policy for who may invoke it.

## 3. Use Case

- Transcripts must never be served to a request without a student session, and that check should not cost a trip to the bucket.
- Every transcript response should carry security headers and a sensible cache policy, without code on every single request.
- When a transcript lands in the bucket, the registrar needs to be told, which has to happen in one region near the data, not at the edge.
- Changes need instant rollback: a new version can be tried and the old one brought back with one call.

## 4. System Architecture / Design

![Lab 10 architecture](../../diagrams/lab10-architecture.png)

A request for a transcript goes to the usms-transcript-cdn distribution. At viewer-request, usms-edge-viewer-request:1 checks for the X-USMS-Student header: with none it answers 403 straight from the edge, otherwise it lowercases the URI and stamps x-usms-edge. On a cache miss CloudFront fetches from usms-student-data, and at origin-response usms-edge-origin-response adds four security headers (five from version 2, which added Content-Security-Policy in Exercise 1) and the transcript Cache-Control before the object is cached. Both edge functions run as usms-lambda-exec-role, which now trusts lambda.amazonaws.com and edgelambda.amazonaws.com. Separately, an upload under transcripts/ ending in .json fires the bucket notification usms-transcript-upload, which invokes usms-transcript-notifier through its alias live. A resource policy lets only S3, from this bucket, invoke it. In Exercise 2 I gave the edge functions their own usms-edge-exec-role that can only write logs.

## 5. Implementation Procedure

1. I started Floci, loaded the env files from Labs 01 to 09, and probed which services my build supports (Lambda, S3, IAM and CloudFront were all SUPPORTED, so Path A).
2. I created usms-student-data and added edgelambda.amazonaws.com to the trust of usms-lambda-exec-role, saving the old trust first.
3. I wrote the viewer-request handler with a quoted heredoc, zipped it from inside its folder and created usms-edge-viewer-request with 128 MB and 5 seconds.
4. I pulled the Node.js 20 runtime image, invoked the function with an allow event and a deny event, and tried to read its logs.
5. I published version 1, wrote and deployed the origin-response function, invoked it and published its version 1.
6. I set environment variables on the viewer function on purpose, saw the call succeed, removed them and checked both functions against all six edge rules.
7. I wrote the distribution config, created the distribution, and ran the structural validation when Floci dropped the associations.
8. I wrote usms-edge-simulate.sh and ran the full chain with both events.
9. I wrote and created usms-transcript-notifier with environment variables, published it, gave it the alias live, and rolled it forward to version 2 and back to 1.
10. I added the S3 resource policy, wired the bucket notification, uploaded the first object, and proved the notifier and its filter with a direct invoke.
11. I stopped and started Floci, read everything back, wrote configs/lab-10.env and checked what git would commit.
12. I built verify-lab-10.sh and the cleanup script (not run), then did Exercises 1 to 5.

## 6. Results and Evidence

### 6.1 CLI Output

The allow path: the URI lowercased and the student id stamped.

![Allow invoke](../../screenshots/lab10-step09-invoke-allow.png)

The deny path: a 403 response built at the edge, with no uri key, so the origin is never reached.

![Deny invoke](../../screenshots/lab10-step09-invoke-deny.png)

Version 1 published, so the ARN is version qualified.

![Versions](../../screenshots/lab10-step11-verify.png)

The origin-response function adds four security headers and cache-control and keeps the headers from S3.

![Origin response](../../screenshots/lab10-step13-invoke.png)

Environment variables set on an edge function succeed, which is the trap, and then both functions pass all six edge rules.

![The mistake](../../screenshots/lab10-step14-mistake.png)
![Edge eligibility](../../screenshots/lab10-step14-eligibility.png)

The full chain without CloudFront: the allow run ends with x-usms-edge-chain and the deny run stops at viewer-request.

![Chain allow](../../screenshots/lab10-step16-allow.png)
![Chain deny](../../screenshots/lab10-step16-deny.png)

The notifier's alias rolled forward to version 2 and back to 1, with no version deleted.

![Roll forward](../../screenshots/lab10-step18-roll-forward.png)
![Roll back](../../screenshots/lab10-step18-roll-back.png)

The handler working on a real S3 event shape through live, since Floci does not deliver the event.

![Direct invoke](../../screenshots/lab10-step21-direct-invoke.png)

The final verify run.

![Verify part 1](../../screenshots/lab10-verify-1.png)
![Verify PASS=51 FAIL=0](../../screenshots/lab10-verify-2.png)

### 6.2 Console Verification

Floci has no web console, so I verified everything with describe and get calls.

The distribution exists, but Floci kept none of the two associations I sent.

![Distribution](../../screenshots/lab10-step15-verify.png)
![Associations dropped](../../screenshots/lab10-step15-associations-dropped.png)
![Path B validation](../../screenshots/lab10-step15-pathb-validation.png)

The resource policy on the notifier, scoped to the bucket.

![Resource policy](../../screenshots/lab10-step19-verify.png)

The bucket notification and the first object in the course bucket.

![Notification and object](../../screenshots/lab10-step20-verify.png)

Persistence after a stop and start.

![Persistence](../../screenshots/lab10-step22-post-restart.png)

configs/lab-10.env with every value looked up live.

![lab-10.env](../../screenshots/lab10-step23-env.png)

## 7. Analysis and Discussion

I achieved what the lab asked. Both edge functions run and do the right thing on the allow and deny paths, they pass all six edge rules, the chain script proves they work together through the x-usms-edge-chain header, the notifier works through its alias with a scoped resource policy, everything survived a restart, and verify-lab-10.sh ended at PASS=51 FAIL=0.

Floci let me run the Lambda code for real, but a lot of the edge side is only stored, not done. It dropped both LambdaFunctionAssociations from the distribution without an error, ignored --qualifier on get-function-configuration and on invoke (so it always ran $LATEST), returned no LogResult and made no log groups, dropped the SourceAccount condition, and never delivered the S3 event. For each one I found another way to prove the result: the Path B structural validation, list-versions-by-function for each version's code size and role, the returned payloads, reading the policy back, and a direct invoke with a real S3 event shape. What I observed is the functions running, requests modified and refused, responses modified, versions, aliases, the policies, the notification and persistence. What I only recorded is the two principal trust rule, the association rules and the edge caps. Latency, caching and cost were not tested at all.

I also hit real problems that were not Floci's fault. The first invoke timed out because the Node.js 20 image was missing. verify-lab-10.sh failed five checks at first: my lab-01.env stores the role as a full ARN, and the outputs/ check also caught outputs/.gitkeep, which the lab's own Step 24 expects to be tracked. Step 24 also showed that my .gitignore did not cover __pycache__, so I added it before the commit. My Exercise 3 script failed because Windows Python adds a hidden \r to each line, and my first Exercise 5 check crashed because one statement in the Lab 09 draft has no Principal key.

The biggest thing I noticed was Step 14. Setting environment variables on an edge function succeeded with no warning, and on real AWS it would only fail later, in a different call about a different resource. Together with Floci dropping the associations in Step 15, it showed me that a successful command only means the service accepted it, so I have to read things back and check edge rules myself.

## 8. Reflection

**What did I learn?** I learned where code should run: at the edge only when it has to happen before the viewer gets an answer, and in a region when nobody is waiting. I learned the edge rules (us-east-1, Node or Python, no environment variables, the caps, version only), why the edge refuses an alias, the difference between an execution role and a resource policy, and that a published version freezes the role too, so a rollback brings back the old permissions.

**What challenges did I face?** The hardest part was knowing what Floci had really done, because several calls succeeded but stored only part of what I sent. Windows also caused trouble: the missing runtime image, hidden \r characters from Python.

**How would I apply this in the real world?** For USMS I would keep the auth check at viewer-request, use a response headers policy or origin-response for headers, put the edge rule checks from verify-lab-10.sh in CI before any distribution update, and use CloudFront standard logs for reports, since edge logs end up in many regions. The Exercise 4 design document has my full plan for transcript delivery.

**What would I like to explore next?** CloudFront Functions compared with Lambda@Edge on a real account, cache invalidation timing, origin failover with a replicated bucket, and the S3 configuration lab, where the bucket policy I validated in Exercise 5 finally gets applied.

## 9. Conclusion

The objectives of this lab were achieved. I created the transcripts bucket, two edge functions that compose on the request path and a regional notifier behind an alias and a scoped resource policy, checked every edge rule statically because Floci does not enforce them, and proved the whole setup survives a restart. Where Floci only stored a configuration, I said so and proved the result another way.

I now understand Lambda@Edge as a set of rules about where code runs and what it may carry, not just faster Lambda. This matters for a system like USMS, where the auth check has to be at the edge but the work that needs the data has to stay near the data.

## 10. Appendix

- Exercises: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-10-notes.md](../../notes/lab-10-notes.md)
- Exercise 4 design: [../../notes/lab-10-edge-design.md](../../notes/lab-10-edge-design.md)
- Function source: [edge-viewer-request/index.mjs](edge-viewer-request/index.mjs), [edge-origin-response/index.mjs](edge-origin-response/index.mjs), [transcript-notifier/notifier.py](transcript-notifier/notifier.py)
- Policies: [../../policies/trust-lambda-edge.json](../../policies/trust-lambda-edge.json), [../../policies/usms-edge-basic-policy.json](../../policies/usms-edge-basic-policy.json)
- Templates: [../../templates/](../../templates/) (lab-10-*.json)
- Config: [../../configs/lab-10.env](../../configs/lab-10.env)
- Scripts: [../../scripts/utilities/verify-lab-10.sh](../../scripts/utilities/verify-lab-10.sh), [../../scripts/utilities/usms-edge-simulate.sh](../../scripts/utilities/usms-edge-simulate.sh), [../../scripts/utilities/usms-edge-report.sh](../../scripts/utilities/usms-edge-report.sh), [../../scripts/utilities/lab-10-s3-readiness.sh](../../scripts/utilities/lab-10-s3-readiness.sh), [../../scripts/cleanup/lab-10-cleanup.sh](../../scripts/cleanup/lab-10-cleanup.sh)
