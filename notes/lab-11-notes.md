# Lab 11 Working Notes

**Path: A** (CodeBuild and CodePipeline both answer). Floci 2.0.1 needed the Known Issues image workaround in Step 12, and in Step 19 I used an S3 source fallback to prove what the pipeline built.

## Steps 1 and 2: environment and env files

- floci-up.sh brought Floci up in hybrid mode. My floci-storage-check.sh still has no PASS=16 summary line, so I counted it like in Labs 09 and 10: 5 [ok] lines and 0 failures (container from Compose project floci-course, FLOCI_STORAGE_MODE=hybrid, bind mount to C:/Users/Tenzin/floci-data).
- whoami.sh showed account 000000000000 and arn:aws:iam::000000000000:root, so every command went to Floci and not to real AWS.
- Step 2 sourced all ten env files, lab-09.env included. The values Lab 12 needs were all there: cluster usms-ecs-cluster, service usms-enrolment-svc, container enrolment-api, the usms-enrolment-tg target group ARN and the usms-ecs-exec-role ARN. Nothing printed MISSING.

![Step 1 Floci and whoami](../screenshots/lab11-step01-floci.png)
![Step 1 storage check](../screenshots/lab11-step01-storage.png)
![Step 2 env files](../screenshots/lab11-step02-env.png)

## Step 3: CI/CD support probe

- I wrote scripts/utilities/cicd-support-probe.sh with a quoted heredoc and bash -n said syntax OK.
- CodeBuild list-projects answered, create-project accepted the throwaway usms-probe-delete-me project and the probe deleted it again. CodePipeline list-pipelines answered. So I am on **Path A** and outputs/lab-11-support-probe.txt holds USMS_CICD_SUPPORT_PATH=A.
- One difference from the page: codedeploy list-applications answered ok on my build, while the page expected it to fail. I only recorded it, Lab 12 is where it matters.

![Step 3 probe](../screenshots/lab11-step03-probe.png)

## Step 4: directories

- mkdir -p made app/src, app/config and app/tests under labs/lab-11-cicd plus the shared folders. ls -d listed the three app folders.

![Step 4 directories](../screenshots/lab11-step04-dirs.png)

## Step 5: the artifact bucket

- create-bucket returned Location /usms-pipeline-artifacts with no LocationConstraint, because this is us-east-1.
- I tagged it Project=USMS, Tier=pipeline, Lab=11, turned versioning on and blocked all public access. An artifact bucket holds configuration, so it is the worst bucket to leave public.
- get-bucket-versioning showed Status Enabled and the tag table showed all three tags.

![Step 5 bucket](../screenshots/lab11-step05-bucket.png)

## Step 6: prove versioning

- I wrote first and then second to probe/versioning.txt. list-object-versions showed two rows: 340a04bd... size 7 Latest True and 7742d477... size 6 Latest False. Two rows at one key is the proof, a config read alone is not.
- Problem: the page's cleanup loop printed 2 at the end, so nothing was deleted. od -c showed that the Windows aws.exe ends every text line with \r\n, so read kept a hidden \r at the end of each version id. S3 treats a delete of a version id that does not exist as a success, so there was no error at all.
- I added | tr -d '\r' before the while loop. The second run printed 0. I read the warning first: these deletes are permanent, but nothing depended on the probe object.

![Step 6 two versions](../screenshots/lab11-step06-versions.png)
![Step 6 cleanup left 2](../screenshots/lab11-step06-cleanup-crlf.png)
![Step 6 cleanup fixed](../screenshots/lab11-step06-cleanup.png)

## Step 7: the enrolment source tree

- VERSION holds r3. src/index.html has the __RELEASE__ and __BUILT_AT__ placeholders, src/healthz.html says ok, config/service.json names container enrolment-api on port 80, and tests/smoke.sh has seven assertions (eight after Exercise 5).
- json.tool said service.json is valid and bash -n passed on smoke.sh. find listed six files, because I had already written buildspec.yml for Step 8.

![Step 7 source tree](../screenshots/lab11-step07-source.png)

## Step 8: buildspec.yml

