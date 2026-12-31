# US-3 Wake Function

Zero-dependency GCP Cloud Run Function (Gen 2, `nodejs26`) that starts the `us-3` Compute Engine instance when GitHub queues a `workflow_job` targeting a `nix-x64` runner. Once running, [`hakula.services.idleShutdown`](../../../../modules/nixos/idle-shutdown/default.nix) powers `us-3` off after continuous idle time. For manual wakeups from personal desktop hosts, run `up us-3` to start the instance and wait for SSH readiness.

## Routes

| Method and path             | Auth                                            | Behavior                                                                                                   |
| --------------------------- | ----------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| `GET /health`               | None                                            | Returns `200 { "ok": true }`                                                                               |
| `POST /` or `POST /webhook` | `X-Hub-Signature-256` (`GITHUB_WEBHOOK_SECRET`) | Responds to `ping`, starts `us-3` on `workflow_job.queued` with a matching label, and ignores other events |

## Configuration

Non-secret runtime variables live in `env.yaml`, and `GITHUB_WEBHOOK_SECRET` is bound from Secret Manager by `deploy.nu`.

| Variable                | Required | Default        | Purpose                                                            |
| ----------------------- | -------- | -------------- | ------------------------------------------------------------------ |
| `GITHUB_WEBHOOK_SECRET` | Yes      | None           | Secret Manager value used to verify GitHub webhook HMAC signatures |
| `GCP_PROJECT`           | No       | `hakula-infra` | GCP project owning the instance                                    |
| `GCP_ZONE`              | No       | `us-west1-b`   | Compute Engine zone                                                |
| `GCP_INSTANCE`          | No       | `us-3`         | Compute Engine instance name                                       |
| `TARGET_RUNNER_LABELS`  | No       | `nix-x64`      | Comma-separated runner labels that trigger a start                 |

## IAM Role

Create a dedicated service account (`us-3-wake@hakula-infra.iam.gserviceaccount.com`) with a custom role containing only `compute.instances.start` and `compute.instances.get`, bound with an IAM condition scoping access to the `us-3` instance resource. Grant the same service account `roles/secretmanager.secretAccessor` on `github-webhook-secret`.

The function fetches short-lived access tokens directly from the GCP metadata server, so no service account key files are required.

## Deployment

Run from this directory after creating the `github-webhook-secret` secret in Secret Manager:

```bash
./deploy.nu
```

## Verification

Check liveness with `curl <function-url>/health`, then trigger a delivery from the GitHub webhook settings via **Redeliver**.
