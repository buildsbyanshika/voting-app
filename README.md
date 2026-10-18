# 🗳️ Voting App: Docker → Kubernetes → Helm

A production-style DevOps project built on top of Docker's open-source [example voting app](https://github.com/dockersamples/example-voting-app). The goal is to take a simple multi-language application and run it the way a real team would: containerised, tested locally, orchestrated with Kubernetes, packaged with Helm, and prepared for multiple environments and cloud deployment.

> **Status:** local containers, Kubernetes (Minikube) and Helm are complete. Cloud (Azure), CI/CD and GitOps are on the roadmap.

---

## 📑 Table of Contents

- [Architecture](#-architecture)
- [Tech Stack](#-tech-stack)
- [Repository Structure](#-repository-structure)
- [Prerequisites](#-prerequisites)
- [Quick Start with Docker Compose](#-quick-start-with-docker-compose)
- [Run on Kubernetes (Minikube)](#-run-on-kubernetes-minikube)
- [Deploy with Helm](#-deploy-with-helm)
- [Environments](#-environments)
- [Security and Reliability Features](#-security-and-reliability-features)
- [Git Workflow](#-git-workflow)
- [Troubleshooting](#-troubleshooting)
- [Roadmap](#-roadmap)
- [Credits](#-credits)

---

## 🏗️ Architecture

<img width="860" height="800" alt="architecture voting_app" src="https://github.com/user-attachments/assets/dea53d0d-4394-4a52-890c-0812dbbd0227" />


```mermaid
flowchart LR
    User([User]) -->|vote| Vote["vote<br/>Python Flask"]
    Vote -->|push vote| Redis[("Redis")]
    Redis -->|pop vote| Worker["worker<br/>.NET"]
    Worker -->|store vote| DB[("PostgreSQL")]
    DB -->|read totals| Result["result<br/>Node.js"]
    Result -->|live results| User2([User])
```

| Service | Language | Purpose | Container port |
|---|---|---|---|
| `vote` | Python (Flask + gunicorn) | Web page where users cast a vote | 8000 |
| `worker` | .NET | Moves votes from Redis into PostgreSQL | none (no inbound traffic) |
| `result` | Node.js (Express + socket.io) | Shows live results | 8000 |
| `redis` | Redis (public image) | Queue for incoming votes | 6379 |
| `db` | PostgreSQL (public image) | Persistent storage for votes | 5432 |

> The application code connects to the hostnames `redis` and `db`, so the Compose and Kubernetes services use exactly those names.

---

## 🧰 Tech Stack

- **Containers:** Docker, Docker Buildx (multi-architecture images)
- **Local orchestration:** Docker Compose
- **Kubernetes:** Minikube, `kubectl`
- **Packaging:** Helm
- **Registry:** Docker Hub (private repositories for the three app images)
- **Version control:** Git and GitHub (feature, develop and main branches)

---

## 📁 Repository Structure

```text
voting-app/
├── vote/                    # Flask app + Dockerfile
├── worker/                  # .NET worker + Dockerfile
├── result/                  # Node.js app + Dockerfile
├── docker-compose.yml       # Local stack (3 private images + redis + postgres)
├── .env.example             # Template for local variables (copy to .env)
├── k8s/
│   └── base/                # Raw Kubernetes manifests
│       ├── namespace.yaml
│       ├── configmap.yaml
│       ├── postgres.yaml
│       ├── redis.yaml
│       ├── vote.yaml
│       ├── result.yaml
│       ├── worker.yaml
│       ├── ingress.yaml
│       ├── hpa-pdb.yaml
│       └── networkpolicy.yaml
└── helm/
    └── voting/              # Helm chart
        ├── Chart.yaml
        ├── values.yaml
        ├── values-dev.yaml
        ├── values-staging.yaml
        ├── values-prod.yaml
        └── templates/
```

---

## ✅ Prerequisites

| Tool | Used for |
|---|---|
| [Git](https://git-scm.com/) | Source control |
| [Docker Desktop](https://www.docker.com/products/docker-desktop/) (Windows/macOS) or Docker Engine (Linux) | Building and running containers |
| [Minikube](https://minikube.sigs.k8s.io/) | Local Kubernetes cluster |
| [kubectl](https://kubernetes.io/docs/tasks/tools/) | Talking to Kubernetes |
| [Helm](https://helm.sh/docs/intro/install/) | Deploying the chart |
| A Docker Hub account | Hosting the images |

The images are built for both `linux/amd64` and `linux/arm64`, so the project runs on Windows, Linux, macOS (including Apple Silicon) and ARM devices.

**Memory note:** Minikube runs inside Docker, so it can only use what Docker Desktop has free. `--memory=2800` is enough for this app on a small machine. Stop Docker Compose before starting Minikube.

---

## 🐳 Quick Start with Docker Compose

Use this first to confirm the application works before moving to Kubernetes.

**1. Clone and configure**

```bash
git clone https://github.com/buildsbyanshika/voting-app.git
cd voting-app
cp .env.example .env        # Windows PowerShell: Copy-Item .env.example .env
```

Edit `.env`:

```env
HUB_USER=dockerhub-username
TAG=1.0.1
POSTGRES_USER=postgres
POSTGRES_PASSWORD=postgres
```

**2. Build and push the images (once)**

```bash
docker login
docker buildx create --name multiarch --use --bootstrap

docker buildx build --platform linux/amd64,linux/arm64 -t <HUB_USER>/voting-vote:1.0.1   --push ./vote
docker buildx build --platform linux/amd64,linux/arm64 -t <HUB_USER>/voting-result:1.0.1 --push ./result
docker buildx build --platform linux/amd64,linux/arm64 -t <HUB_USER>/voting-worker:1.0.1 --push ./worker
```

**3. Run the stack**

```bash
docker compose pull
docker compose up -d
docker compose ps
```

**4. Open the app**

| Page | URL |
|---|---|
| Vote | http://localhost:5000 |
| Result | http://localhost:5001 |

**5. Stop**

```bash
docker compose down          # keep data
docker compose down -v       # also delete the database volume
```

**Acceptance checklist before Kubernetes:**

- [ ] A vote is accepted on the vote page
- [ ] The result page updates within a few seconds
- [ ] `docker compose logs worker` shows votes being processed
- [ ] Votes survive `docker compose down` followed by `up -d`

---

## ☸️ Run on Kubernetes (Minikube)

**1. Start the cluster**

```bash
minikube start --driver=docker --cpus=2 --memory=2800
minikube addons enable ingress
kubectl get nodes
```

**2. Create the namespace and secrets**

Secrets are created from the command line and are never committed to Git.

```bash
kubectl apply -f k8s/base/namespace.yaml

kubectl -n voting create secret generic postgres-secret \
  --from-literal=POSTGRES_PASSWORD=postgres

# Needed because the app images are in private Docker Hub repositories
kubectl -n voting create secret docker-registry dockerhub-creds \
  --docker-server=https://index.docker.io/v1/ \
  --docker-username=<HUB_USER> \
  --docker-password=<DOCKERHUB_ACCESS_TOKEN>
```

> Update the image names in `k8s/base/vote.yaml`, `result.yaml` and `worker.yaml` to your Docker Hub username and tag.

**3. Apply the manifests**

```bash
kubectl apply -f k8s/base/
kubectl -n voting get pods -w
kubectl -n voting get svc,ingress,hpa,pvc
```

**4. Open the app**

Option A: port-forward (works on any OS, no setup):

```bash
kubectl -n voting port-forward svc/vote 5000:80
kubectl -n voting port-forward svc/result 5001:80     # second terminal
```

Option B: ingress with real hostnames:

```bash
minikube tunnel         # keep running (administrator/sudo may be required)
```

Add this line to your hosts file:

```text
127.0.0.1 vote.local result.local
```

| OS | Hosts file location |
|---|---|
| Windows | `C:\Windows\System32\drivers\etc\hosts` (edit as Administrator) |
| Linux / macOS | `/etc/hosts` (edit with `sudo`) |

Then open http://vote.local and http://result.local.

**5. Useful operations**

```bash
kubectl -n voting scale deploy/vote --replicas=4
kubectl -n voting set image deploy/vote vote=<HUB_USER>/voting-vote:1.0.2
kubectl -n voting rollout status deploy/vote
kubectl -n voting rollout undo deploy/vote
kubectl -n voting logs deploy/worker
kubectl -n voting describe pod <pod-name>
```

**6. Clean up**

```bash
kubectl delete -f k8s/base/ --ignore-not-found
```

> This removes the live resources in the cluster, including the `voting` namespace, its secrets and the database volume. Your YAML files stay on disk.

---

## ⛵ Deploy with Helm

The chart replaces the raw manifests. One template set serves every environment through a different values file.

```bash
# Run only one stack at a time on a small machine
kubectl delete -f k8s/base/ --ignore-not-found

kubectl create namespace voting-dev
kubectl -n voting-dev create secret generic postgres-secret --from-literal=POSTGRES_PASSWORD=postgres
kubectl -n voting-dev create secret docker-registry dockerhub-creds \
  --docker-server=https://index.docker.io/v1/ \
  --docker-username=<HUB_USER> --docker-password=<DOCKERHUB_ACCESS_TOKEN>

helm lint helm/voting -f helm/voting/values-dev.yaml
helm template voting helm/voting -f helm/voting/values-dev.yaml     # preview rendered YAML
helm upgrade --install voting helm/voting -n voting-dev \
  -f helm/voting/values-dev.yaml --rollback-on-failure --timeout 5m
```

Manage the release:

```bash
helm list -A
helm history voting -n voting-dev
helm rollback voting 1 -n voting-dev
helm uninstall voting -n voting-dev
kubectl delete namespace voting-dev        # also removes the secrets and database volume
```

`--rollback-on-failure` rolls the release back automatically if the upgrade fails.

For the Helm install, add `127.0.0.1 vote.dev.local result.dev.local` to your hosts file and use `minikube tunnel`, or use `kubectl port-forward` as shown above.

---

## 🌍 Environments

| Environment | Values file | Replicas (vote / result) | Ingress hosts | Autoscaling | NetworkPolicy |
|---|---|---|---|---|---|
| Development | `values-dev.yaml` | 1 / 1 | `vote.dev.local`, `result.dev.local` | Off | Off |
| Staging | `values-staging.yaml` | 2 / 2 | `vote.staging.example.com`, `result.staging.example.com` | Off | On |
| Production | `values-prod.yaml` | 3 / 3 | `vote.example.com`, `result.example.com` | On (3 to 10) | On |

Values shown for staging and production are placeholders and need your own domain names.

---

## 🔒 Security and Reliability Features

- **Non-root containers** with `allowPrivilegeEscalation: false`, all Linux capabilities dropped, and the `RuntimeDefault` seccomp profile
- **Lightweight base images** (Alpine variants) and `.dockerignore` files
- **Secrets kept out of Git:** created with `kubectl`, referenced through `secretKeyRef`
- **ConfigMap** for non-sensitive settings
- **Readiness and liveness probes** on the web services
- **Resource requests and limits** on every workload
- **Rolling updates** with `maxUnavailable: 0` for zero-downtime releases
- **HorizontalPodAutoscaler** and **PodDisruptionBudget** for the web services
- **NetworkPolicies:** default-deny inbound, then only the required paths (ingress → web, vote/worker → Redis, worker/result → PostgreSQL). These need a CNI that enforces them, such as Calico (`minikube start --cni=calico`)
- **StatefulSet with a persistent volume** for PostgreSQL

---

## 🌿 Git Workflow

```text
main      → production (protected)
develop   → integration and staging
feature/* → one branch per task
```

```bash
git checkout develop
git pull origin develop
git checkout -b feature/<task-name>

git add .
git commit -m "short description"
git push -u origin feature/<task-name>

gh pr create --base develop --head feature/<task-name>
gh pr merge --squash --delete-branch

git checkout develop && git pull origin develop
```

Releases are made by merging `develop` into `main` through a pull request. Protect `main` in the GitHub settings (require pull requests and passing checks).

---

## 🛠️ Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| `pull access denied` in Compose | Run `docker login` again; check the image name and tag |
| `ImagePullBackOff` | Missing `dockerhub-creds` secret in that namespace, or the wrong tag |
| `CreateContainerConfigError` | The Secret or ConfigMap does not exist in that namespace |
| `CrashLoopBackOff` | Run `kubectl logs <pod> --previous`; often a wrong host name or database password |
| Result page stays empty | Check `worker` logs; confirm it reaches both `redis` and `db`, and that NetworkPolicies allow it |
| Ingress does not respond | Check `minikube tunnel` is running and the hosts file entry exists, or use `port-forward` |
| Minikube fails with a memory error | Docker Desktop has less free memory than requested; stop Compose and lower `--memory` |
| Helm `UPGRADE FAILED` | `helm history`, then `helm rollback`; rerun with `--debug` |

Handy commands:

```bash
kubectl -n voting get events --sort-by=.lastTimestamp
kubectl -n voting logs deploy/<name>
kubectl -n voting exec -it deploy/<name> -- sh
docker compose logs -f <service>
```

---

## 🗺️ Roadmap

- [x] Scratch application with `vote`, `worker` and `result`
- [x] Multi-architecture Dockerfiles pushed to Docker Hub
- [x] Local validation with Docker Compose
- [x] Kubernetes manifests tested on Minikube
- [x] Helm chart with dev, staging and production values
- [ ] Azure: managed Kubernetes cluster and container registry
- [ ] CI with GitHub Actions (lint, build, scan, push) across environments
- [ ] GitOps deployment with ArgoCD
- [ ] Managed PostgreSQL and Redis, and secrets from a key vault
- [ ] Monitoring and alerting

---

## 🙌 Credits

Based on the [Docker example voting app](https://github.com/dockersamples/example-voting-app) by Docker. This repository restructures it for learning Kubernetes, Helm and cloud-native delivery workflows.
