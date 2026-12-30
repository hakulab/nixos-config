// =================================================================================================
// US-3 Wake Cloud Run Function Tests
// =================================================================================================

import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { afterEach, beforeEach, test } from 'node:test';

import { wake } from './index.js';

const ENV_KEYS = [
  'GITHUB_WEBHOOK_SECRET',
  'WAKE_AUTH_TOKEN',
  'TARGET_RUNNER_LABELS',
  'GCP_PROJECT',
  'GCP_ZONE',
  'GCP_INSTANCE',
];

let savedEnv;

beforeEach(() => {
  savedEnv = Object.fromEntries(ENV_KEYS.map((key) => [key, process.env[key]]));
  process.env.GITHUB_WEBHOOK_SECRET = 'test-webhook-secret';
  process.env.WAKE_AUTH_TOKEN = 'test-wake-token';
  delete process.env.TARGET_RUNNER_LABELS;
  delete process.env.GCP_PROJECT;
  delete process.env.GCP_ZONE;
  delete process.env.GCP_INSTANCE;
});

afterEach(() => {
  for (const key of ENV_KEYS) {
    if (savedEnv[key] === undefined) {
      delete process.env[key];
    } else {
      process.env[key] = savedEnv[key];
    }
  }
});

// -------------------------------------------------------------------------------------------------
// Route Tests
// -------------------------------------------------------------------------------------------------

test('GET /health returns ok', async () => {
  const res = createResponse();
  await wake({ method: 'GET', path: '/health', headers: {} }, res);
  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body, { ok: true });
});

test('POST /wake with valid bearer token starts GCE instance', async (t) => {
  const calls = mockGceStart(t, [{ status: 200, body: '{}' }]);
  const res = createResponse();

  await wake(
    {
      method: 'POST',
      path: '/wake',
      headers: { authorization: 'Bearer test-wake-token' },
    },
    res,
  );

  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body, { started: true, instance: 'us-3' });
  assert.equal(calls.length, 2);
  assert.equal(calls[0].options.headers['Metadata-Flavor'], 'Google');
  assert.match(
    calls[1].url,
    /\/projects\/hakula-infra\/zones\/us-west1-b\/instances\/us-3\/start$/,
  );
  assert.equal(calls[1].options.headers.Authorization, 'Bearer gcp-access-token');
});

test('POST /wake with invalid bearer token returns 401', async () => {
  const res = createResponse();
  await wake(
    {
      method: 'POST',
      path: '/wake',
      headers: { authorization: 'Bearer wrong-token' },
    },
    res,
  );

  assert.equal(res.statusCode, 401);
});

test('POST /webhook responds to valid ping event', async () => {
  const res = createResponse();
  await wake(signedWebhook('ping', { zen: 'Keep it logically awesome.' }), res);
  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body, { ok: true });
});

test('POST /webhook starts GCE on queued workflow_job matching nix-x64', async (t) => {
  const calls = mockGceStart(t, [{ status: 200, body: '{}' }]);
  const res = createResponse();

  await wake(
    signedWebhook('workflow_job', {
      action: 'queued',
      workflow_job: { labels: ['self-hosted', 'nix-x64'] },
    }),
    res,
  );

  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body, { started: true, instance: 'us-3' });
  assert.equal(calls.length, 2);
});

test('POST /webhook ignores non-matching labels and non-queued actions', async (t) => {
  const fetchMock = t.mock.method(globalThis, 'fetch', () => {
    throw new Error('fetch should not be called');
  });

  const nonMatching = createResponse();
  await wake(
    signedWebhook('workflow_job', {
      action: 'queued',
      workflow_job: { labels: ['ubuntu-latest'] },
    }),
    nonMatching,
  );
  assert.equal(nonMatching.statusCode, 200);
  assert.deepEqual(nonMatching.body, { ignored: true });

  const completed = createResponse();
  await wake(
    signedWebhook('workflow_job', {
      action: 'completed',
      workflow_job: { labels: ['nix-x64'] },
    }),
    completed,
  );
  assert.equal(completed.statusCode, 200);
  assert.deepEqual(completed.body, { ignored: true });
  assert.equal(fetchMock.mock.callCount(), 0);
});

