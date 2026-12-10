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
