# DSO303 Practical Report

**Student Name:** Tenzin Namgay
**Student ID:** 02230307
**Module:** DSO303 : Cloud Native Infrastructure
**Practical:** Lab 11 : Building a CI/CD Pipeline with AWS CodePipeline and CodeBuild

## 1. Aim / Objective

To build a two stage CI/CD pipeline for the USMS enrolment service: a versioned S3 bucket that holds the source and the artifacts, a buildspec that lives inside the source, a CodeBuild project with its own scoped role, and a CodePipeline pipeline with a separate role that may pass only that build role. Then to prove from the artifact's contents that the pipeline built the source I uploaded, and to diagnose a build I broke on purpose.

## 2. Introduction

AWS CodeBuild runs build commands in a fresh container each time. The project only says how to build (image, compute, role, source, artifact, timeout), and the commands come from buildspec.yml inside the source, so changing a build is a normal reviewed source change. A buildspec has the phases install, pre_build, build and post_build, and an artifacts section that says which files are kept. AWS CodePipeline joins stages and actions. It does not build anything itself: every arrow between stages is a zip file in an S3 artifact store, and the build action calls codebuild:StartBuild and waits. That is why the pipeline and the build use two different roles, and why the pipeline needs iam:PassRole to hand the build role to CodeBuild. An S3 source must be versioned, so each execution can record exactly which object version it used. CodeCommit is closed to new customers, which is why the course uses an S3 source.

## 3. Use Case

- Lab 04 runs a placeholder nginx image. The enrolment service needs its own source tree and a repeatable way to turn it into a deployable artifact.
- Every release must be traceable: which source version went into which build and which artifact.
- A wrong configuration value, like the container name, has to stop the build in seconds, not show up later as a failed deploy.
- A compromised build must not reach student records, and the pipeline must not be able to hand out any role it likes.

## 4. System Architecture / Design

![Lab 11 architecture](../../diagrams/lab11-architecture.png)

I upload labs/lab-11-cicd/app as source/usms-enrolment-src.zip into usms-pipeline-artifacts, which has versioning on, so every upload gets a new version id. The pipeline usms-enrolment-pipeline runs as usms-codepipeline-role. Its Source stage reads that zip and records the version id. Its Build stage starts usms-enrolment-build, passing usms-codebuild-role with iam:PassRole, which is allowed only for that role and only to codebuild.amazonaws.com. The build runs the four phases from buildspec.yml in a container, writes logs to /aws/codebuild/usms-enrolment-build and puts the files from dist/ back into the bucket as a zip. The build role can only write its own logs and the artifact bucket, and it has an explicit Deny on usms-student-data. On Floci the build used python:3.12-slim and the artifact landed at the bucket root. For the exercises I added usms-results-build on the same role, and an EventBridge rule usms-enrolment-source-changed that would start the pipeline when the source key changes on real AWS.

## 5. Implementation Procedure

1. I started Floci, loaded the env files from Labs 01 to 10 and ran the CI/CD probe, which gave Path A.
2. I created usms-pipeline-artifacts with tags, versioning and blocked public access, and proved versioning with two versions at one key.
3. I wrote the source tree and buildspec.yml, and added a port 80 check in pre_build.
4. I created usms-codebuild-role with USMSCodeBuildBase and the project usms-enrolment-build from a template with no unexpanded $.
5. I packed the source with usms-pack-source.sh, uploaded it and ran a standalone build. It failed on the image, so I used the Known Issues image, then found and worked around a Floci buildspec bug, and read the phases, logs and artifact.
6. I wrote usms-buildspec-run.sh and ran the same buildspec on my laptop.
7. I created usms-codepipeline-role with USMSCodePipelineBase, wrote the pipeline document, created the pipeline and moved the project to CODEPIPELINE.
8. I uploaded r4 and ran the pipeline, saw it go green without building anything on Floci, then used the S3 source fallback to prove the release from the artifact, and rolled forward to r5.
9. I broke the container name, traced the failure from stage to build to phase to command, and fixed it.
10. I set the project back to CODEPIPELINE, wrote configs/lab-11.env, built verify-lab-11.sh and the cleanup script (not run), and did Exercises 1 to 5.

## 6. Results and Evidence

### 6.1 CLI Output

The probe found CodeBuild and CodePipeline, so Path A.

![Probe](../../screenshots/lab11-step03-probe.png)

Versioning proved by two versions at one key.

![Two versions](../../screenshots/lab11-step06-versions.png)

The first build faulted because Floci could not pull aws/codebuild/standard:7.0.

![Image fault](../../screenshots/lab11-step12-image-fault.png)

After the image workaround and the buildspec fix, build 3 passed all phases.

![Phases](../../screenshots/lab11-step13-phases.png)

The artifact is my proof that the buildspec ran: files at the root, release r3, a CodeBuild build id.

![Artifact](../../screenshots/lab11-step13-logs-artifact.png)

The same buildspec on my laptop with the local runner, seven smoke tests and buildId local.

![Local runner](../../screenshots/lab11-step14-runner.png)

The pipeline went green but built nothing in CODEPIPELINE mode on Floci.

![Green but empty](../../screenshots/lab11-step19-empty-artifact.png)

With the S3 source fallback, the execution's revision id matched my upload and the artifact said r4.

![Read back r4](../../screenshots/lab11-step19-readback.png)

The deliberate failure traced to PRE_BUILD and the exact message, then fixed.

![Diagnose](../../screenshots/lab11-step20-diagnose.png)
![Fix](../../screenshots/lab11-step20-fix.png)

The final verify run.

![Verify part 1](../../screenshots/lab11-verify-1.png)
![Verify middle](../../screenshots/lab11-verify-fail.png)
![Verify PASS=45 FAIL=1](../../screenshots/lab11-verify-2.png)

