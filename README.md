# Incident Tracker DevOps Lab

A Java and Spring Boot API that demonstrates a release from GitHub to a local Kubernetes staging environment. Jenkins runs automated tests, archives the tested JAR, builds a Docker image tagged with the Git commit, publishes it to Docker Hub, and deploys it to minikube. A smoke test checks the live API after the rollout.

The API returns one sample incident. The project focuses on testing, packaging, deployment, and recovery.

## What I verified

| Evidence | Result |
|---|---|
| Jenkins build #15 | `Finished: SUCCESS` |
| Published image | `docker.io/sandy190503/incident-tracker:58db9137a756` |
| Kubernetes rollout | `deployment "incident-api" successfully rolled out` |
| Incident endpoint | Returned the sample incident with status `OPEN` |
| Health endpoint | Reported `UP` |

Build #15 ran on a local Jenkins instance. Its console recorded the same image tag at publish and after the staging smoke checks. See the [rollback drill](docs/incident-report.md) for the simulated deployment failure and recovery.

## How the pipeline works

```text
GitHub main
    → Jenkins polls for changes and checks out the commit
    → Maven runs tests and packages the JAR
    → Jenkins records JUnit results and archives the JAR
    → Ubuntu Jenkins agent builds and publishes a SHA-tagged Docker image
    → minikube loads the same image and rolls out the staging Deployment
    → HTTP smoke checks verify the API through its Kubernetes Service
```

The Jenkins controller runs in Docker. The build agent runs in Ubuntu on WSL with access to Docker and minikube. The deployment script loads the agent’s local copy of the published image into minikube, which allows this lab to use a private Docker Hub repository. The cluster and controller run locally.

## Prerequisites

- Windows with Ubuntu on WSL 2. Run the commands below in Ubuntu as your normal user.
- Git, `curl`, and Java 21. The project uses the Maven Wrapper included in the repo.
- Docker running and accessible from Ubuntu. `docker version` should show both Client and Server.
- minikube installed in Ubuntu. The guide uses `minikube kubectl --` to run Kubernetes commands.
- For the full pipeline, a GitHub repository you can push to and a Docker Hub repository you can publish to.

This guide uses port `8080` for Spring Boot, `8082` for the standalone Docker container, `8084` for manual Kubernetes testing, and `8090` for Jenkins. The automated smoke test selects an available port.

## 1. Clone and verify the application

```bash
git clone https://github.com/Sandeep-omm/incident-tracker-devops.git
cd incident-tracker-devops
java -version
sh ./mvnw clean verify
```

Expect `BUILD SUCCESS`. The controller test checks the sample incident, and the generated application test checks that the Spring context starts. Maven writes test reports to `target/surefire-reports/`.

Start the app:

```bash
sh ./mvnw spring-boot:run
```

Leave that terminal open. In a second Ubuntu terminal:

```bash
curl -fsS http://127.0.0.1:8080/incidents
curl -fsS http://127.0.0.1:8080/actuator/health
```

The first request returns `[{"id":1,"title":"Example incident","status":"OPEN"}]`. The second response contains `"status":"UP"`. Press **Ctrl+C** in the app terminal to stop it.

## 2. Build and run the Docker image

From the repository root:

```bash
docker build -t incident-tracker:local .
docker run --rm -d --name incident-api -p 127.0.0.1:8082:8080 incident-tracker:local
docker logs -f incident-api
```

The Dockerfile builds the Java application in one stage and copies the runnable JAR into a Java runtime image. Wait for Spring Boot to start, then press **Ctrl+C** to leave the log viewer. The container stays running.

```bash
curl -fsS http://127.0.0.1:8082/incidents
curl -fsS http://127.0.0.1:8082/actuator/health
docker stop incident-api
```

## 3. Bootstrap Kubernetes staging

Start minikube and confirm its node reaches `Ready`:

```bash
minikube start --driver=docker
minikube kubectl -- get nodes
```

Load the image you built in Step 2. Create the namespace if it doesn’t already exist, then apply the manifest on a fresh lab cluster:

```bash
minikube image load incident-tracker:local
minikube kubectl -- create namespace staging
minikube kubectl -- -n staging apply -f k8s/app.yaml
minikube kubectl -- -n staging rollout status deployment/incident-api --timeout=120s
minikube kubectl -- -n staging get pods
```

Expect two pods showing `1/1 Running`. The Deployment maintains two replicas. The readiness probe tells Kubernetes when a pod can receive Service traffic. The Service selects the API pods through their labels.

The manifest bootstraps the Deployment with `incident-tracker:local`. After Jenkins deploys a registry tag, reapplying this bootstrap manifest can switch the Deployment back to the local image.

To test through the Service, run:

```bash
minikube kubectl -- -n staging port-forward service/incident-api 8084:8080
```

Keep that terminal open. In another terminal:

```bash
curl -fsS http://127.0.0.1:8084/incidents
curl -fsS http://127.0.0.1:8084/actuator/health
```

## 4. Start Jenkins and connect the Ubuntu agent

Create the controller once. If you already have a container named `devops-jenkins`, use `docker start devops-jenkins` when it is stopped.

```bash
docker run -d --name devops-jenkins -p 127.0.0.1:8090:8080 -v devops-jenkins-home:/var/jenkins_home jenkins/jenkins:lts-jdk21
```

