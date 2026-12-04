# Lab 12 Working Notes

**Path: A** (Docker, ECR and ECS all usable). Floci 2.0.1 has no ECS deploy provider in CodePipeline, so the Deploy stage exists but I deployed the pipeline's artifact by hand, as Known Issues says.

## Section 2: prerequisites

- floci-storage-check.sh gave 5 [ok] lines and no PASS=16 line, the same as Labs 09 to 11.
- verify-lab-04 PASS=39 FAIL=0, verify-lab-05 PASS=47 FAIL=2 (the grace period limitation from my Lab 05 notes), verify-lab-11 PASS=45 FAIL=1 (the Lab 11 image known issue). docker info worked.

![Prerequisites](../screenshots/lab12-prereq-checks.png)

## Steps 1 and 2: start Floci and read what Lab 11 left

- floci-up.sh said Floci is up at http://localhost:4566 and whoami.sh showed account 000000000000.
- The Lab 11 readiness file was there: artifact usms-enrolment-build-7.zip, release r5, and imagedefinitions.json naming public.ecr.aws/nginx/nginx:stable for enrolment-api.
- Step 2 sourced all 11 env files. cluster usms-ecs-cluster, service usms-enrolment-svc, container enrolment-api, pipeline usms-enrolment-pipeline, project usms-enrolment-build and the usms-ecs-exec-role ARN were all set, nothing printed MISSING.

![Step 1](../screenshots/lab12-step01-floci.png)
![Step 2](../screenshots/lab12-step02-env.png)

## Step 3: deployment probe

- deploy-support-probe.sh found the Docker daemon, ECR (it created and deleted usms-probe-delete-me) and ECS, so I am on **Path A**.
- The probe repositoryUri was 000000000000.dkr.ecr.us-east-1.localhost:5100/usms-probe-delete-me, a localhost host. The docker and ECR commands never type a registry host, they read it from describe-repositories (Step 9 below explains the registry API calls).
- codedeploy list-applications answered on my build, while the page expected it to fail, so the probe file says USMS_CODEDEPLOY_SUPPORTED=yes. Step 19 stays on paper anyway, because the page forbids changing the service's deployment controller.

![Step 3 probe](../screenshots/lab12-step03-probe.png)

## Step 4: the ECR port range

- grep found line 26 commented. I made the backup docker-compose.yml.bak-20261204205424, and the guarded sed uncommented "5100-5104:5100-5104".
- Floci limitation: floci-up.sh recreated the container and then failed with "Bind for 0.0.0.0:5100 failed: port is already allocated", so Floci was down. On my build the registry runs as its own sidecar container, floci-floci-course-ecr-registry (registry:2), and it already publishes host port 5100 to its port 5000. Publishing the range on the floci container as well clashes with it.
- I used the page's own undo: I copied the backup back, so the line is commented again, and ran floci-up.sh. docker port floci shows only 4566 and the registry sidecar shows 5100, which is where the repositoryUri points.
- The recreate lost nothing: usms-enrolment-svc was ACTIVE with desired 2.
- One more difference: the service ran usms-enrolment:4, not the page's :2. My Lab 04 used revisions 3 and 4 (the stable image fix and 1024 MB), so every revision in this lab is two higher than the page: my :5 is the page's :3, :6 is :4 and :7 is :5.
- docker-compose.yml has no change at the end, so I do not commit it, unlike the page's Step 21.

![Step 4 edit](../screenshots/lab12-step04-compose.png)
![Step 4 port clash](../screenshots/lab12-step04-port-clash.png)
![Step 4 revert](../screenshots/lab12-step04-revert.png)

## Step 5: the ECR repository

