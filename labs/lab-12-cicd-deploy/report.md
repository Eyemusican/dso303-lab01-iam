# DSO303 Practical Report

**Student Name:** Tenzin Namgay
**Student ID:** 02230307
**Module:** DSO303 : Cloud Native Infrastructure
**Practical:** Lab 12 : Deploying to Amazon ECS from the Pipeline

## 1. Aim / Objective

To extend the Lab 11 pipeline so a change in the source ends as a running ECS service: build a container image, push it to a private ECR repository, derive a new task definition revision that names it, add a Deploy stage driven by imagedefinitions.json, prove the service moved, roll a bad release back by hand, and specify a blue/green deployment without claiming to have run one.

## 2. Introduction

An image is a stack of layers with a tag (a name that can move) and a digest (a hash of the content that cannot). Amazon ECR is a private registry that stores images for ECS. An ECS task definition is an append only list of revisions, and a service runs one revision. A rolling deployment starts tasks from the new revision and drains the old ones, and the circuit breaker can roll back when new tasks keep failing. The CodePipeline ECS deploy action reads imagedefinitions.json from the build artifact, copies the running task definition, changes only the image of the named container, registers that as a new revision and updates the service. To let it do that, the build role needs ECR push rights and the pipeline role needs ECS rights plus iam:PassRole for the two ECS roles. Blue/green with CodeDeploy runs the new version as a second task set behind a test listener and switches traffic only after tests pass.

## 3. Use Case

- The enrolment service has run somebody else's nginx image since Lab 04. USMS needs its own image built from its own source.
- A release should reach the running service without anyone typing update-service, and the evidence should show which image is running.
- A broken release has to be found and rolled back quickly, without losing the history of what was deployed.
- Before production traffic moves, the university may want to test a new version on its own, which is what blue/green is for.

## 4. System Architecture / Design

![Lab 12 architecture](../../diagrams/lab12-architecture.png)

The source zip from labs/lab-11-cicd/app goes to usms-pipeline-artifacts and starts usms-enrolment-pipeline. The Build stage (usms-enrolment-build, privileged, IMAGE_REPO_URI set to my repository) writes imagedefinitions.json and build-metadata.json into the artifact, and on a build with Docker it also builds and pushes the image to ECR usms-enrolment. The Deploy stage reads imagedefinitions.json and updates usms-enrolment-svc on usms-ecs-cluster, which pulls the image with usms-ecs-exec-role and runs two tasks behind usms-enrolment-alb and usms-enrolment-tg. USMSCodeBuildBase v2 adds ECR push, and USMSCodePipelineBase v2 adds the ECS calls and a PassRole for the two ECS roles. On Floci the registry is a sidecar on localhost:5100, the build image is python:3.12-slim with no Docker daemon, and the Deploy stage cannot run, so I pushed the image and registered the revision by hand from the pipeline's artifact. For blue/green I added a second target group and a test listener on 8080, but kept the service on the ECS deployment controller.

## 5. Implementation Procedure

1. I ran the prerequisite verify scripts, started Floci, read the Lab 11 readiness file, sourced Labs 01 to 11 and ran the deploy probe, which gave Path A.
2. I tried to publish the ECR port range, saw it clash with the registry sidecar, and put docker-compose.yml back.
3. I created usms-enrolment, logged Docker in with the token on standard input, wrote the Dockerfile and .dockerignore, and built and pushed r6.
4. I proved the image was in the registry through the registry API and a pull by digest, because describe-images failed.
5. I derived usms-enrolment:5 from the running revision, deployed it, found the Alpine crash loop, rebuilt on the Debian base and saw r6 serve HTTP 200.
6. I created both v2 policies, made the build project privileged with IMAGE_REPO_URI, rewrote the buildspec and checked it locally.
7. I added the Deploy stage with get, modify and put and checked the artifact chain.
8. I pushed r7, ran the pipeline, saw Deploy fail on Floci, built the artifact with the S3 fallback and deployed its image by hand as :6.
9. I ran the rollback drill with an unpushed r8 as :7, rolled back to :6 and deregistered :7.
10. I wrote the blue/green documents, configs/lab-12.env, verify-lab-12.sh and the cleanup script (not run), took the snapshot and did Exercises 1 to 5.