Open [local Jenkins](http://localhost:8090). For first-time setup, retrieve the unlock password with the command below, paste it into Jenkins, install the suggested plugins, and create your admin user.

```bash
docker exec devops-jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

In Ubuntu, create the agent directory, print its absolute path, and download the agent:

```bash
mkdir -p "$HOME/jenkins-agent"
cd "$HOME/jenkins-agent"
realpath .
curl -fsSLo agent.jar http://localhost:8090/jnlpJars/agent.jar
```

Under **Manage Jenkins → Nodes → New Node**, create a **Permanent Agent**:

| Setting | Value |
|---|---|
| Name | `ubuntu-docker-2` |
| Executors | `1` |
| Remote root directory | The absolute path printed by `realpath .`, for example `/home/sandeep/jenkins-agent` |
| Labels | `docker-lab` |
| Usage | Only build jobs with matching label expressions |
| Launch method | Launch agent by connecting it to the controller |

Save the agent in Jenkins, open its node page, and copy its secret. Run the next line and paste the value at the hidden prompt:

```bash
read -rsp 'Jenkins agent secret: ' agent_secret; printf '\n'; (umask 077; printf '%s' "$agent_secret" > agent.secret); unset agent_secret
```

Start the agent and keep the terminal open:

```bash
java -jar agent.jar -url http://localhost:8090/ -secret @agent.secret -name ubuntu-docker-2 -webSocket -workDir "$HOME/jenkins-agent"
```

Expect `Connected` and an online node in Jenkins. Keep agent secrets and registry tokens out of Git, screenshots, and shared logs.

## 5. Configure publishing and the Jenkins job

1. To reproduce publishing under your own account, fork or copy the repository, then create an `incident-tracker` repository in your Docker Hub account. In your copy of `Jenkinsfile`, set `IMAGE_REPO` to `docker.io/YOUR-DOCKERHUB-USERNAME/incident-tracker` and push the change to `main`.
2. Create a Docker Hub token with read and write access. In Jenkins, go to **Manage Jenkins → Credentials → System → Global credentials → Add Credentials**. Choose **Username with password**, enter your Docker Hub username and token, and set the ID to `docker-hub-push`.
3. In Jenkins, choose **New Item → Pipeline** and name the job `incident-tracker-ci`.
4. Set **Definition** to **Pipeline script from SCM**, **SCM** to **Git**, and **Repository URL** to the HTTPS URL of your repo. For a private repo, select a Jenkins checkout credential with repository read access.
5. Set **Branch Specifier** to `*/main` and **Script Path** to `Jenkinsfile`. Save, then click **Build Now**. Keep minikube and the Ubuntu agent running.
6. Confirm Jenkins ran on `ubuntu-docker-2`, recorded the JUnit results, archived the JAR, published the commit tag, and successfully rolled out `incident-api`. Verify that the tag in `Staging smoke checks passed` matches the `Published` line.

The first run loads the `pollSCM` trigger. To verify it, push a small commit to `main` and wait a few minutes. Check that the next build says `Started by an SCM change`.

Check the image and replica status from Ubuntu:

```bash
minikube kubectl -- -n staging get deployment incident-api -o 'custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image'
```

## 6. Rehearse a failed rollout and recovery

Use the local `staging` namespace. Let any ongoing Jenkins deployment finish before starting the drill. Record the current healthy revision:

```bash
minikube kubectl -- -n staging rollout history deployment/incident-api
```

Change the live readiness probe to a path that returns an error:

```bash
minikube kubectl -- -n staging patch deployment incident-api -p '{"spec":{"template":{"spec":{"containers":[{"name":"api","readinessProbe":{"httpGet":{"path":"/wrong-health-path","port":8080}}}]}}}}'
minikube kubectl -- -n staging rollout status deployment/incident-api --timeout=45s
minikube kubectl -- -n staging get pods
```

The rollout should time out. Inspect a new `0/1` pod with `minikube kubectl -- -n staging describe pod POD_NAME` and look for `Readiness probe failed` under **Events**.

Replace `HEALTHY_REVISION` with the revision number you recorded:

```bash
minikube kubectl -- -n staging rollout undo deployment/incident-api --to-revision=HEALTHY_REVISION
minikube kubectl -- -n staging rollout status deployment/incident-api --timeout=120s
minikube kubectl -- -n staging get pods
```

Confirm two ready replicas, then repeat the Service smoke checks from Step 3. Restart the port-forward if it disconnected during rollout. [Kubernetes rollback documentation](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/#rolling-back-a-deployment)

## Troubleshooting

| Symptom | What to check |
|---|---|
| `docker: executable file not found` in Jenkins | Check the console for `Running on ubuntu-docker-2`. Verify the node is online with label `docker-lab` and run `docker version` from its Ubuntu environment. |
| Docker Hub push denied | Verify the namespace in `IMAGE_REPO`, the `docker-hub-push` credential ID, and token write permissions. |
| `ErrImagePull` or `ImagePullBackOff` | Check the exact Deployment tag and run `minikube image ls`. Confirm the deployment script loaded the matching image. |
| Rollout times out | Use `get pods`, `describe pod`, and `logs` in the `staging` namespace. Check readiness events and application startup output. |
| Local port already in use | Change the left-hand port in the port-forward, for example `8085:8080`, and use it in the next `curl`. |

## Repository map

| Path | Purpose |
|---|---|
| `src/` | Java API and tests |
| `pom.xml`, `mvnw` | Maven build and wrapper |
| `Jenkinsfile` | Test, package, publish, and deployment pipeline |
| `Dockerfile`, `.dockerignore` | Container build and build context exclusions |
| `k8s/app.yaml` | Kubernetes Deployment and Service |
| `scripts/deploy-staging.sh` | Image load, rollout, and HTTP smoke checks |
| `docs/incident-report.md` | Rollback exercise and recovery evidence |