- create-repository made usms-enrolment, MUTABLE on purpose so Step 18 can show what a moving tag does, with scanOnPush=true and AES256.
- I read the URI back with describe-repositories: 000000000000.dkr.ecr.us-east-1.localhost:5100/usms-enrolment. ${ECR_URI%%/*} gave the registry host 000000000000.dkr.ecr.us-east-1.localhost:5100.

![Step 5](../screenshots/lab12-step05-ecr.png)

## Step 6: docker login

- get-login-password piped into docker login --password-stdin printed Login Succeeded. The token never went on the command line, where ps and shell history could show it.

![Step 6](../screenshots/lab12-step06-login.png)

## Step 7: Dockerfile and .dockerignore

- The Dockerfile copies dist/, the built output, into nginx and exposes 80. COPY dist/ ships what the build produced, while .dockerignore keeps src/, config/, tests/ and the buildspec out of the build context.
- dist/ was already there from Lab 11. The verify printed "dist/ present" and also "dist/ rebuilt by the local runner", but the runner did not run. The last line comes from the page's test && echo || runner && echo chain, where the final && echo runs whenever the part before it succeeded.

![Step 7](../screenshots/lab12-step07-dockerfile.png)

## Steps 8 and 9: build, push and read the image back

- VERSION r6, the local runner passed (tests_exit=0, release r6), and docker build, tag and push worked. The push ended with r6: digest sha256:c336c211...
- Floci limitation (Known Issues): describe-images failed with ImageNotFoundException right after the push, so the ledger line it wrote had an empty digest. I read the registry itself instead: /v2/_catalog listed usms-enrolment and the r6 manifest returned Docker-Content-Digest sha256:c336c211..., the same as the push. I replaced the empty ledger line with that one. These registry API calls type localhost:5100, because the repositoryUri host (000000000000.dkr.ecr.us-east-1.localhost:5100) is the same registry, which docker reaches through the name and curl reaches through localhost. Every docker and ECR command still uses $ECR_URI and $ECR_REGISTRY from describe-repositories.
- Proof: docker rmi removed both local names (count 0, no local copy remains), and docker pull by digest brought it back. So the image is really in the registry, not just in my cache.

![Step 8 release](../screenshots/lab12-step08-release.png)
![Step 8 push](../screenshots/lab12-step08-push.png)
![Step 9 describe-images fails](../screenshots/lab12-step09-describe.png)
![Step 9 registry API](../screenshots/lab12-step09-registry-api.png)
![Step 9 pull by digest](../screenshots/lab12-step09-pull-digest.png)

## Step 10: revision 5 by describe, strip, register

- The python removed the eight read only fields, found the container by name and changed only the image, from public.ecr.aws/nginx/nginx:stable to my ECR r6. The file is valid JSON with 0 unexpanded $.
- register-task-definition gave usms-enrolment:5 with Cpu 256, Memory 1024, usms-ecs-exec-role and usms-ecs-task-role.
- Health came back null. I checked revisions 4 and 5 and the base file: no revision of this family ever had a container health check, so null is a faithful copy of :4, not something I dropped.

![Step 10 derive](../screenshots/lab12-step10-derive.png)
![Step 10 register](../screenshots/lab12-step10-register.png)
![Step 10 health check](../screenshots/lab12-step10-healthcheck.png)

## Step 11: deploy revision 5 by hand

- usms-ecs-watch.sh compares aws text output with =, and on Windows that output ends with \r, so it would never say settled. I added tr -d '\r' to its three captures.
- update-service moved the service to :5 and the watcher said settled on poll 1. That was not true. The tasks Floci started from :5 all stopped with "exec /docker-entrypoint.sh: exec format error", and the old :4 tasks kept running. 150 tasks had stopped within minutes. It is the same problem as my Lab 04: Alpine based nginx images do not run on my Docker Desktop. docker run nginx:1.27-alpine failed the same way.
- Fix, the same as Lab 04: the Dockerfile now uses public.ecr.aws/nginx/nginx:stable (Debian), which :4 already runs, with a comment saying why. I rebuilt and pushed r6 again (sha256:a4a65b4d...). The tag is mutable, so :5 picked it up without a new revision.
- After that both running tasks were :5 with my r6 image, the watcher settled, and curl inside a task container gave HTTP 200 with "release: r6". This is observed, not only the service pointer.

![Step 11 deploy](../screenshots/lab12-step11-deploy.png)
![Step 11 exec format error](../screenshots/lab12-step11-exec-format.png)
![Step 11 rebuild](../screenshots/lab12-step11-rebuild.png)
![Step 11 serving r6](../screenshots/lab12-step11-serving.png)

## Step 12: version 2 of USMSCodeBuildBase

- v2 keeps the logs, artifact and Deny statements and adds ecr:GetAuthorizationToken on "*" and the push and pull actions on the usms-enrolment repository only.
- GetAuthorizationToken has to be on "*" because the token is for the whole registry. There is no repository to scope it to, and a scoped version fails as a docker login error, not an IAM error.
- create-policy-version with --set-as-default gave v2 True. get-policy showed Default v2, and list-policy-versions showed v1 False and v2 True.
- Your turn: I wrote notes/lab-12-my-pipeline-policy.json before reading Step 15. It has five statements: the three from v1, one ECS statement and one PassRole for the two ECS roles to ecs-tasks.amazonaws.com.

![Step 12](../screenshots/lab12-step12-policy-v2.png)

## Step 13: privilegedMode

- privilegedMode gives the build container a Docker daemon and extra Linux capabilities, close to root on the build host. That is why only one pipeline may start this project.
- I kept image python:3.12-slim instead of the page's aws/codebuild/standard:7.0, because Floci 2.0.1 cannot pull that image (the Lab 11 known issue). The rest of the template is as written, and grep -c '\$' printed 0.
- update-project showed Privileged true and the 4 variables. batch-get-projects showed Source still CODEPIPELINE, the role usms-codebuild-role and Repo my ECR URI.

![Step 13](../screenshots/lab12-step13-privileged.png)

## Step 14: the new buildspec

- I kept the Lab 11 buildspec as buildspec.yml.lab08a and wrote the page's version: a guarded docker login, a guarded docker build and push, imagedefinitions.json from config/service.json and imageUri in build-metadata.json.
- The eighth smoke test was already there from Lab 11 Exercise 5, so the page's python printed "already present - nothing to do". smoke.sh has 8 assertions.
- IMAGE_REPO_URI="$ECR_URI" on the local runner gave 8 ok lines, exit 0 and an imageUri with my registry host, not nginx:r6. The value from the command line beat the buildspec default, the same way a project variable beats it in CodeBuild.
- My laptop has Docker, so the local run also built and pushed r6 again. I then ran the runner once more outside the screenshots to look at its push lines, and that pushed r6 once more. The digest the registry gave after that, sha256:12eba0b6..., is the one I recorded (lab12-step14-r6-moved). Each run changes builtAt, so each push moved the tag. The ledger has the r6 digests I recorded.
- I packed and uploaded the source (9 files, version 2e953846...) and did not start the pipeline.

![Step 14 buildspec](../screenshots/lab12-step14-buildspec.png)
![Step 14 local run](../screenshots/lab12-step14-local-run.png)
![Step 14 r6 moved](../screenshots/lab12-step14-r6-moved.png)
![Step 14 upload](../screenshots/lab12-step14-upload.png)

## Step 15: version 2 of USMSCodePipelineBase

- v2 has six Sids and v2 is the default. The second PassRole lets the pipeline hand usms-ecs-exec-role and usms-ecs-task-role to ecs-tasks.amazonaws.com, because registering a task definition that names roles passes them to ECS.
- Compared with my draft, two statements differ. I put all the ECS calls in one statement on the service ARN, but RegisterTaskDefinition and DescribeTaskDefinition do not act on a service, so on real AWS my version would deny them. The page splits it: DescribeServices and UpdateService on the one service, and the task definition calls (plus ListTaskDefinitions, which I forgot) on "*".

![Step 15](../screenshots/lab12-step15-policy-v2.png)

## Step 16: the Deploy stage

- I read the warning first: update-pipeline replaces the whole document.
- get-pipeline with --query 'pipeline' saved the current document with stages Source and Build. The python appended Deploy (provider ECS, input BuildOutput, imagedefinitions.json, 10 minutes) and wrote valid JSON with 0 $.
- update-pipeline returned Stages 3 and Version 2. The Input column reads None, SourceOutput, BuildOutput, which is the data flow of the pipeline.
- Your turn: if Deploy named SourceOutput, it would look for imagedefinitions.json at the root of the source zip. That zip holds buildspec.yml, VERSION, src/ and the rest, and the packer leaves dist/ out, so the file is not there. Deploy would fail, not Build, even though the mistake is in the pipeline document.

![Step 16 surgery](../screenshots/lab12-step16-surgery.png)
![Step 16 Deploy stage](../screenshots/lab12-step16-deploy-stage.png)

## Step 17: run it end to end

- Before: usms-enrolment:5.
- Floci's build container has no Docker daemon, so I followed "If your build cannot push, push first". VERSION r7, and the local runner with IMAGE_REPO_URI built and pushed r7 (sha256:1cc93b26...). The registry answered the same digest. Source upload version e967a458-000b-428e-9b46-5399d78ec873.
- Run as written: execution 8766e235... Failed. Source and Build said Action completed, and Deploy said "Provider ECS is not available in Floci CodePipeline", the Lab 12 known issue. From Lab 11 I also know that in CODEPIPELINE mode the Build action gets no source on Floci, so that "completed" builds nothing.
- Build proof with the Lab 11 S3 source fallback: execution 192f2046... recorded revision e967a458..., my upload. Build usms-enrolment-build:2 wrote usms-enrolment-build-2.zip with imagedefinitions.json at the root naming ...usms-enrolment:r7, and build-metadata.json says release r7. Then I set the project back to CODEPIPELINE.
- Deploy with the Known Issues alternative: I read the imageUri from that artifact, derived a revision from :5 with only the image changed, registered usms-enrolment:6 and pointed the service at it.
- The three proofs: the revision went from :5 to :6, the image is ...:r7, and cpu 256, memory 1024, both roles and awslogs are unchanged. Both r7 containers were up and curl gave HTTP 200 with release r7. outputs/lab-12-deploy-evidence.txt has the before and after and says the revision was registered by hand. I did not observe the deploy action itself.

![Step 17 push r7](../screenshots/lab12-step17-push-r7.png)
![Step 17 run](../screenshots/lab12-step17-run.png)
![Step 17 fallback build](../screenshots/lab12-step17-fallback-build.png)
![Step 17 manual deploy](../screenshots/lab12-step17-manual-deploy.png)
![Step 17 evidence](../screenshots/lab12-step17-evidence.png)

## Step 18: the rollback drill

- VERSION r8, uploaded (8508019e...), never pushed. describe-images printed nothing, and the registry tag list had only r7 and r6. Good revision saved: usms-enrolment:6.
- The pipeline cannot deploy on Floci, so I deployed the release the same way as Step 17: the S3 fallback build (execution bbef0694...) wrote usms-enrolment-build-4.zip naming ...:r8, and I registered it as usms-enrolment:7 and pointed the service at it.
- After 30 seconds Floci said the :7 deployment was PRIMARY, running 2, rollout COMPLETED, "deployment completed", with no events (None). That is wrong. The two running tasks were still :6 with r7. Floci's own log showed the registry answering "manifest unknown ... unknown tag=r8" (404) and "Failed to start ECS task". On real AWS that is CannotPullContainerError in the service events and the circuit breaker would roll back. Here the breaker is stored but never acts, and the API even reports success.
- Rollback: update-service to :6 settled, the service read :6, and the source went back to r7 (version 3e7ca3a1...).
- Your turn: I deregistered usms-enrolment:7. An ACTIVE revision that names a tag that is not in the registry is one update-service away from repeating this, and a deregistered revision can still be described, so the history stays. Someone would notice it six months later with a check like the one I ran: for every ACTIVE revision, look up its image tag in the registry. It printed MISSING IMAGE usms-enrolment:7 before I deregistered it, and :7 is now INACTIVE.

![Step 18 r8 upload](../screenshots/lab12-step18-r8-upload.png)
![Step 18 bad deploy](../screenshots/lab12-step18-bad-deploy.png)
![Step 18 Floci says completed](../screenshots/lab12-step18-watch-fail.png)
![Step 18 pull 404](../screenshots/lab12-step18-pull-404.png)
![Step 18 rollback](../screenshots/lab12-step18-rollback.png)
![Step 18 decision on revision 7](../screenshots/lab12-step18-yourturn.png)

## Step 19: blue/green on paper

- templates/lab-12-appspec.yaml and templates/lab-12-codedeploy-deployment-group.json are written. The deployment group is valid JSON with BLUE_GREEN and WITH_TRAFFIC_CONTROL, two target groups and a prod and a test listener.
- PyYAML is not installed, so the appspec got the page's "check the indentation by eye" message. grep shows version 0.0, the <TASK_DEFINITION> placeholder, container enrolment-api and port 80.
- aws deploy list-applications printed nothing. I specified a blue/green deployment, I did not perform one. Changing the deployment controller would mean deleting and recreating usms-enrolment-svc, so I did not touch it.

![Step 19](../screenshots/lab12-step19-bluegreen.png)

## Step 20: configs/lab-12.env

- 26 exports, all values populated, 0 \r characters. I added tr -d '\r' to the lookups.
- USMS_IMAGE_DIGEST first asks describe-images and, because that is broken here, falls back to the registry API. The page's version would have written not-pushed for an image that is in the registry.
- USMS_ROLLBACK_REVISION is 6, my number for the page's 4.
- Sourced: stages=3, cb=v2 cp=v2, path=A and digest sha256:1cc93b26..., the r7 that revision 6 runs. The exercises moved the r7 tag later. Revision 6 keeps running these bytes and the file keeps this value.

![Step 20](../screenshots/lab12-step20-env.png)

## Step 21: before staging

- git status shows the Lab 12 files, the Lab 11 app files this lab changes (VERSION, buildspec.yml, Dockerfile, .dockerignore, buildspec.yml.lab08a) and my untouched Lab 08 and 09 changes. Nothing under outputs/.
- I added docker-compose.yml.bak-* to .gitignore (line 23) so the Step 4 backup can never be staged. docker-compose.yml has 0 changed lines.
- As the page says, templates/lab-12-taskdef-base.json and templates/lab-12-pipeline-current.json stay out of the commit because they are snapshots of live state.

![Step 21](../screenshots/lab12-step21-git.png)

## Section 8: verify and cleanup

- verify-lab-12.sh is the page's script. The first run gave PASS=42 FAIL=3.
- no secret is tracked failed on outputs/.gitkeep, the same false failure as Labs 10 and 11. I changed it in the same way, so only outputs/.gitkeep is allowed.
- The final run gave **PASS=43 FAIL=2**. The two failures are "at least one image is present" and "tag r7 is present". Both use describe-images, which is the Floci 2.0.1 known issue. The same run printed the registry tag list with r7 and r6, and Step 9 pulled the image back by digest.
- scripts/cleanup/lab-12-cleanup.sh is written and I did not run it. I changed it for my numbering: it deregisters 5, 6 and 7 and returns the service to :4, because the page's 3, 4, 5 and :2 would remove Lab 04's own revisions. Its temporary pipeline files go to outputs/ because Windows python cannot open /tmp paths from Git Bash. bash -n said syntax OK.

![Verify first run](../screenshots/lab12-verify-first-run.png)
![Verify part 1](../screenshots/lab12-verify-1.png)
![Verify part 2](../screenshots/lab12-verify-2.png)
![Cleanup script](../screenshots/lab12-cleanup-script.png)

## Section 16: checks and snapshot

- verify-lab-12 PASS=43 FAIL=2, configs/lab-12.env has 26 exports and usms-student-data is present.
- verify-lab-11 is now PASS=44 FAIL=2. The new failure is "pipeline has 2 stages", which Known Issues expects after the Deploy stage is added: I must not delete the Deploy stage to make it pass.
- floci snapshot save failed with HTTP 400, so I used the filesystem fallback: floci-down.sh, tar of floci-data to ~/floci-data-lab-12.tar.gz (923883 bytes, outside the repo), floci-up.sh. After the restart the service was ACTIVE on :6 and the pipeline still had 3 stages, and both tasks came back up with r7.

![Section 16 checks](../screenshots/lab12-section16-checks.png)
![Section 16 snapshot](../screenshots/lab12-section16-snapshot.png)

## Section 14: review questions

**1. Changes that cannot travel through the ECS deploy action.**

The action copies the running task definition and only changes the image of one container. A memory or cpu change cannot go through it, and neither can a new environment variable or secret, or a change to the log configuration or the health check. For each of those I would register the new revision myself with the same describe, strip and register as Step 10, then run update-service, or better, keep the task definition as a file in the repository and deploy it with CloudFormation or a CodeDeploy appspec that names the whole task definition. A new container, like a sidecar, is the same case: imagedefinitions.json can only point at containers that already exist.

**2. GetAuthorizationToken and RegisterTaskDefinition on "*".**

They look the same because both sit on "*", and both have a real reason: the token is for the whole registry, and a new revision has no ARN before it exists. But they are not the same kind. The token only lets the build talk to the registry, and what it can push is still limited by the repository statement. When I checked the Service Authorization Reference, RegisterTaskDefinition does have a resource type and can be scoped to a family, but even then it can create a revision with any image, any command and the task role that can read student data. My answer is that they are different kinds: GetAuthorizationToken is harmless on "*", while RegisterTaskDefinition on "*" is a real permission that IAM can only partly narrow, which is what Exercise 4 showed.

**3. Digest or tag.**

A tag is a name that can move, and a digest is the hash of the content, so it cannot move. In this lab r7 was pushed four times and pointed at three different images in one afternoon, while revision 6 kept saying :r7. With a digest in the task definition, what I tested is exactly what runs, every new task starts the same bytes, and an audit can link the running task to a build. The strongest case against pinning digests: a digest never picks up anything new, so a base image security fix only arrives if someone rebuilds and changes the task definition. It is also harder for people to read and to roll back by name, and every deploy has to change the task definition, which the ECS deploy action does anyway.

**4. A failure the circuit breaker would not catch.**

The breaker only watches whether tasks start and pass their health checks. It would not catch an app that starts, passes the health check on /, and then gives wrong answers, for example reading the wrong config so every enrolment fails. The health check in my task definition is even null, so nothing checks the app itself. Catching that needs a signal from the app: CloudWatch alarms on 5xx or error rates from the load balancer, or a smoke test against the new version before traffic moves, like the AfterAllowTestTraffic hook in Step 19, with CodeDeploy rolling back when that alarm fires.

**5. Replace only APIs.**

They all store one document as one unit (a pipeline, a bucket notification, a trust policy, a bucket policy), and the document only makes sense as a whole. A stage refers to artifacts from other stages, and a policy statement only means something next to the others. Replacing the whole thing keeps it consistent and gives one version number. A merge based update-pipeline would have to decide how to match stages and actions (by name or by position), what an omitted field means (keep it or delete it), how to remove a stage, what happens to runOrder and artifact names that clash, and what to do when two people change it at the same time.

**6. Why create-policy-version is not default.**

A new version is not trusted yet. The workflow it protects is: create v2 next to v1, read it back, test it (for example with the policy simulator), and only then switch the default, with v1 still there to switch back to in one call. If creating were also activating, every typo would hit every role at once, and the only way back would be another create. I saw why it matters in Exercise 4: I created v3, made it default, ran an execution and switched back to v2 in one command.

**7. Was the running code reviewed?**

outputs/lab-12-deploy-evidence.txt helps: it ties execution 192f2046 to revision :6 and the image ...:r7. The pipeline execution history helps too: it gives the source version e967a458, which I can download and compare with the git history. outputs/lab-12-image-digest.txt helps only partly, because it is a file I wrote by hand, and it has four lines for r7 with three different digests, so the tag alone proves nothing. What I would have needed at build time is the image digest and the git commit written into build-metadata.json and into the task definition (the image by digest). Then one command, describe-task-definition on the running revision, would give a digest that I could match to a reviewed commit. Here the running containers report image id 1cc93b26, and only my ledger connects that to a build.

## Section 15: keep and clean up

- I kept the KEEP column: the usms-enrolment repository with r6 and r7, revisions :5 and :6, the three stage pipeline, both v2 policies as default, the Dockerfile, .dockerignore and buildspec, the lab-12 templates, usms-ecs-watch.sh, verify-lab-12.sh, configs/lab-12.env and buildspec.yml.lab08a.
- The 5100-5104 line is not published on my machine, because the registry sidecar already serves 5100.
- Cleaned up: the probe repository was deleted by the probe, and the failed revision :7 is deregistered (Step 18 decision). There is one compose backup and it is git ignored. dist/ is git ignored. The outputs/lab-12-* files stay until my report is done.
- Exercise resources I kept: tags r7-alt and r7-local-20261204152027, usms-enrolment-tg-green, the 8080 listener and USMSCodePipelineBase v3 (not default). lab-12-cleanup.sh does not remove the target group and the listener, so I would delete those by hand at the end of the course.
- I did not run lab-12-cleanup.sh.

## Commit

- I checked git status before staging: nothing from outputs/, no zip, no dist/, no __pycache__, and no AKIA anywhere in the staged files.
- I staged only the Lab 12 files by name, including the Lab 11 app files this lab changes, and left my scratch files and the Lab 08 and Lab 09 changes out. I commit and push after reviewing the list.