## 6. Results and Evidence

### 6.1 CLI Output

The screenshots are images rendered from the exact terminal output of each command I ran.

The probe found Docker, ECR and ECS, so Path A.

![Probe](../../screenshots/lab12-step03-probe.png)

The push worked, describe-images did not, and the registry API gave the same digest.

![Push](../../screenshots/lab12-step08-push.png)
![describe-images fails](../../screenshots/lab12-step09-describe.png)
![Registry API](../../screenshots/lab12-step09-registry-api.png)

The image deleted locally and pulled back by digest.

![Pull by digest](../../screenshots/lab12-step09-pull-digest.png)

Revision 5 registered, with cpu 256, memory 1024 and both roles kept from revision 4.

![Register](../../screenshots/lab12-step10-register.png)

The Alpine image crashed every task, and after the Debian rebuild r6 served HTTP 200.

![Exec format error](../../screenshots/lab12-step11-exec-format.png)
![Serving r6](../../screenshots/lab12-step11-serving.png)

The local build with eight smoke tests and an imageUri from my registry.

![Local run](../../screenshots/lab12-step14-local-run.png)

The pipeline's Deploy stage failing on Floci, and the S3 fallback build writing imagedefinitions.json for r7.

![Pipeline run](../../screenshots/lab12-step17-run.png)
![Fallback build](../../screenshots/lab12-step17-fallback-build.png)

The before and after evidence: :5 to :6, image r7, HTTP 200.

![Evidence](../../screenshots/lab12-step17-evidence.png)

Floci calling the broken r8 deployment COMPLETED while its own log shows the pull failing.

![Floci says completed](../../screenshots/lab12-step18-watch-fail.png)
![Pull 404](../../screenshots/lab12-step18-pull-404.png)

The rollback and the decision on revision 7.

![Rollback](../../screenshots/lab12-step18-rollback.png)
![Revision 7](../../screenshots/lab12-step18-yourturn.png)

The final verify run.

![Verify part 1](../../screenshots/lab12-verify-1.png)
![Verify PASS=43 FAIL=2](../../screenshots/lab12-verify-2.png)

### 6.2 Console Verification

Floci has no web console, so I checked everything with describe and get calls.

The repository and its URI from the API.

![Repository](../../screenshots/lab12-step05-ecr.png)

Both policies at v2 as default.

![CodeBuild policy v2](../../screenshots/lab12-step12-policy-v2.png)
![Pipeline policy v2](../../screenshots/lab12-step15-policy-v2.png)

The build project with privilegedMode and IMAGE_REPO_URI.

![Privileged](../../screenshots/lab12-step13-privileged.png)

The three stage pipeline and its artifact chain.

![Deploy stage](../../screenshots/lab12-step16-deploy-stage.png)

The blue/green documents, validated but not run.

![Blue/green](../../screenshots/lab12-step19-bluegreen.png)

configs/lab-12.env with 26 populated values.

![lab-12.env](../../screenshots/lab12-step20-env.png)

The snapshot and the state after the restart.

![Snapshot](../../screenshots/lab12-section16-snapshot.png)

## 7. Analysis and Discussion

I achieved what the lab asked, with the Floci limits written down. My image is in a private registry and proved there by digest, two revisions were derived with one field changed, the service runs r7 and answers HTTP 200, both policies have a v2, the pipeline has its Deploy stage, a bad release was rolled back by naming the old revision, and the blue/green documents are written and checked. verify-lab-12.sh ended at PASS=43 FAIL=2, and both failures are the describe-images known issue.