### 6.2 Console Verification

Floci has no web console, so I checked everything with describe and get calls.

The bucket with versioning Enabled and its tags.

![Bucket](../../screenshots/lab11-step05-bucket.png)

The two roles with one policy each, and the scoped pipeline policy.

![Build role](../../screenshots/lab11-step09-verify.png)
![Pipeline role](../../screenshots/lab11-step15-role.png)

The project and the pipeline as stored.

![Project](../../screenshots/lab11-step10-verify.png)
![Pipeline](../../screenshots/lab11-step17-pipeline.png)

The project moved to CODEPIPELINE, and Floci still accepted a direct start-build.

![CODEPIPELINE](../../screenshots/lab11-step18-codepipeline.png)
![start-build accepted](../../screenshots/lab11-step18-start-build.png)

What survived my laptop restart, and the build history that did not.

![After restart](../../screenshots/lab11-restart-builds-lost.png)

configs/lab-11.env with 26 populated values.

![lab-11.env](../../screenshots/lab11-step21-env.png)

## 7. Analysis and Discussion

I achieved what the lab asked, with the Floci limits written down. The bucket is versioned and proved, the source tree and buildspec work both in CodeBuild and on my laptop, the two roles are scoped as the lab designed them, the pipeline exists with two stages from a validated document, a pipeline execution recorded my exact upload and the artifact read back said r4 and then r5, and the deliberate failure was traced down to the failing command. verify-lab-11.sh ended at PASS=45 FAIL=1, and that one failure is the image known issue.

Floci 2.0.1 was the hardest part, because many calls succeeded without doing the work. The managed build image could not be pulled. The project's buildspec field was read as buildspec text, so a build ran nothing and still said SUCCEEDED. Logs were always empty, the artifact went to the bucket root with its own name, creating the pipeline did not start it, start-build was not refused after the CODEPIPELINE change, and the build history was lost when my laptop restarted. The biggest one was that the pipeline's Build action never passes the source zip to CodeBuild, so in CODEPIPELINE mode the pipeline was green and empty. Reading Floci's source code showed me each of these, so I could explain them instead of guessing. What I observed is the bucket and versioning, real builds running my phases, smoke tests passing and failing, the artifact contents, the pipeline recording my version id, the pre_build failure with its message, and the local runner. What I only recorded is IAM enforcement (the Deny, the scoped PassRole, the trust conditions), the refused start-build, the BuildOutput/ layout and the EventBridge trigger.

I also hit problems that came from Windows and not from Floci. The CLI's \r\n made a delete loop silently do nothing, Git Bash rewrote /aws/codebuild/... into a Windows path, my own export of MSYS_NO_PATHCONV then broke the local runner, and Windows Python wrote \r\n into service.json. Each one gave no clear error, which is the same lesson the lab teaches about heredocs.

## 8. Reflection

**What did I learn?** I learned that the pipeline does not build, it only moves zips between stages and starts builds, and that every arrow is an object in S3. I learned why the build and the pipeline get separate roles, what iam:PassRole really protects, why an S3 source must be versioned, and how to read a failure from stage to build to phase to command. Most of all, I learned that a green pipeline proves nothing until I open the artifact.

**What challenges did I face?** Floci said SUCCEEDED for builds that had done nothing, and only the artifact and Floci's own source code told me the truth. Windows line endings and Git Bash path conversion caused silent failures in several places.

**How would I apply this in the real world?** For USMS I would keep the build commands in the repository, keep pre_build checks for anything a deploy depends on, run the buildspec locally before pushing, split the pipeline and build roles with a scoped PassRole and aws:SourceArn, and use the EventBridge trigger from Exercise 4 instead of polling. I would also make the build record its source version inside the artifact, which was the weak link in my audit answer.

**What would I like to explore next?** Lab 12, where the pipeline gets a Deploy stage to ECS, and how to make Docker builds inside CodeBuild reproducible. I would also like to try the same pipeline on a real account to see the parts Floci only stored.

## 9. Conclusion

The objectives of this lab were achieved. I built the artifact bucket, the source tree with its buildspec, two scoped service roles, the build project and the two stage pipeline, proved the release from the artifact, and diagnosed and fixed a broken build. Where Floci stored a setting without acting on it, I said so and proved the result another way.

I now see a pipeline as a chain of versioned objects and identities, not as a green tick. That matters for USMS, because when a student record system changes, I need to be able to show exactly which source went into which release.

## 10. Appendix

- Exercises: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-11-notes.md](../../notes/lab-11-notes.md)
- Source tree: [app/](app/), with [app/buildspec.yml](app/buildspec.yml); Exercise 1 tree [app-results/](app-results/)
- Policies: [../../policies/trust-codebuild.json](../../policies/trust-codebuild.json), [../../policies/usms-codebuild-policy.json](../../policies/usms-codebuild-policy.json), [../../policies/trust-codepipeline.json](../../policies/trust-codepipeline.json), [../../policies/usms-codepipeline-policy.json](../../policies/usms-codepipeline-policy.json)
- Templates: [../../templates/](../../templates/) (lab-11-*.json)
- Config: [../../configs/lab-11.env](../../configs/lab-11.env)
- Scripts: [../../scripts/utilities/verify-lab-11.sh](../../scripts/utilities/verify-lab-11.sh), [../../scripts/utilities/usms-pack-source.sh](../../scripts/utilities/usms-pack-source.sh), [../../scripts/utilities/usms-buildspec-run.sh](../../scripts/utilities/usms-buildspec-run.sh), [../../scripts/utilities/cicd-support-probe.sh](../../scripts/utilities/cicd-support-probe.sh), [../../scripts/cleanup/lab-11-cleanup.sh](../../scripts/cleanup/lab-11-cleanup.sh)