- The buildspec has version 0.2, env variables SERVICE_NAME and ARTIFACT_DIR, the four phases and artifacts with base-directory dist.
- PyYAML is not installed on my laptop, so the parse check printed its skip message, which the page allows. grep showed version, phases, artifacts and base-directory once each.
- The nested heredoc rule: the outer << 'BUILDSPEC' is quoted, so it writes the text exactly as typed and $USMS_RELEASE reaches the file for CodeBuild to expand. The inner << META is unquoted, so the shell inside the build writes the result. Quoted writes text, unquoted writes result.
- Your turn: I added a second pre_build check, a - | block with grep -q '"port": 80,' and the message "config/service.json must set "port": 80 (the port enrolment-api listens on). Fix the port and upload the source again." It needs - | because the pattern has a colon and a space.
- Test: with port 8080 the local runner stopped in pre_build with my message and exit status 1. After I set 80 back, the local build passed again.

![Step 8 buildspec](../screenshots/lab11-step08-buildspec.png)
![Step 8 port check](../screenshots/lab11-step08-yourturn-port.png)

## Step 9: the CodeBuild role

- trust-codebuild.json lets codebuild.amazonaws.com assume the role, only for account 000000000000 (aws:SourceAccount). usms-codebuild-policy.json allows the build's own log group and the artifact bucket, and nothing else.
- The explicit Deny on usms-student-data says builds never touch student records, and a Deny wins over any Allow that a later policy might add.
- create-role printed arn:aws:iam::000000000000:role/usms-codebuild-role. Verify showed exactly one attached policy, USMSCodeBuildBase, and the principal codebuild.amazonaws.com.
- I added | tr -d '\r' to the two $(...) captures so no hidden \r went into the ARN.

![Step 9 role](../screenshots/lab11-step09-role.png)
![Step 9 verify](../screenshots/lab11-step09-verify.png)

## Step 10: the CodeBuild project

- The template uses an unquoted heredoc so ${BUILD_ROLE_ARN} is filled in when it is written. json.tool said valid and grep -c '\$' printed 0.
- create-project made usms-enrolment-build with image aws/codebuild/standard:7.0, source S3 and the role. batch-get-projects showed Location usms-pipeline-artifacts/source/usms-enrolment-src.zip, artifacts S3 and a 15 minute timeout.

![Step 10 project](../screenshots/lab11-step10-project.png)
![Step 10 verify](../screenshots/lab11-step10-verify.png)

## Step 11: package and upload