Floci 2.0.1 helped more than in Lab 11, because it really pushes, pulls and runs containers. That is how I could see the service serve my release. The other side is that its ECS API often said more than it did. The watcher said settled while every new task crashed, and the r8 deployment was reported COMPLETED with running 2 while the registry was answering 404 and the old tasks kept running. Events were always None, so the only truth was the running containers and Floci's own log. What I observed: the push and pull by digest, the revisions, the service running my image and serving the release, the crash and the failed pull, the manual rollback, and the policy versions. What I only recorded: the ECS deploy action itself (provider not available), the circuit breaker, tag immutability, IAM enforcement and blue/green.

Some problems were my machine. Publishing the port range clashed with the registry sidecar, Alpine images do not run on my Docker Desktop, and Git Bash rewrote "/" in a health check path. My revision numbers are two higher than the page because Lab 04 already used :3 and :4, so I also changed the cleanup script to not remove Lab 04's revisions.

The biggest lesson was the tag. r7 was pushed four times and pointed at three different images in one afternoon while revision 6 kept saying :r7, and nothing in ECS changed. Only my ledger and the container's image id knew what was really running.

## 8. Reflection

**What did I learn?** I learned the difference between a tag and a digest in practice, how the deploy action copies the running task definition and changes only the image, why the pipeline needs a second PassRole, why policy versions are created first and made default later, and that a rollback is just pointing the service at an older revision.

**What challenges did I face?** Floci reporting success for deployments that had failed, the Alpine crash loop that stopped 150 tasks in a few minutes, and the port clash that stopped Floci in Step 4.

**How would I apply this in the real world?** For USMS I would pin images by digest in the task definition, make tags immutable with a unique tag per build, record the digest and commit in build-metadata.json, add a health check and load balancer alarms so the circuit breaker and rollback have a real signal, and scope RegisterTaskDefinition to the family with a non privileged condition as in Exercise 4.

**What would I like to explore next?** A real blue/green deployment with CodeDeploy and a test listener, image signing, and the CloudFormation lab that turns this whole pipeline into a template.

## 9. Conclusion

The objectives of this lab were achieved. I built and pushed my own image, derived and deployed revisions that run it, extended the pipeline with a Deploy stage, rolled a broken release back and wrote the blue/green design. Where Floci could not deploy or reported success it had not earned, I said so and checked the running containers instead.

I now see a deployment as a chain from a source version to the bytes a container runs, and I know which links in that chain a moving tag can break. That matters for USMS, because the service that handles enrolment has to run exactly the code that was reviewed.

## 10. Appendix

- Exercises: [exercises.md](exercises.md)
- Notes and review questions: [../../notes/lab-12-notes.md](../../notes/lab-12-notes.md)
- App changes: [../lab-11-cicd/app/Dockerfile](../lab-11-cicd/app/Dockerfile), [../lab-11-cicd/app/buildspec.yml](../lab-11-cicd/app/buildspec.yml)
- Policies: [../../policies/usms-codebuild-policy-v2.json](../../policies/usms-codebuild-policy-v2.json), [../../policies/usms-codepipeline-policy-v2.json](../../policies/usms-codepipeline-policy-v2.json), [../../policies/usms-codepipeline-policy-v3.json](../../policies/usms-codepipeline-policy-v3.json)
- Templates: [../../templates/](../../templates/) (lab-12-*)
- Config: [../../configs/lab-12.env](../../configs/lab-12.env)
- Scripts: [../../scripts/utilities/verify-lab-12.sh](../../scripts/utilities/verify-lab-12.sh), [../../scripts/utilities/deploy-support-probe.sh](../../scripts/utilities/deploy-support-probe.sh), [../../scripts/utilities/usms-ecs-watch.sh](../../scripts/utilities/usms-ecs-watch.sh), [../../scripts/cleanup/lab-12-cleanup.sh](../../scripts/cleanup/lab-12-cleanup.sh)