test('POST /webhook rejects invalid HMAC signature with 401', async () => {
  const res = createResponse();
  const body = { action: 'queued', workflow_job: { labels: ['nix-x64'] } };

  await wake(
    {
      method: 'POST',
      path: '/webhook',
      headers: {
        'x-github-event': 'workflow_job',
        'x-hub-signature-256': 'sha256=deadbeef',
      },
      body,
      rawBody: Buffer.from(JSON.stringify(body)),
    },
    res,
  );

  assert.equal(res.statusCode, 401);
});

test('retries GCE start on 409 STOPPING and succeeds on attempt 2', async (t) => {
  t.mock.method(globalThis, 'setTimeout', (fn) => {
    fn();
    return 0;
  });

  const calls = mockGceStart(t, [
    { status: 409, body: 'The resource is not ready: instance is STOPPING' },
    { status: 200, body: '{}' },
  ]);

  const res = createResponse();
  await wake(
    signedWebhook('workflow_job', {
      action: 'queued',
      workflow_job: { labels: ['nix-x64'] },
    }),
    res,
  );

  assert.equal(res.statusCode, 200);
  assert.deepEqual(res.body, { started: true, instance: 'us-3' });
  assert.equal(calls.length, 3);
});

test('returns 500 when required secrets are unset', async () => {
  delete process.env.WAKE_AUTH_TOKEN;
  const wakeRes = createResponse();
  await wake({ method: 'POST', path: '/wake', headers: {} }, wakeRes);
  assert.equal(wakeRes.statusCode, 500);

  delete process.env.GITHUB_WEBHOOK_SECRET;
  const hookRes = createResponse();
  await wake({ method: 'POST', path: '/webhook', headers: {}, body: {} }, hookRes);
  assert.equal(hookRes.statusCode, 500);
});

test('returns 502 and logs error when GCE start fails', async (t) => {
  const errorLog = t.mock.method(console, 'error', () => {});
  mockGceStart(t, [{ status: 403, body: 'permission denied' }]);

  const res = createResponse();
  await wake(
    {
      method: 'POST',
      path: '/wake',
      headers: { authorization: 'Bearer test-wake-token' },
    },
    res,
  );

  assert.equal(res.statusCode, 502);
  assert.match(res.body.error, /GCE start failed \(403\)/);
  assert.equal(errorLog.mock.callCount(), 1);
});

test('returns 405 with Allow header on wrong method and 404 on unknown path', async () => {
  const wrongMethod = createResponse();
  await wake({ method: 'POST', path: '/health', headers: {} }, wrongMethod);
  assert.equal(wrongMethod.statusCode, 405);
  assert.equal(wrongMethod.headers.allow, 'GET');

  const notFound = createResponse();
  await wake({ method: 'GET', path: '/missing', headers: {} }, notFound);
  assert.equal(notFound.statusCode, 404);
});

// -------------------------------------------------------------------------------------------------
// Test Helpers
// -------------------------------------------------------------------------------------------------

function createResponse() {
  const res = {
    statusCode: 200,
    headers: {},
    body: undefined,
    set(name, value) {
      this.headers[name.toLowerCase()] = value;
      return this;
    },
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
  return res;
}

function signedWebhook(event, body, path = '/webhook') {
  const rawBody = Buffer.from(JSON.stringify(body));
  const digest = createHmac('sha256', process.env.GITHUB_WEBHOOK_SECRET)
    .update(rawBody)
    .digest('hex');

  return {
    method: 'POST',
    path,
    headers: {
      'x-github-event': event,
      'x-hub-signature-256': `sha256=${digest}`,
    },
    body,
    rawBody,
  };
}

function mockGceStart(t, startResponses) {
  const calls = [];
  let startIndex = 0;

  t.mock.method(globalThis, 'fetch', async (url, options = {}) => {
    calls.push({ url, options });

    if (url.includes('metadata.google.internal')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({ access_token: 'gcp-access-token' }),
      };
    }

    const next = startResponses[startIndex];
    startIndex += 1;
    return {
      ok: next.status >= 200 && next.status < 300,
      status: next.status,
      text: async () => next.body,
    };
  });

  return calls;
}