- My Git Bash has unzip but no zip, so usms-pack-source.sh used the python3 zipfile fallback. The archive has 6 files with buildspec.yml and VERSION at the root and no app/ prefix, which is what the page says the fallback gives.
- put-object returned version 054dcf3d-b861-4151-b9f7-cdc09c5f1de9.
- git check-ignore named .gitignore:1:outputs/*, so the zip can never be committed, and a count of app/ paths was 0.

![Step 11 pack](../screenshots/lab11-step11-pack.png)
![Step 11 ignored](../screenshots/lab11-step11-ignored.png)

## Step 12: run the build on its own

- Build usms-enrolment-build:1 went IN_PROGRESS and then FAULT. The phase table showed only SUBMITTED, QUEUED, PROVISIONING, DOWNLOAD_SOURCE and then COMPLETED FAILED. The context said pull access denied for aws/codebuild/standard. This is the Floci 2.0.1 known issue: the managed image is not on Docker Hub.
- I used the Known Issues workaround: docker pull python:3.12-slim (I checked it has bash, python3, sed, grep, tr and date), then update-project with image python:3.12-slim. Build 2 then SUCCEEDED.
- Floci limitation: build 2 finished in 2 seconds with 0 log events and no artifact. I read the Floci 2.0.1 CodeBuildRunner source to find out why. When source.buildspec is set, Floci uses that string as the buildspec content. Our template sets it to the file name buildspec.yml, so Floci parsed the text "buildspec.yml", found no phases and marked every empty phase SUCCEEDED. On real AWS that field means a path in the source.
- Fix: update-project with the S3 source and no buildspec field. Real AWS then looks for buildspec.yml at the root, which means the same thing. Buildspec read None and build 3 SUCCEEDED.

![Step 12 build 1 FAULT](../screenshots/lab11-step12-build.png)
![Step 12 build 1 phases](../screenshots/lab11-step12-build1-phases.png)
![Step 12 image pull fault](../screenshots/lab11-step12-image-fault.png)
![Step 12 python image](../screenshots/lab11-step12-build-fixed.png)
![Step 12 buildspec read as text](../screenshots/lab11-step12-buildspec-bug.png)
![Step 12 buildspec fix](../screenshots/lab11-step12-buildspec-fix.png)

## Step 13: build output and logs

- batch-get-builds for build 3 listed all 11 phases from SUBMITTED to COMPLETED, all SUCCEEDED, every duration 0. I saved the JSON to outputs/.
- Floci limitation: the log group /aws/codebuild/usms-enrolment-build and stream 2026/12/04/usms-enrolment-build/3 exist but hold 0 events, so the artifact is my evidence.
- Floci limitation: nothing was under build/. Floci ignores artifacts.path and artifacts.name and wrote usms-enrolment-build-3.zip at the bucket root.
- The artifact has 4 files at its root (service.json, healthz.html, build-metadata.json, index.html) with no dist/ prefix. build-metadata.json says release r3 and buildId usms-enrolment-build:3, so CodeBuild really ran my buildspec. sourceVersion is local because Floci does not set CODEBUILD_RESOLVED_SOURCE_VERSION.
- Git Bash also turned /aws/codebuild/... into C:/Program Files/Git/aws/codebuild/..., so the aws logs commands need MSYS_NO_PATHCONV=1 in front.

![Step 13 phases](../screenshots/lab11-step13-phases.png)
![Step 13 logs and artifact](../screenshots/lab11-step13-logs-artifact.png)
![Step 13 empty logs](../screenshots/lab11-step13-logs-empty.png)

## Step 14: the local buildspec runner

- usms-buildspec-run.sh used the "built-in minimal parser" (no PyYAML) and found 4 phases. All seven smoke tests said ok, the local build exit status was 0, and build-metadata.json said release r3 and buildId local, the marker of a laptop build.
- My first try failed with FileNotFoundError on /c/Users/.... I had exported MSYS_NO_PATHCONV=1 in Step 13, which also stops Git Bash from converting the path it passes to Windows python3. After unset MSYS_NO_PATHCONV the runner worked. Since then I only put it in front of single aws logs commands.
- I added labs/lab-11-cicd/app/dist/ to .gitignore and check-ignore named .gitignore:21.

![Step 14 runner](../screenshots/lab11-step14-runner.png)
![Step 14 verify](../screenshots/lab11-step14-verify.png)

## Step 15: the CodePipeline role

- The pipeline policy has three statements: the artifact store (including s3:GetBucketVersioning), StartBuild, BatchGetBuilds and StopBuild on the one project ARN, and iam:PassRole on usms-codebuild-role only with iam:PassedToService codebuild.amazonaws.com.
- get-policy showed USMSCodePipelineBase with Default v1 and Attached 1.
- iam:PassRole means the pipeline may hand the build role to CodeBuild. Without that permission, anyone who can create a project could attach any role to it and run code as that role.
- If the Resource were "*" but the condition kept: the condition still pins the receiving service, but no longer the role. An attacker who can create a CodeBuild project would name the strongest role in the account that trusts codebuild.amazonaws.com, for example an admin CI role with AdministratorAccess, and their buildspec would run with its credentials. For Lab 09's USMSDeployBase it is the same: with "*" and only ec2/ecs-tasks in the condition, they would pick an admin role that EC2 or ECS tasks can assume and launch an instance or task with it.

![Step 15 role](../screenshots/lab11-step15-role.png)

## Step 16: the pipeline document

- templates/lab-11-pipeline.json has stage Source (S3, source/usms-enrolment-src.zip, output SourceOutput) and stage Build (CodeBuild usms-enrolment-build, input SourceOutput, output BuildOutput). PollForSourceChanges is the string "false", not a boolean.
- json.tool said valid and grep -c '\$' printed 0.

![Step 16 template](../screenshots/lab11-step16-template.png)

## Step 17: create the pipeline

- create-pipeline returned usms-enrolment-pipeline, role usms-codepipeline-role and Stages 2.
- Floci limitation: the page says creating a pipeline starts an execution at once. On Floci 2.0.1 it does not. get-pipeline-state showed both stages with status None and list-pipeline-executions counted 0. The Floci source has no start call in createPipeline.

![Step 17 pipeline](../screenshots/lab11-step17-pipeline.png)

## Step 18: hand the project to the pipeline

- update-project set Source and Artifacts to CODEPIPELINE.
- Floci limitation: on real AWS start-build is now refused with InvalidInputException. On Floci it was accepted as build 4. The override with --source-type-override S3 was also accepted, but build 5 still showed Source CODEPIPELINE, so the override flags are ignored. Both builds SUCCEEDED in under a second because they had no source and nothing to run. I recorded the cost of Step 18 instead of observing it.

![Step 18 CODEPIPELINE](../screenshots/lab11-step18-codepipeline.png)
![Step 18 start-build accepted](../screenshots/lab11-step18-start-build.png)

## Laptop restart between Step 18 and Step 19

- My laptop restarted. Floci came back by itself and the bucket, source zip, roles, policies, project and pipeline were all still there.
- Floci limitation: build history did not survive. batch-get-builds for usms-enrolment-build:3 returned it under buildsNotFound, and the build counter started again at 1.

![After the restart](../screenshots/lab11-restart-builds-lost.png)

## Step 19: run the pipeline and prove it used my source

- Perturb: VERSION r4, packed and uploaded as version 702bf428-4676-4f1f-a144-ab23d9179dfe. list-object-versions showed 2 versions with the new one Latest.
- Run in CODEPIPELINE mode: execution 821e7944... Succeeded and its artifactRevisions revisionId was 702bf428..., exactly my upload, so the Source stage consumed r4. But sort_by found no object under usms-enrolment-pipeline/BuildOutput/ at all and build 1 ran for 3 seconds with source CODEPIPELINE. A green pipeline with nothing built. The Floci source shows why: the Build action calls startBuild with only the project name and never passes SourceOutput, and the source zip is only kept in memory.
- Fallback: I pointed the project source back at the S3 zip (no buildspec field) with S3 artifacts, so the build the pipeline starts reads the same versioned object. Execution f7b65154... Succeeded, revisionId 702bf428... again, and the newest artifact usms-enrolment-build-2.zip holds 4 files at its root with release r4 and buildId usms-enrolment-build:2. That is create, perturb, read back.
- Your turn: I rolled to r5 (version 02acd99d-b741-4ac6-8c2b-4328794abfc8), execution 077c9283... Succeeded. Counts: 3 versions of source/usms-enrolment-src.zip, 0 objects under usms-enrolment-pipeline/BuildOutput/, 2 build zips at the bucket root and 3 executions. The newest artifact says release r5.
- Why the numbers differ: every upload makes a source version, but only an execution makes a build artifact, and I upload and run separately. On Floci the CODEPIPELINE mode run made no artifact at all, and the pipeline never writes BuildOutput/ there. The r5 build also reused the key usms-enrolment-build-3.zip because the counter restarted, so it overwrote the old r3 standalone artifact. Versioning keeps that one as a non current version.

![Step 19 perturb](../screenshots/lab11-step19-perturb.png)
![Step 19 run](../screenshots/lab11-step19-run.png)
![Step 19 green but empty](../screenshots/lab11-step19-empty-artifact.png)
![Step 19 fallback run](../screenshots/lab11-step19-fallback-run.png)
![Step 19 read back r4](../screenshots/lab11-step19-readback.png)
![Step 19 r5 run](../screenshots/lab11-step19-r5-run.png)
![Step 19 r5 counts](../screenshots/lab11-step19-r5-counts.png)

## Step 20: break the build and fix it

- I changed container to enrolment-api-v2 with python, uploaded it (version 1a54adbe...) and started execution 404ce5bc....
- Stage: Source summary Action completed, Build summary CodeBuild build usms-enrolment-build:4 finished with FAILED. Floci left Status and Error as null in get-pipeline-state, so I read the summary instead. The state is saved in outputs/lab-11-pipeline-state.json.
- Build and phase: list-builds-for-project worked and gave build 4. Filtering phases for FAILED gave PRE_BUILD with context "config/service.json names the wrong container", the command that failed. Floci also ran POST_BUILD and failed it with 5 smoke tests failing on an empty dist/, so I got two FAILED rows instead of the one the page shows.
- Fix: container back to enrolment-api, the local build passed again before I repacked, new version 2d508a51-5777-476a-8c32-81ae76056a40, execution 93d3d0a4... Succeeded. Five executions in total: CODEPIPELINE mode run, r4, r5, the broken one Failed, and the fix.
- Windows python3 rewrote service.json with \r\n line endings. The build did not care, but I changed it back to \n so the committed file stays clean.

![Step 20 break](../screenshots/lab11-step20-break.png)
![Step 20 diagnose](../screenshots/lab11-step20-diagnose.png)
![Step 20 fix](../screenshots/lab11-step20-fix.png)

## Step 21: record the outputs

- Before writing the env file I ran the page's Step 18 update-project again, so the project is back on CODEPIPELINE like the page expects. The image stays python:3.12-slim.
- configs/lab-11.env is an unquoted heredoc, so every $(...) ran at write time. I added | tr -d '\r' to each lookup, otherwise every value would end with a hidden \r. It has 26 exports, all populated, and sourcing it printed versioning=Enabled stages=2 release=r5 path=A.
- As Known Issues says, the file still records USMS_BUILD_IMAGE=aws/codebuild/standard:7.0 while the live project runs python:3.12-slim. USMS_SOURCE_VERSION_ID is the version from the time of writing (2d508a51...); the exercises uploaded newer ones later.
- git status showed the Lab 11 files and .gitignore, my untouched Lab 08 and 09 changes, and 0 files from outputs/.

![Step 21 env](../screenshots/lab11-step21-env.png)
![Step 21 git status](../screenshots/lab11-step21-git-status.png)

## Section 8: verification and cleanup scripts

- verify-lab-11.sh was written exactly as on the page. The first run gave PASS=44 FAIL=2.
- FAIL project image is standard:7.0 is the Floci 2.0.1 known issue. The live image is python:3.12-slim and Known Issues says to judge it by live readback, so I left the check as it is.
- FAIL no secret is tracked was the same false failure as in Lab 10: the check failed on any tracked file under outputs/, but outputs/.gitkeep is meant to be tracked. I changed it to ignore only outputs/.gitkeep and tested that another tracked file under outputs/ would still fail it.
- The final run gave **PASS=45 FAIL=1**, and the one failure is the documented image known issue.
- scripts/cleanup/lab-11-cleanup.sh is written for the end of the course and I did not run it. It refuses while the pipeline has three stages, asks for DELETE USMS PIPELINE, then removes pipeline, project, roles, policies and every object version, then the bucket. Its delete loops had the same \r problem as Step 6, which would make it silently delete nothing on Windows, so I added tr -d '\r' to both loops. bash -n said syntax OK.

![Verify first run](../screenshots/lab11-verify-first-run.png)
![Verify part 1](../screenshots/lab11-verify-1.png)
![Verify CodeBuild and CodePipeline blocks](../screenshots/lab11-verify-fail.png)
![Verify part 2](../screenshots/lab11-verify-2.png)
![Cleanup script](../screenshots/lab11-cleanup-script.png)

## Exercise 3: what aws:SourceArn adds to aws:SourceAccount

aws:SourceAccount only says the CodeBuild project acting on the role must be in my account. Any project in my account could still use usms-codebuild-role, so a developer allowed to create a project (but not allowed to touch this role directly) could point a new project at it and run their own buildspec with its permissions. That is a confused deputy inside my own account. aws:SourceArn names the project ARNs that may use the role, so a new project is refused. Because Exercise 1 reuses the role, I listed both usms-enrolment-build and usms-results-build; with only one ARN the results build would lose its role on real AWS. Floci stores the condition but does not enforce it.

## Section 14: review questions

**1. Source and Build succeed, but the deployed application is unchanged.**

The first explanation is artifacts.base-directory. If it points at a folder the build did not write to, or the files sit one level deeper, the artifact is empty or holds dist/index.html instead of index.html, so the deploy has nothing new to use. I would check it with unzip -l on the downloaded build artifact: the files must be at the root. The second explanation is the source zip layout. If the zip was packed from the wrong folder, the root can still hold an old buildspec.yml and an old VERSION and src/, so the build succeeds but builds stale files. I would check that with unzip -l on the source zip and unzip -p on its VERSION: the files at the root must be the ones I just changed. In my lab the release field in build-metadata.json was the quickest way to see which release really went through.

**2. Why CodePipeline needs versioning on an S3 source.**

An execution has to record exactly which input it ran on, so that every later stage and every later look at it refers to the same bytes. With versioning, the Source action records a version id, my run showed 702bf428... as the revisionId, and that id points at one object forever even after the key is overwritten. Without versioning the key is the only name, and a new upload in the middle of an execution would change what the execution means. The version id is what makes an execution reproducible and auditable.

**3. iam:PassRole for somebody who thinks it is redundant.**

Their point is fair: creating the project is already a permission. But the role is not part of the project, it is someone else's identity that the project will use. CreateProject controls whether I may set up a build. PassRole controls which identity that build may run as. If creating a project were enough, anyone allowed to make build projects could pick the most powerful role in the account and get its permissions through the buildspec, more than they have themselves. PassRole with a Resource list and iam:PassedToService makes me say which roles I may hand out and to which service, so the build can never have more power than I was trusted to give.

**4. Two roles, or one role with both policies.**

For two roles: the pipeline and the build do different jobs and run different code. The build runs whatever is in the buildspec, so it is the place an attacker would get in through a changed source file. With two roles, a compromised build can only write its own logs and the artifact bucket; it cannot start other builds or pass roles, and the pipeline role cannot read student data. Each one is easier to audit because each policy is short. The strongest argument against: both roles can write to the same artifact bucket, and the build role can overwrite artifacts that the pipeline later deploys. So the split does not remove the main supply chain risk, which is tampering with artifacts, it only adds a second role to manage and a PassRole step that can break.

**5. The three heredoc forms.**

<< 'BUILDSPEC' in Step 8 is quoted. If it were unquoted, my shell would expand $USMS_RELEASE, $ARTIFACT_DIR and ${CODEBUILD_BUILD_ID:-local} while writing the file, mostly to empty strings or local, and the buildspec would quietly hold empty variables. << META inside it is unquoted. If it were quoted, build-metadata.json would hold the literal text $USMS_RELEASE instead of r3. << EOF in Step 21 is unquoted. If it were quoted, configs/lab-11.env would hold the $(aws ...) command text instead of the values, and sourcing it later would run commands or give stale results. No error message appears in any case, because every version is a valid file. The shell does what it was told and only the content is wrong, so I only find out by reading the file.

**6. Removing pre_build's configuration check.**

They are right when the deploy stage checks exactly the same thing, before anything changes, and a failure there is cheap and leaves the running service alone. They are expensively wrong when the deploy is the first place the mistake shows up and it shows up late: in my Step 20 the check stopped the build in pre_build with a clear message in seconds. Without it, Lab 12's ECS deploy would try a task definition whose container name does not match enrolment-api, and the page says that kind of deploy failure does not name the container. That means a failed or rolled back deploy on the live service and someone reading logs to find a one word typo.

**7. Proving to an auditor that r4 was built from the source on a given date.**

The chain from what this lab created: the S3 version list of source/usms-enrolment-src.zip shows version 702bf428... with its LastModified date, and that version can still be downloaded and opened to show VERSION r4. get-pipeline-execution for f7b65154... shows the Source revisionId 702bf428..., so the execution used that version. The build record and the artifact usms-enrolment-build-2.zip show buildId usms-enrolment-build:2 and release r4 with a builtAt time after the upload. The git history of labs/lab-11-cicd/app links the repository to the files in the zip. The weakest link is between the build and the source: sourceVersion in build-metadata.json says local, because CODEBUILD_RESOLVED_SOURCE_VERSION was not set, so nothing inside the artifact itself names the source version. On top of that, Floci keeps no build history across a restart, and the zip was made by hand on my laptop, not from a git commit, so the link from the repository to the zip rests on my word.

## Section 15: keep and clean up

- I kept everything in the KEEP column for Lab 12: usms-pipeline-artifacts with all its versions, the source zip, both roles and their policies, usms-enrolment-build, usms-enrolment-pipeline, labs/lab-11-cicd/app, the pack, runner and verify scripts and configs/lab-11.env. I also kept the exercise resources: usms-results-build, usms-events-pipeline-role with USMSEventsStartPipeline, and the rule usms-enrolment-source-changed.
- The probe versions were already deleted in Step 6 and the probe project was deleted by the probe. dist/ folders are git ignored and rebuilt every run. The outputs/lab-11-* files stay on my laptop until the report is done and are not committed.
- I did not run lab-11-cleanup.sh. It also does not remove the exercise resources above, so at the end of the course I would delete usms-results-build, the rule and its target, and the events role and policy by hand.

## Commit

- I checked git status before staging: nothing from outputs/, no zip, no __pycache__, and a grep for AKIA found nothing.
- I staged only the Lab 11 files by name, not with git add -A, so my scratch files and the uncommitted Lab 08 and Lab 09 changes stay out. I commit and push after reviewing the staged list myself.
