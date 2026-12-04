# Lab 11 Exercises

Tenzin Namgay, DSO303. Done on Floci 2.0.1 in Git Bash. Floci limitations are written where they happened.

## Exercise 1: a second build project for the results service

**Task:** create usms-results-build for a new results source tree at labs/lab-11-cicd/app-results/ with its own VERSION, one HTML file and a buildspec.yml. Reuse usms-codebuild-role, put the zip at source/usms-results-src.zip and use an S3 source so it can run on its own.

**What I did:**

- I made app-results/ with VERSION r1, src/index.html with a __RELEASE__ placeholder, and a buildspec with a build phase (copy to dist/, replace the release, write build-metadata.json with service results) and a post_build phase that checks the placeholder is gone and the JSON is valid.
- My first post_build check was a quoted YAML string, and the local runner's minimal parser kept the quotes and failed with "No such file or directory". I rewrote it as a - | block, the same shape the lab uses, and the local build passed.
- I added labs/lab-11-cicd/app-results/dist/ to .gitignore (line 22) next to the Step 14 rule.
- templates/lab-11-results-build-project.json is the Step 10 shape with name, source.location, artifacts.name and description changed. Two more fields differ on purpose: the image is python:3.12-slim (the Known Issues workaround from Step 12) and there is no buildspec key, because Floci 2.0.1 reads that field as the buildspec text (Step 12). Without it, real AWS uses buildspec.yml at the root, so it means the same.
- The template is valid JSON with 0 unexpanded $. I packed 3 files, uploaded them (version d0e6a590...) and created the project. It runs as usms-codebuild-role with source S3.
- start-build gave usms-results-build:1, which SUCCEEDED. Floci wrote usms-results-build-1.zip at the bucket root with build-metadata.json and index.html.

Result: the two artifacts are easy to tell apart by build-metadata.json. The results one says service results, release r1, buildId usms-results-build:1. The enrolment one says service enrolment, release r5, buildId usms-enrolment-build:3.

