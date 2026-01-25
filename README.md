# deployment-service

GitOps repository for production workloads on the Orate-AI kubeadm cluster.

Argo CD (installed by `devops-platform`) watches this repository. Model applications are deployed as **KServe InferenceServices**. Their containers may still use FastAPI; KServe owns the Kubernetes model workload, while FastAPI owns the HTTP application inside the container.

```text
model repo
   │
   │ CI: test → Docker build → ECR
   │
   │ PR updates immutable image SHA
   ▼
deployment-service
   │
   ▼
Argo CD
   │
   ▼
KServe InferenceService
   │
   ├── Deployment/Pods (created by KServe)
   └── <model>-predictor Service (created by KServe)
             │
             ▼
            Kong
```

## Production model structure

Each model has only an application values file:

```text
applications/
├── model-dummy/values.yaml
├── risk-model-short-term/values.yaml
└── risk-model-long-term/values.yaml
```

Example:

```yaml
name: model-dummy

replicaCount: 2
containerPort: 8080

rollout:
  enabled: false

istio:
  enabled: false

kong:
  enabled: true

kserve:
  enabled: true
  predictor:
    containerName: kserve-container
    image:
      repository: <account>.dkr.ecr.ap-south-1.amazonaws.com/model-dummy
      tag: "<immutable-git-sha>"
      pullPolicy: IfNotPresent
    resources:
      requests:
        cpu: 50m
        memory: 128Mi
```

## Deployment flow

1. Model CI builds the FastAPI container and pushes it to ECR using the Git SHA.
2. CI updates `kserve.predictor.image.tag` in this repository.
3. The GitOps change is merged.
4. Argo CD renders the shared Helm chart.
5. Helm creates/updates the KServe `InferenceService`.
6. The KServe controller reconciles the model into Kubernetes Deployment/Service/Pods.

Model CI never calls `kubectl` or the KServe API directly.

## Routing

KServe runs in RawDeployment mode. KServe creates a predictor Service named:

```text
<model-name>-predictor
```

Kong routes directly to that Service:

```text
client
  ↓
Kong :30081
  ↓
/models/<app>
  ↓
<app>-predictor
  ↓
FastAPI pod managed by KServe
```

Examples:

```text
http://<WORKER_IP>:30081/models/model-dummy/health
http://<WORKER_IP>:30081/models/model-dummy/docs
http://<WORKER_IP>:30081/models/risk-model-short-term/health
http://<WORKER_IP>:30081/models/risk-model-long-term/docs
```

The chart injects `ROOT_PATH=/models/<app>` into KServe FastAPI containers so Swagger/OpenAPI URLs continue to work behind the Kong prefix.

## Prediction log

Every production model inherits logging from this chart (`predictionLog.enabled`, default true):

- KServe InferenceServices send request and response CloudEvents to `prediction-logger` (`spec.predictor.logger`).
- Non-KServe Kong apps get `pre-function` buffering plus `http-log` to the same service.

Rows land in Postgres `ml.ml_models` (one table for all models). Set `predictionLog.modelType` in the app values if you want a label other than the app name. Adding `applications/<new-model>/values.yaml` with `kserve.enabled` and Kong enabled is enough — no new table, no logger PR.

## Monitoring

For KServe models, the chart creates a small metrics-only Service selecting pods by the KServe `serving.kserve.io/inferenceservice` label. The existing ServiceMonitor then scrapes `/metrics` without depending on KServe's generated predictor Service labels.

## Agent services (`workload: agent`)

Common agent services from [Orate-AI/agents-platform](https://github.com/Orate-AI/agents-platform) use `workload: agent`: a plain Deployment with its own ServiceAccount, a ClusterIP Service on port 80, and no Rollout, Istio, Kong or prediction log. They run on the ML worker by default (`agent.nodeSelector` / `agent.tolerations`).

| App | Purpose |
|---|---|
| `llm-router` | LiteLLM proxy with in-house vs paid routing; logs to `llm.requests` |
| `mcp-tools` | Read-only Loki/Prometheus/Kubernetes/Argo CD/Postgres tools (MCP + REST); ClusterRole to read pods and events |
| `rca-agent` | Root-cause analysis from logs, metrics, events and deploy history; Alertmanager webhook target |
| `agent-memory` | pgvector long-term memory and Redis sessions |
| `agent-eval` | RCA feedback, LLM-as-judge, LLM usage metrics |
| `llm-inhouse-small` | KServe `huggingfaceserver` LLM (OpenAI API) used by `llm-router`; internal only |

Secrets come from External Secrets (stores installed by devops-platform):

- `agent.externalSecrets`: Secrets Manager entries under `orator/dev/agents/*` (provider keys, router master key), loaded with `envFrom`.
- `agent.postgres.enabled`: `PG*` variables from `postgres/postgres-app`; `databaseUrlSchema` also renders `DATABASE_URL`.

Images are in the shared ECR repo `orate-agents` with content-hash tags (`<service>-<hash>`); agents-platform CI opens the `ci/*` tag PRs.

## Legacy non-KServe workloads

The shared chart still supports the previous Kubernetes Deployment / Argo Rollouts / Istio templates when `kserve.enabled=false`. Current production model applications use KServe and do not render those resources.

## Adding another model

Add `applications/<model>/values.yaml` with `kserve.enabled=true`, its ECR repository/tag and resource requests. The existing Argo CD ApplicationSet discovers the directory automatically. Predictions are written to the shared `ml.ml_models` table; optionally set `predictionLog.modelType`.
