# Lab 12 Exercises

Tenzin Namgay, DSO303. Done on Floci 2.0.1 in Git Bash. Floci limitations are written where they happened.

## Exercise 1: a second base image, and a smaller one

**Task:** rebuild the enrolment image on public.ecr.aws/nginx/nginx:stable-alpine, push it as r7-alt without changing VERSION or deploying it, and compare the sizes and layer counts from the registry.

**What I did:**

- VERSION stayed r7. I swapped only the FROM line through sed into docker build -f -, so the committed Dockerfile was not touched. The build gave sha256:c8af7ca9..., and the push of r7-alt worked. The registry tag list then showed r7, r6 and r7-alt.
- describe-images printed nothing for r7-alt (the Floci 2.0.1 known issue), so I read the sizes from the registry's own manifests with a small python script (outputs/lab-12-registry-size.py). It follows the image index to the amd64 manifest and adds up the layer and config sizes.

Result:

| Tag | Base | Registry (compressed) | Layers | Local daemon (uncompressed) |
|---|---|---|---|---|
| r7 | public.ecr.aws/nginx/nginx:stable (Debian) | 64.2 MB | 8 | 239 MB |
| r7-alt | public.ecr.aws/nginx/nginx:stable-alpine | 26.1 MB | 9 | 92.8 MB |

The registry stores each layer gzip compressed, and the daemon reports the unpacked size on disk, which is most of the difference between the two columns. The rest is the base: Debian brings glibc, apt and a full set of shared libraries, while Alpine uses musl and busybox, so the Alpine image is much smaller even with one more layer. My own COPY dist/ layer only holds the five dist files, each under 300 bytes in Step 14's ls -l, so almost all of the size is the base image. Note for this laptop: the Alpine image cannot run here (exec format error, Step 11), so r7-alt only makes sense on a machine where Alpine works, which is why the exercise ends at the registry.

![Ex1 build](../../screenshots/lab12-ex1-build.png)
![Ex1 sizes](../../screenshots/lab12-ex1-sizes.png)

## Exercise 2: argue for immutable tags, then implement it

**Task:** set the repository to IMMUTABLE with put-image-tag-mutability, try to push r7 again, change the buildspec so a build can never collide with an existing tag, and decide the final mutability.

**What I did:**

- put-image-tag-mutability returned IMMUTABLE. To really test it, the second r7 had to be different content, so I rebuilt dist/ (a new builtAt) and pushed it as r7.
- Floci limitation: the push was accepted. r7 moved from sha256:1cc93b26... to sha256:13c1f177.... On real ECR this push fails with ImageTagAlreadyExistsException. The setting is stored but the registry sidecar does not enforce it. I recorded both r7 lines in outputs/lab-12-image-digest.txt.
- Buildspec change: the build phase now sets IMAGE_TAG="$USMS_RELEASE-${CODEBUILD_BUILD_NUMBER:-local}-$(date -u +%Y%m%d%H%M%S)" and uses it for docker build, docker push, imagedefinitions.json and the imageUri in build-metadata.json (4 references). CodeBuild sets CODEBUILD_BUILD_NUMBER, and the local runner does not, so the fallback is "local" plus the UTC time.
- Local test with IMAGE_REPO_URI set: the tag was r7-local-20261204152027, the push worked into the IMMUTABLE repository, the eighth smoke test passed and imagedefinitions.json named that unique tag.
- Final decision: I set it back to MUTABLE. Exercise 5 has to retag r7, and the verify script does not check this field, so a later lab would only find out by surprise.

What immutable tags buy: a tag means one image forever, so a task definition that names r7 always starts the bytes that were tested, and a rollback by tag is safe. What they cost: every build needs a new tag name, so the tag no longer equals the release in VERSION, you cannot fix a bad image under the same name, and old tags pile up until a lifecycle policy removes them.

![Ex2 immutable](../../screenshots/lab12-ex2-immutable.png)
![Ex2 unique tag](../../screenshots/lab12-ex2-unique-tag.png)

## Exercise 3: build the blue/green scaffolding

**Task:** create usms-enrolment-tg-green with Lab 05's target group settings and a test listener on port 8080 of usms-enrolment-alb, then put the real listener ARNs into the deployment group document so it has no angle bracket placeholders left.

**What I did:**

- I read Lab 05's target group and its VPC with describe-target-groups inside the create command instead of copying them. The green group got the same settings: ip, HTTP 80, health check / on the traffic port, matcher 200, interval 30 and healthy threshold 2, as lab12-ex3-path-fix shows for both groups.
- create-target-group made usms-enrolment-tg-green with those settings, and create-listener added port 8080 forwarding to it. describe-listeners shows port 80 to usms-enrolment-tg and port 8080 to usms-enrolment-tg-green.
- Problem: the new group's health check path came out as "C:/Program Files/Git/". Git Bash had rewritten the argument "/" as a Windows path. I fixed it with modify-target-group, putting MSYS_NO_PATHCONV=1 in front of that one command, and both groups now show path /.
- A python script looked up the port 80 and port 8080 listener ARNs and wrote them into templates/lab-12-codedeploy-deployment-group.json. It is valid JSON and grep found 0 angle brackets. The appspec's <TASK_DEFINITION> stays, because CodeDeploy fills that in at deploy time.
- The service's deploymentController is still ECS. I did not change it.