Does USMSCodeBuildBase already permit this build? Only half of it: the S3 statement on usms-pipeline-artifacts/* covers the results source and artifact, but the logs statement only names /aws/codebuild/usms-enrolment-build while this project logs to /aws/codebuild/usms-results-build, so on real AWS it could not write its logs. Floci does not enforce IAM, so the build still ran here.

![Ex1 create](../../screenshots/lab11-ex1-create.png)
![Ex1 build](../../screenshots/lab11-ex1-build.png)
![Ex1 policy](../../screenshots/lab11-ex1-policy.png)

## Exercise 2: a finally block and a build report

**Task:** add a finally block to post_build that always writes dist/build-summary.txt with the release, the test exit status and the time, even when tests/smoke.sh fails, and make sure the file is in the artifact.

**What I did:**

- post_build now runs the smoke tests inside a - | block with set +e, saves the exit code to ${TMPDIR:-/tmp}/usms-smoke-exit, and then exits with that code if it is not 0. The finally block (a sibling of commands) writes release=..., tests_exit=... and at=... to $ARTIFACT_DIR/build-summary.txt and prints it.
- With tests passing, the local runner wrote release=r5 tests_exit=0.
- I broke a test on purpose by changing src/healthz.html to broken.

How I tested it, and what that means for my claim:

- The local runner does not implement finally. Its minimal parser treats the finally lines as normal post_build commands, so with set -e it stopped at the failed smoke test: smoke tests failed 1, exit status 1, and dist/ had no build-summary.txt.
- Floci 2.0.1 does not implement finally either. Its BuildspecParser only reads commands. I ran a real build from a separate source key (source/usms-enrolment-src-ex2.zip) so my main source stayed clean: build usms-enrolment-build:6 FAILED in POST_BUILD, and Floci still uploaded the artifact (healthz.html 7 bytes, the broken file), but it has no build-summary.txt.
- So I changed the test: after the failed local run, I ran the finally command by hand in the app folder, which is what CodeBuild does after a failed phase. It wrote release=r5 tests_exit=1.
- My claim is only that the finally logic writes the right summary when it runs after a failed post_build. I did not observe CodeBuild running a finally block, because neither tool here supports it. Also the finally block does not rescue the build: post_build still fails it.
- Afterwards I put healthz.html back to ok and the project back on CODEPIPELINE.

![Ex2 local](../../screenshots/lab11-ex2-local.png)
![Ex2 Floci](../../screenshots/lab11-ex2-floci.png)

## Exercise 3: make the configuration check robust

**Task:** replace the grep on "container": "enrolment-api" with a parse that compares the value and names both the expected and the actual container, using only python3's standard library. Then add aws:SourceArn to the CodeBuild trust policy.

**What I did:**

- The pre_build check is now a - | block running python3 -c with json.load on config/service.json. It exits 0 when container equals enrolment-api, otherwise it exits with "config/service.json names the wrong container: expected enrolment-api, found <value>".
- Formatting proof: I rewrote service.json with four space indentation. The local build still said configuration validated and exit status 0.
- Error proof: I changed the container to enrolment-api-v2. The build stopped with "expected enrolment-api, found enrolment-api-v2" and exit status 1. Then I copied the original file back.
- The port check from the Step 8 Your turn still uses grep, and so does smoke test 7. Both still matched with four space indentation, because json.dumps keeps one space after the colon either way.
- policies/trust-codebuild.json now has two conditions: StringEquals aws:SourceAccount 000000000000 and ArnLike aws:SourceArn with both project ARNs. I listed usms-results-build too, because Exercise 1 reuses this role. update-assume-role-policy worked and get-role showed both conditions.

Why aws:SourceArn matters is written in my notes. In short: aws:SourceAccount only blocks other accounts, aws:SourceArn also blocks other projects in my own account. The condition is saved on Floci but never checked.

![Ex3 check](../../screenshots/lab11-ex3-check.png)
![Ex3 trust](../../screenshots/lab11-ex3-trust.png)

## Exercise 4: trigger the pipeline without polling

**Task:** design an EventBridge trigger that starts the pipeline on real AWS when a new version of source/usms-enrolment-src.zip is written, build as much as Floci supports, and record what could not be shown.

**What I did:**

- S3 events reach EventBridge in two ways. The bucket's own EventBridge setting sends detail-type "Object Created". CloudTrail data events send "AWS API Call via CloudTrail" with eventName PutObject, and that is the form CodePipeline documents for an S3 source. I used the CloudTrail form and matched bucketName usms-pipeline-artifacts and the exact key, plus CompleteMultipartUpload and CopyObject, so one object key matches and not the whole bucket.
- Documents: templates/lab-11-eventbridge-rule.json (put-rule input with the pattern as a string), templates/lab-11-eventbridge-targets.json (target is the pipeline ARN with a RoleArn) and templates/lab-11-eventbridge-pattern.json (the same pattern, readable). All are valid JSON, and the EventPattern string inside the rule parses too.
- The target role is usms-events-pipeline-role. It trusts events.amazonaws.com only for this rule (aws:SourceArn) and account, and its policy USMSEventsStartPipeline allows only codepipeline:StartPipelineExecution on this one pipeline. It is not the pipeline role because EventBridge only needs to start the pipeline; the pipeline role can read every artifact and pass the build role, which an event trigger should never get.
- test-event-pattern returned true for an event on source/usms-enrolment-src.zip and false for source/usms-results-src.zip in the same bucket.
- I created the role and policy, put-rule returned the rule ARN, put-targets had FailedEntryCount 0, and list-targets-by-rule showed the pipeline ARN.

The CloudTrail dependency: on real AWS this only fires if a trail logs S3 data events (write events) for this bucket or object. Management events do not include PutObject. Data events also cost money per event, which is the price of not polling.

What ran and what did not:

- Ran: the documents, the pattern match, and creating the role, policy, rule and target.
- Did not run: the trigger itself. I uploaded a new source version (74e14232...) and the pipeline had 5 executions before and 5 after. In the Floci 2.0.1 source, CloudTrail records S3 data events but does not send them to EventBridge, and EventBridge targets can only be Lambda, SQS, SNS, Batch, Firehose or another event bus, so a CodePipeline target is stored but never invoked.

![Ex4 validate](../../screenshots/lab11-ex4-validate.png)
![Ex4 pattern](../../screenshots/lab11-ex4-pattern.png)
![Ex4 create](../../screenshots/lab11-ex4-create.png)

## Exercise 5: prepare the deployment contract for Lab 12

**Task:** make the build phase write dist/imagedefinitions.json, a JSON array with one entry whose name comes from config/service.json and whose imageUri comes from IMAGE_URI with the current placeholder as the default. Add an eighth smoke assertion, run the pipeline, confirm the file is at the artifact root, and write outputs/lab-11-lab08b-readiness.txt.

**What I did:**

- I read the current image from the live task definition of usms-enrolment-svc: enrolment-api runs public.ecr.aws/nginx/nginx:stable.
- The build phase sets IMAGE_URI="${IMAGE_URI:-public.ecr.aws/nginx/nginx:stable}" and runs python3 -c that reads the container name from config/service.json and writes [{"name": ..., "imageUri": ...}]. The name is not typed a second time in the buildspec.
- Smoke assertion 8 checks the file is a list with exactly one entry named enrolment-api with an imageUri. I tested the negative case: an object instead of an array made it FAIL.
- Local build: 8 ok lines, smoke tests failed 0, exit status 0.
- Pipeline: Floci's Build action does not pass the source zip (Step 19), so I used the same S3 source fallback. I uploaded the source as version e7836f7a-c344-40ff-b9bf-1b279b6874e6 and ran execution c88b9ec7...: Succeeded, revisionId e7836f7a..., so it built this exact upload. Then I set the project back to CODEPIPELINE.
- The artifact usms-enrolment-build-7.zip has 5 files at its root, imagedefinitions.json among them, with no dist/ prefix.
- outputs/lab-11-lab08b-readiness.txt records the pipeline, execution, source version, artifact_key usms-enrolment-build-7.zip, a note that Floci writes the artifact at the bucket root and not under usms-enrolment-pipeline/BuildOutput/, the imagedefinitions.json array and the build metadata (release r5, buildId usms-enrolment-build:7). It is git ignored by .gitignore:1:outputs/*.

Result: the build artifact carries the deployment contract Lab 12 needs, and the readiness file tells Lab 12 Step 1 exactly where to find it. Build 7 has no build-summary.txt, which matches Exercise 2: Floci skips finally.

![Ex5 local](../../screenshots/lab11-ex5-local.png)
![Ex5 pipeline](../../screenshots/lab11-ex5-pipeline.png)
![Ex5 readiness](../../screenshots/lab11-ex5-readiness.png)
