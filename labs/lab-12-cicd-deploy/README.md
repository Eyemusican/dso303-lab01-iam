# Lab 12: Deploying to Amazon ECS from the Pipeline

Tenzin Namgay (02230307), DSO303

## Where to find everything

- Report: [report.md](report.md)
- Exercises 1 to 5: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-12-notes.md](../../notes/lab-12-notes.md)
- My Step 12 policy draft: [../../notes/lab-12-my-pipeline-policy.json](../../notes/lab-12-my-pipeline-policy.json)
- Screenshots: [../../screenshots/](../../screenshots/) (all files start with lab12-)
- Architecture diagram: [../../diagrams/lab12-architecture.png](../../diagrams/lab12-architecture.png)

## Result

I gave the enrolment service a real image: built from the Lab 11 source tree, pushed to a private ECR repository, deployed to usms-enrolment-svc and rolled back by hand when a release pointed at a missing image.

- Registry: usms-enrolment, MUTABLE, scanOnPush on, URI read from the API. The image was pushed, deleted locally and pulled back by digest.
- Task definitions: usms-enrolment:5 (r6) and :6 (r7), both made with describe, strip and register, keeping cpu 256, memory 1024, both roles and awslogs. My revision numbers are two higher than the page because Lab 04 already used :3 and :4.
- Running: both tasks run :6 with r7 and the container port answers HTTP 200 with "release: r7".
- IAM: USMSCodeBuildBase v2 (ECR push) and USMSCodePipelineBase v2 (ECS deploy and a second PassRole), both default.
- Pipeline: Source, Build, Deploy, added with get, modify and put. On Floci the Deploy stage cannot run, so I deployed the build artifact's image by hand.
- Rollback drill: an r8 that was never pushed went to revision :7, Floci even reported it COMPLETED, I rolled back to :6 and deregistered :7.
- verify-lab-12.sh: PASS=43 FAIL=2. Both failures are the describe-images known issue (see below).
- I wrote the cleanup script but did not run it. The Section 13.1 assessment is done in class and is not part of this folder.

## Files in this lab

- [../lab-11-cicd/app/Dockerfile](../lab-11-cicd/app/Dockerfile) (Debian nginx base instead of Alpine, see below)
- [../lab-11-cicd/app/.dockerignore](../lab-11-cicd/app/.dockerignore)
- [../lab-11-cicd/app/buildspec.yml](../lab-11-cicd/app/buildspec.yml) (the page's Step 14 version, plus the Exercise 2 unique tag) and [../lab-11-cicd/app/buildspec.yml.lab08a](../lab-11-cicd/app/buildspec.yml.lab08a) (the Lab 11 version)
- [../lab-11-cicd/app/VERSION](../lab-11-cicd/app/VERSION) (r7)
- [../../policies/usms-codebuild-policy-v2.json](../../policies/usms-codebuild-policy-v2.json)
- [../../policies/usms-codepipeline-policy-v2.json](../../policies/usms-codepipeline-policy-v2.json)
- [../../policies/usms-codepipeline-policy-v3.json](../../policies/usms-codepipeline-policy-v3.json) (Exercise 4)
- [../../templates/lab-12-taskdef-v3.json](../../templates/lab-12-taskdef-v3.json) (became usms-enrolment:5 on my machine)
- [../../templates/lab-12-codebuild-update.json](../../templates/lab-12-codebuild-update.json)
- [../../templates/lab-12-pipeline.json](../../templates/lab-12-pipeline.json)
- [../../templates/lab-12-appspec.yaml](../../templates/lab-12-appspec.yaml)
- [../../templates/lab-12-codedeploy-deployment-group.json](../../templates/lab-12-codedeploy-deployment-group.json) (real listener ARNs after Exercise 3)
- [../../configs/lab-12.env](../../configs/lab-12.env) (26 exports, no secrets)
- [../../scripts/utilities/deploy-support-probe.sh](../../scripts/utilities/deploy-support-probe.sh)
- [../../scripts/utilities/usms-ecs-watch.sh](../../scripts/utilities/usms-ecs-watch.sh)
- [../../scripts/utilities/verify-lab-12.sh](../../scripts/utilities/verify-lab-12.sh)
- [../../scripts/cleanup/lab-12-cleanup.sh](../../scripts/cleanup/lab-12-cleanup.sh) (written, not run)
- [../../.gitignore](../../.gitignore) (docker-compose.yml.bak-* added)

## Floci support path

The Step 3 probe said Path A: Docker, ECR and ECS all work, and CodeDeploy answered too. Floci 2.0.1 pushes and pulls real images and runs real ECS tasks, but its pipeline cannot deploy and several ECS fields are only stored.

What did not work and what I did instead:

- Uncommenting 5100-5104 in docker-compose.yml made Floci fail to start, because the ECR registry sidecar already publishes port 5100. I put the file back from the Step 4 backup, so docker-compose.yml is unchanged.
- describe-images fails with ImageNotFoundException even though push and pull work (Known Issues). I read digests and tags from the registry API at localhost:5100. This is the two verify failures.
- Alpine based nginx images crash with "exec format error" on my Docker Desktop, as in Lab 04, so the Dockerfile uses public.ecr.aws/nginx/nginx:stable.
- The CodeBuild image stays python:3.12-slim (the Lab 11 known issue), and it has no Docker daemon, so I pushed r7 by hand before the pipeline run, as the page says to.
- The Deploy stage fails with "Provider ECS is not available in Floci CodePipeline". I used the Lab 11 S3 source fallback to get a real build artifact, then the Known Issues alternative: registered the artifact's image as a new revision, updated the service and checked an HTTP response.
- ECS reported deployments as settled and COMPLETED while the tasks were crashing or could not pull, and the service events were always None. Floci's own log showed the real errors, and I always checked the running containers.
- The circuit breaker and image tag immutability are stored but not enforced.
- Git Bash rewrote "/" into a Windows path for the green target group's health check, and Windows output adds \r. I fixed both the same way as in Lab 11.
- floci snapshot save returned HTTP 400, so I used the tar fallback.
- verify-lab-12.sh failed no secret is tracked on outputs/.gitkeep, as in Labs 10 and 11, and I fixed it the same way.
- verify-lab-11.sh now fails "pipeline has 2 stages", which Known Issues expects after the Deploy stage is added.
- The screenshots in this lab are images rendered from the exact terminal output of each command I ran; the raw text is kept in outputs/lab-12-shots/.