On real AWS the ALB security group would also need port 8080 open from the testers, and CodeDeploy would still need its role, the application and the service recreated with the CODE_DEPLOY controller.

![Ex3 green group and listener](../../screenshots/lab12-ex3-green.png)
![Ex3 path fix](../../screenshots/lab12-ex3-path-fix.png)
![Ex3 document](../../screenshots/lab12-ex3-document.png)

## Exercise 4: close the hole in the pipeline policy

**Task:** describe the worst thing a compromised pipeline role can do with v2, then write a v3 that closes it or argue that IAM alone cannot.

The attack: v2 lets the pipeline role register any task definition (Resource "*"), pass usms-ecs-task-role to ECS, and update usms-enrolment-svc. Someone with the role registers a revision in the usms-enrolment family with their own image, or the normal image with a different command, and the same usms-ecs-task-role, then runs update-service. The service starts it and the code runs with USMSStudentDataReadWrite, which allows GetObject, PutObject and DeleteObject on usms-student-data/*, so they can copy or change every student record. PassRole does not stop it, because passing that role is exactly what the deploy needs.

**What I did:**

- I checked the AWS Service Authorization Reference for Amazon ECS (docs.aws.amazon.com/service-authorization/latest/reference/list_amazonelasticcontainerservice.html). ecs:RegisterTaskDefinition has the resource type task-definition and the condition keys aws:RequestTag, aws:ResourceTag, aws:TagKeys, ecs:compute-compatibility, ecs:privileged, ecs:ResourceTag, ecs:task-cpu and ecs:task-memory. None of them is about the image, the command or the task role.
- I wrote policies/usms-codepipeline-policy-v3.json from v2 and split the task definition statement in two: DescribeTaskDefinition and ListTaskDefinitions stay on "*", and RegisterTaskDefinition is only allowed on arn:aws:ecs:us-east-1:000000000000:task-definition/usms-enrolment:* with the condition Bool ecs:privileged false. The other five statements are unchanged.
- create-policy-version made v3 the default. I ran an execution: Source and Build completed and Deploy failed with the known "Provider ECS is not available in Floci CodePipeline", the same as with v2. Floci does not enforce IAM, so this run only shows v3 did not change how the pipeline behaves here, not that real AWS would allow every call.
- I set v2 back as the default, because this course's verify script and later labs check for v2. On real AWS I would keep v3.

My answer: v3 closes the smaller holes. The role can no longer create other families, and it can never register a privileged container. The main attack is still open, because no IAM condition can say "only this image" or "only this command". The control has to sit somewhere else: an ECR repository policy so only usms-codebuild-role can push, images pinned by digest and signed with a check before deploy (or a deploy step that compares the new revision with the old one and rejects anything but an image change), a smaller task role so a deploy role cannot reach all student data, and an alert on RegisterTaskDefinition calls that do not come from a pipeline execution.

![Ex4 the hole](../../screenshots/lab12-ex4-hole.png)
![Ex4 v3 and execution](../../screenshots/lab12-ex4-v3.png)
![Ex4 v3 statement](../../screenshots/lab12-ex4-v3-statement.png)

## Exercise 5: prove a release end to end, for an auditor

**Task:** write outputs/lab-12-release-evidence.md that traces r7 from the source to the running service with command output only, then retag r7 to a different image, record it as a second ledger line and say what the document can and cannot still prove.

**What I did:**

- outputs/lab-12-evidence-gen.sh runs each command and writes the command and its output into the document. It has 15 commands in the end.
- The chain: source version e967a458-000b-428e-9b46-5399d78ec873 (downloaded, VERSION says r7), pipeline execution 192f2046-6fc8-441b-93f1-abc07d451994 (Source revision e967a458...), build usms-enrolment-build:2 (SUCCEEDED, build-metadata.json release r7 with imageUri ...:r7), image digest sha256:1cc93b26... (ledger line from the push), revision arn:...:task-definition/usms-enrolment:6 naming ...:r7, and the service on that same revision.
- The document already showed a broken link before the retag: the running containers report image id sha256:1cc93b26..., but the r7 tag in the registry answered 13c1f177..., because of my Exercise 2 push.
- Deliberate retag: I tagged the r7-alt image as r7 and pushed it. r7 then answered c8af7ca9..., the same as r7-alt. The ledger now has a third r7 line marked as the deliberate retag. I did not deploy it: the service stayed on :6 and the containers kept running 1cc93b26.
- Afterwards I pushed the Debian r7 build (13c1f177) back to the tag and logged that as a fourth line. The Alpine image crashes on this laptop, and revision 6 would pull whatever r7 means at the next task start. It did restart later, in the Section 16 snapshot, and came up fine.

What the document can and cannot prove: it can link a source version to an execution, a build, a release number, a revision and the service, and it can show which bytes run right now through the container's image id. It cannot prove which bytes revision 6 will start next time, because the revision names a tag and the tag moved three times with no change to the task definition or the service. The digest at build time lives only in my hand written ledger, since build-metadata.json does not record it. That is the link a mutable tag breaks.

![Ex5 evidence](../../screenshots/lab12-ex5-evidence.png)
![Ex5 retag](../../screenshots/lab12-ex5-retag.png)
![Ex5 after the retag](../../screenshots/lab12-ex5-after-retag.png)
