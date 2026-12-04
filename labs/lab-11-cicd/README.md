# Lab 11: Building a CI/CD Pipeline with AWS CodePipeline and CodeBuild

Tenzin Namgay (02230307), DSO303

## Where to find everything

- Report: [report.md](report.md)
- Exercises 1 to 5: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-11-notes.md](../../notes/lab-11-notes.md)
- Screenshots: [../../screenshots/](../../screenshots/) (all files start with lab11-)
- Architecture diagram: [../../diagrams/lab11-architecture.png](../../diagrams/lab11-architecture.png)

## Result

I gave the enrolment service its own source tree and built a two stage pipeline around it: an S3 source in a versioned artifact bucket, and a CodeBuild project that runs the buildspec from inside the zip.

- Artifact store: usms-pipeline-artifacts with versioning Enabled (proved with two versions at one key), public access blocked and tags Project, Tier and Lab.
- Source: labs/lab-11-cicd/app with VERSION, a portal page with release placeholders, a health page, config/service.json and tests/smoke.sh. buildspec.yml has four phases and writes dist/ as the artifact root.
- Identities: usms-codebuild-role with USMSCodeBuildBase (its own logs, the artifact bucket, an explicit Deny on usms-student-data) and usms-codepipeline-role with USMSCodePipelineBase (the artifact store, one project, iam:PassRole only for the build role and only to CodeBuild).
- Build: usms-enrolment-build really ran my buildspec in a python:3.12-slim container. The artifact had the built files at its root and buildId usms-enrolment-build:3.
- Pipeline: usms-enrolment-pipeline, Source then Build. A pipeline run recorded my upload's version id, and the artifact read back said release r4, then r5 after the roll forward.
- Failure drill: a wrong container name failed the Build stage, which I traced to PRE_BUILD and the exact message, then fixed. Five executions by the end of Step 20, and Exercise 5 added a sixth.
- verify-lab-11.sh: PASS=45 FAIL=1. The one failure is the Floci 2.0.1 image known issue (see below).
- I wrote the cleanup script but did not run it.

## Files in this lab

- [app/buildspec.yml](app/buildspec.yml) (Exercises 2, 3 and 5 changed it: finally block, parsed container check, imagedefinitions.json)
- [app/VERSION](app/VERSION) (r5), [app/src/index.html](app/src/index.html), [app/src/healthz.html](app/src/healthz.html)
- [app/config/service.json](app/config/service.json)
- [app/tests/smoke.sh](app/tests/smoke.sh) (8 assertions after Exercise 5)
- [app-results/](app-results/) (Exercise 1 results service: VERSION, src/index.html, buildspec.yml)
- [../../policies/trust-codebuild.json](../../policies/trust-codebuild.json) (aws:SourceArn added in Exercise 3)
- [../../policies/usms-codebuild-policy.json](../../policies/usms-codebuild-policy.json)
- [../../policies/trust-codepipeline.json](../../policies/trust-codepipeline.json)
- [../../policies/usms-codepipeline-policy.json](../../policies/usms-codepipeline-policy.json)
- [../../policies/trust-events.json](../../policies/trust-events.json) and [../../policies/usms-events-start-pipeline-policy.json](../../policies/usms-events-start-pipeline-policy.json) (Exercise 4)
- [../../templates/lab-11-codebuild-project.json](../../templates/lab-11-codebuild-project.json)
- [../../templates/lab-11-pipeline.json](../../templates/lab-11-pipeline.json)
- [../../templates/lab-11-results-build-project.json](../../templates/lab-11-results-build-project.json) (Exercise 1)
- [../../templates/lab-11-eventbridge-rule.json](../../templates/lab-11-eventbridge-rule.json), [../../templates/lab-11-eventbridge-targets.json](../../templates/lab-11-eventbridge-targets.json), [../../templates/lab-11-eventbridge-pattern.json](../../templates/lab-11-eventbridge-pattern.json) (Exercise 4)
- [../../configs/lab-11.env](../../configs/lab-11.env) (26 exports, no secrets, written in Step 21)
- [../../scripts/utilities/cicd-support-probe.sh](../../scripts/utilities/cicd-support-probe.sh)
- [../../scripts/utilities/usms-pack-source.sh](../../scripts/utilities/usms-pack-source.sh)
- [../../scripts/utilities/usms-buildspec-run.sh](../../scripts/utilities/usms-buildspec-run.sh)
- [../../scripts/utilities/verify-lab-11.sh](../../scripts/utilities/verify-lab-11.sh)
- [../../scripts/cleanup/lab-11-cleanup.sh](../../scripts/cleanup/lab-11-cleanup.sh) (written, not run)
- [../../.gitignore](../../.gitignore) (two dist/ rules added)

## Floci support path

The Step 3 probe said Path A: CodeBuild and CodePipeline both answer, so I followed every step. Floci 2.0.1 really runs builds in Docker, but a lot of the pipeline side is only stored, so I read Floci's own source code to see what it does and wrote down what I observed and what I only recorded.

What did not work and what I did instead:

- floci-storage-check.sh prints 5 [ok] lines and no PASS=16 line, the same as Labs 09 and 10, so I counted those.
- Windows aws.exe ends text output with \r\n. The Step 6 cleanup loop silently deleted nothing until I added tr -d '\r', and I added the same to captured ARNs, the env file lookups and the cleanup script loops.
- CodeBuild could not pull aws/codebuild/standard:7.0 (build FAULT). I used the Known Issues workaround, image python:3.12-slim. The one verify failure is the check on the live project image, which now reads python:3.12-slim. configs/lab-11.env still records standard:7.0, as Known Issues expects.
- Floci reads the project's source.buildspec value as the buildspec text, so "buildspec.yml" ran an empty build that still said SUCCEEDED. I removed the field, which means the same on real AWS.
- Build logs were always empty, and Floci wrote the artifact as usms-enrolment-build-<n>.zip at the bucket root instead of build/ or BuildOutput/.
- create-pipeline did not start an execution, and start-build was not refused after the project moved to CODEPIPELINE; the override flags were ignored.
- The pipeline's Build action never hands SourceOutput to CodeBuild, so in CODEPIPELINE mode the pipeline went green with nothing built. To prove what the pipeline built, I pointed the project source at the same versioned S3 zip for those runs, matched the execution's revision id to my upload, and read the release from the artifact. I set the project back to CODEPIPELINE before Step 21.
- After my laptop restarted, every resource was still there, but the CodeBuild build history was gone and the build numbers started at 1 again.
- Floci ignores finally blocks (Exercise 2) and never fires a CodePipeline target from EventBridge (Exercise 4).
- verify-lab-11.sh failed no secret is tracked on outputs/.gitkeep, as in Lab 10, so I let that one file through and kept every other outputs/ file a failure.
