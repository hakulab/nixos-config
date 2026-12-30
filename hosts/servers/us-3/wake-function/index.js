// =================================================================================================
// US-3 Wake Cloud Run Function
//
// Starts the us-3 GCE instance in response to GitHub workflow_job.queued webhooks or authenticated
// manual wake requests, using the attached service account metadata token.
// =================================================================================================

import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

const METADATA_TOKEN_URL =
  'http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token';
const RETRYABLE_ERROR = /stopping|resourceNotReady|is not ready/i;
const MAX_START_ATTEMPTS = 3;
const RETRY_DELAY_MS = 5000;

// -------------------------------------------------------------------------------------------------
// HTTP Handler
// -------------------------------------------------------------------------------------------------

export async function wake(req, res) {
  const path = req.path ?? new URL(req.url ?? '/', 'http://localhost').pathname;

  if (path === '/health') {
    if (req.method !== 'GET') {
      return methodNotAllowed(res, 'GET');
    }
    return res.status(200).json({ ok: true });
  }

  if (path === '/wake') {
    if (req.method !== 'POST') {
      return methodNotAllowed(res, 'POST');
    }
    return handleWake(req, res);
  }

  if (path === '/' || path === '/webhook') {
    if (req.method !== 'POST') {
      return methodNotAllowed(res, 'POST');
    }
    return handleWebhook(req, res);
  }

  return res.status(404).json({ error: 'not found' });
}

// -------------------------------------------------------------------------------------------------
// Route Handlers
// -------------------------------------------------------------------------------------------------

async function handleWake(req, res) {
  const expectedToken = process.env.WAKE_AUTH_TOKEN;
  if (!expectedToken) {
    return res.status(500).json({ error: 'WAKE_AUTH_TOKEN is not configured' });
  }

  const authHeader = headerValue(req, 'authorization');
  const providedToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7) : '';
  if (!providedToken || !equalSecrets(providedToken, expectedToken)) {
    return res.status(401).json({ error: 'unauthorized' });
  }

  return respondWithStart(res);
}

async function handleWebhook(req, res) {
  const secret = process.env.GITHUB_WEBHOOK_SECRET;
  if (!secret) {
    return res.status(500).json({ error: 'GITHUB_WEBHOOK_SECRET is not configured' });
  }

  const signature = headerValue(req, 'x-hub-signature-256');
  const rawBody = req.rawBody ?? Buffer.from(JSON.stringify(req.body ?? {}));
  const expected = `sha256=${createHmac('sha256', secret).update(rawBody).digest('hex')}`;
  if (!signature || !equalSecrets(signature, expected)) {
    return res.status(401).json({ error: 'invalid signature' });
  }

  const event = headerValue(req, 'x-github-event');
  if (event === 'ping') {
    return res.status(200).json({ ok: true });
  }

  const payload = req.body ?? {};
  const labels = payload.workflow_job?.labels;
  const targets = targetRunnerLabels();
  const shouldStart =
    event === 'workflow_job' &&
    payload.action === 'queued' &&
    Array.isArray(labels) &&
    labels.some((label) => targets.has(label));

  if (!shouldStart) {
    return res.status(200).json({ ignored: true });
  }

  return respondWithStart(res);
}

// -------------------------------------------------------------------------------------------------
// Auth and GCE Helpers
// -------------------------------------------------------------------------------------------------

function methodNotAllowed(res, allow) {
  res.set('Allow', allow);
  return res.status(405).json({ error: 'method not allowed' });
}

function headerValue(req, name) {
  const value = req.get?.(name) ?? req.headers?.[name.toLowerCase()];
  return typeof value === 'string' ? value : '';
}

function equalSecrets(a, b) {
  const digestA = createHash('sha256').update(a).digest();
  const digestB = createHash('sha256').update(b).digest();
  return timingSafeEqual(digestA, digestB);
}

function targetRunnerLabels() {
  const raw = process.env.TARGET_RUNNER_LABELS || 'nix-x64';
  return new Set(
    raw
      .split(',')
      .map((label) => label.trim())
      .filter(Boolean),
  );
}

async function respondWithStart(res) {
  try {
    const instance = await startInstance();
    return res.status(200).json({ started: true, instance });
  } catch (err) {
    console.error(err);
    return res.status(502).json({ error: err.message });
  }
}

export async function startInstance() {
  const project = process.env.GCP_PROJECT || 'hakula-infra';
  const zone = process.env.GCP_ZONE || 'us-west1-b';
  const instance = process.env.GCP_INSTANCE || 'us-3';
  const accessToken = await fetchAccessToken();
  const url =
    `https://compute.googleapis.com/compute/v1/projects/${project}` +
    `/zones/${zone}/instances/${instance}/start`;

  for (let attempt = 1; attempt <= MAX_START_ATTEMPTS; attempt += 1) {
    const response = await fetch(url, {
      method: 'POST',
      headers: { Authorization: `Bearer ${accessToken}` },
    });

    if (response.ok) {
      return instance;
    }

    const body = await response.text();
    const retryable =
      (response.status === 400 || response.status === 409) && RETRYABLE_ERROR.test(body);

    if (retryable && attempt < MAX_START_ATTEMPTS) {
      await new Promise((resolve) => setTimeout(resolve, RETRY_DELAY_MS));
      continue;
    }

    throw new Error(`GCE start failed (${response.status}): ${body}`);
  }

  return instance;
}

async function fetchAccessToken() {
  const response = await fetch(METADATA_TOKEN_URL, {
    headers: { 'Metadata-Flavor': 'Google' },
  });

  if (!response.ok) {
    throw new Error(`metadata token request failed (${response.status})`);
  }

  const { access_token: accessToken } = await response.json();
  if (!accessToken) {
    throw new Error('metadata token response missing access_token');
  }

  return accessToken;
}
