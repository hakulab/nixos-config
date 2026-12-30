// =================================================================================================
// US-3 Wake Cloud Run Function
// =================================================================================================
// Starts the us-3 GCE instance in response to GitHub workflow_job.queued webhooks using the
// attached service account metadata token.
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
  if (req.path === '/health') {
    if (req.method !== 'GET') {
      return res.set('Allow', 'GET').status(405).json({ error: 'method not allowed' });
    }
    return res.status(200).json({ ok: true });
  }

  if (req.path !== '/' && req.path !== '/webhook') {
    return res.status(404).json({ error: 'not found' });
  }

  if (req.method !== 'POST') {
    return res.set('Allow', 'POST').status(405).json({ error: 'method not allowed' });
  }

  const secret = process.env.GITHUB_WEBHOOK_SECRET;
  if (!secret) {
    return res.status(500).json({ error: 'GITHUB_WEBHOOK_SECRET is not configured' });
  }

  const signature = req.get('x-hub-signature-256') ?? '';
  if (!signature || !req.rawBody) {
    return res.status(401).json({ error: 'invalid signature' });
  }

  const expected = `sha256=${createHmac('sha256', secret).update(req.rawBody).digest('hex')}`;
  if (!equalSecrets(signature, expected)) {
    return res.status(401).json({ error: 'invalid signature' });
  }

  const event = req.get('x-github-event');
  if (event === 'ping') {
    return res.status(200).json({ ok: true });
  }

  const labels = req.body?.workflow_job?.labels;
  const targets = targetRunnerLabels();
  const shouldStart =
    event === 'workflow_job' &&
    req.body?.action === 'queued' &&
    Array.isArray(labels) &&
    labels.some((label) => targets.has(label));

  if (!shouldStart) {
    return res.status(200).json({ ignored: true });
  }

  try {
    const instance = await startInstance();
    return res.status(200).json({ started: true, instance });
  } catch (err) {
    console.error(err);
    return res.status(502).json({ error: err.message });
  }
}

// -------------------------------------------------------------------------------------------------
// Auth and GCE Helpers
// -------------------------------------------------------------------------------------------------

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

async function startInstance() {
  const project = process.env.GCP_PROJECT || 'hakula-infra';
  const zone = process.env.GCP_ZONE || 'us-west1-b';
  const instance = process.env.GCP_INSTANCE || 'us-3';
  const accessToken = await fetchAccessToken();
  const url = `https://compute.googleapis.com/compute/v1/projects/${project}/zones/${zone}/instances/${instance}/start`;

  for (let attempt = 0; attempt < MAX_START_ATTEMPTS; attempt += 1) {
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

    if (retryable && attempt + 1 < MAX_START_ATTEMPTS) {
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
