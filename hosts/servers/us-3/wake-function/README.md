# US-3 Wake Function

Zero-dependency GCP Cloud Run Function (Gen 2, `nodejs26`) that starts the `us-3` Compute Engine instance when GitHub queues a `workflow_job` targeting a `nix-x64` runner, or when an authenticated manual wake request arrives.

## Routes

| Method and path             | Auth                                            | Behavior                                                                                                   |
| --------------------------- | ----------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| `GET /health`               | None                                            | Returns `200 { "ok": true }`                                                                               |
| `POST /wake`                | `Authorization: Bearer <WAKE_AUTH_TOKEN>`       | Starts `us-3` and returns `200 { "started": true, "instance": "us-3" }`                                    |
| `POST /` or `POST /webhook` | `X-Hub-Signature-256` (`GITHUB_WEBHOOK_SECRET`) | Responds to `ping`, starts `us-3` on `workflow_job.queued` with a matching label, and ignores other events |

## Configuration

| Variable                | Required | Default        | Purpose                                                            |
| ----------------------- | -------- | -------------- | ------------------------------------------------------------------ |
| `GITHUB_WEBHOOK_SECRET` | Yes      | None           | Secret Manager value used to verify GitHub webhook HMAC signatures |
| `WAKE_AUTH_TOKEN`       | Yes      | None           | Secret Manager bearer token for `POST /wake`                       |
| `GCP_PROJECT`           | No       | `hakula-infra` | GCP project owning the instance                                    |
| `GCP_ZONE`              | No       | `us-west1-b`   | Compute Engine zone                                                |
| `GCP_INSTANCE`          | No       | `us-3`         | Compute Engine instance name                                       |
| `TARGET_RUNNER_LABELS`  | No       | `nix-x64`      | Comma-separated runner labels that trigger a start                 |

## IAM Role

Create a dedicated service account (for example `us-3-waker@hakula-infra.iam.gserviceaccount.com`) with a custom role containing only `compute.instances.start` and `compute.instances.get`, bound with an IAM condition scoping access to the `us-3` instance resource. Grant the same service account `roles/secretmanager.secretAccessor` on `github-webhook-secret` and `wake-auth-token`.

The function fetches short-lived access tokens directly from the GCP metadata server, so no service account key files are required.

## Deployment

Run from this directory with Secret Manager secrets already created:

```bash
gcloud functions deploy us-3-wake \
  --gen2 \
  --runtime=nodejs26 \
  --region=us-west1 \
  --source=. \
  --entry-point=wake \
  --trigger-http \
  --allow-unauthenticated \
  --service-account=us-3-waker@hakula-infra.iam.gserviceaccount.com \
  --set-secrets=GITHUB_WEBHOOK_SECRET=github-webhook-secret:latest,WAKE_AUTH_TOKEN=wake-auth-token:latest
```

## Testing

```bash
nix shell 'nixpkgs#nodejs_26' -c node --test hosts/servers/us-3/wake-function/index.test.js
```
