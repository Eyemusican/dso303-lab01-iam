# Lab 10: Edge Functions with AWS Lambda

Tenzin Namgay (02230307), DSO303

## Where to find everything

- Report: [report.md](report.md)
- Exercises 1 to 5: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-10-notes.md](../../notes/lab-10-notes.md)
- Exercise 4 design document: [../../notes/lab-10-edge-design.md](../../notes/lab-10-edge-design.md)
- Screenshots: [../../screenshots/](../../screenshots/) (all files start with lab10-)
- Architecture diagram: [../../diagrams/lab10-architecture.png](../../diagrams/lab10-architecture.png)

## Result

I created usms-student-data, the bucket the IAM policies have named since Lab 01, and built three Lambda functions around it: two edge functions on the transcript request path and one regional function that reacts to uploads.

- Edge: usms-edge-viewer-request (Node.js 20, 128 MB, 5 s) refuses a request with no student header with a 403 at the edge, lowercases the URI and stamps x-usms-edge. usms-edge-origin-response adds four security headers and a transcript cache policy before the object is cached. Both have published versions, because the edge only accepts a version number, never $LATEST or an alias.
- Trust: usms-lambda-exec-role now trusts both lambda.amazonaws.com and edgelambda.amazonaws.com.
- Chain: usms-edge-simulate.sh runs viewer-request, origin and origin-response in CloudFront's order. The allow run ends with x-usms-edge-chain viewer-request-allow;student=stu-00417;origin-response, which proves the two functions work together, and the deny run stops at a 403 without reaching the origin.
- Regional: usms-transcript-notifier (Python 3.12) with environment variables, alias live, a resource policy that lets only S3 from this bucket invoke it, and a bucket notification filtered to transcripts/ and .json.
- Proof: IDENTICAL inventory after a Floci stop and start, and the edge chain still ran afterwards.
- verify-lab-10.sh: PASS=51 FAIL=0, after I fixed two checks in it (see below).
- I wrote the cleanup script but did not run it.

## Files in this lab

- [edge-viewer-request/index.mjs](edge-viewer-request/index.mjs)
- [edge-origin-response/index.mjs](edge-origin-response/index.mjs) (Exercise 1 added Content-Security-Policy)
- [transcript-notifier/notifier.py](transcript-notifier/notifier.py)
- [../../policies/trust-lambda-edge.json](../../policies/trust-lambda-edge.json)
- [../../policies/usms-edge-basic-policy.json](../../policies/usms-edge-basic-policy.json) (Exercise 2)
- [../../templates/lab-10-viewer-request-event.json](../../templates/lab-10-viewer-request-event.json)
- [../../templates/lab-10-viewer-request-denied.json](../../templates/lab-10-viewer-request-denied.json)
- [../../templates/lab-10-origin-response-event.json](../../templates/lab-10-origin-response-event.json)
- [../../templates/lab-10-distribution-config.json](../../templates/lab-10-distribution-config.json) (points at origin-response version 2 after Exercise 1)
- [../../templates/lab-10-bucket-notification.json](../../templates/lab-10-bucket-notification.json)
- [../../templates/lab-10-s3-event.json](../../templates/lab-10-s3-event.json)
- [../../configs/lab-10.env](../../configs/lab-10.env) (25 exports, no secrets, written in Step 23, so it still names version 1 of both edge functions)
- [../../scripts/utilities/usms-edge-simulate.sh](../../scripts/utilities/usms-edge-simulate.sh)
- [../../scripts/utilities/usms-edge-report.sh](../../scripts/utilities/usms-edge-report.sh) (Exercise 3)
- [../../scripts/utilities/lab-10-s3-readiness.sh](../../scripts/utilities/lab-10-s3-readiness.sh) (Exercise 5)
- [../../scripts/utilities/verify-lab-10.sh](../../scripts/utilities/verify-lab-10.sh)
- [../../scripts/cleanup/lab-10-cleanup.sh](../../scripts/cleanup/lab-10-cleanup.sh) (written, not run)

## Floci support path

My Step 4 probe showed Lambda, S3, IAM and CloudFront as SUPPORTED, so I took Path A. Floci runs the Lambda code for real in Docker containers, but it has no edge locations, no CloudFront request path and no cache, so nothing here proves latency, caching or cost.

What did not work and what I did instead:

- My floci-storage-check.sh prints 5 [ok] lines and no PASS=16 summary, the same as in Lab 09, so I counted 5 ok and 0 FAIL instead.
- The first invoke timed out because the Node.js 20 runtime image was not on my laptop. I pulled public.ecr.aws/lambda/nodejs:20 and added --cli-read-timeout 300 to the invokes for the cold start.
- --log-type Tail returned LogResult None and no log groups were created, so I used the returned payloads as evidence, as the lab says.
- create-distribution worked, but Floci stored the distribution with LambdaFunctionAssociations Quantity 0 even though I sent two. I ran the Path B structural validation as well (11 ok checks) and used usms-edge-simulate.sh as the proof that the chain runs.
- Floci ignores --qualifier on get-function-configuration and on invoke, and always uses $LATEST. I used list-versions-by-function, which shows each version's own CodeSize and role, to prove versions were kept.
- add-permission dropped the SourceAccount condition and kept only SourceArn. The resource policy is stored but never enforced.
- S3 event delivery is not implemented, so the upload never reached the notifier. I invoked it directly through live with a real S3 event shape, and it returned processed 1.
- verify-lab-10.sh failed 5 checks on the first run: four because my lab-01.env stores the role as a full ARN, and one because its outputs/ check also caught outputs/.gitkeep. I fixed both in the script and it then gave PASS=51 FAIL=0.
- The lab says .gitignore covers __pycache__, but mine did not, so I added __pycache__/ and *.pyc before committing.
