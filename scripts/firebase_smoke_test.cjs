// Explicitly opt in: node scripts/firebase_smoke_test.cjs --run-live
// Uses one disposable account and exact document paths, then removes them.
// Passwords and tokens stay in memory and are never printed or saved.
const assert = require('node:assert/strict');
const { randomBytes, randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const path = require('node:path');

async function main() {
  assert(process.argv.includes('--run-live'), 'Use --run-live to opt into the live Firebase smoke test.');
  const root = path.resolve(__dirname, '..');
  const options = readFileSync(path.join(root, 'lib', 'firebase_options.dart'), 'utf8');
  const web = options.match(/static const FirebaseOptions web = FirebaseOptions\(([\s\S]*?)\);/)[1];
  const project = web.match(/projectId: '([^']+)'/)[1];
  assert.equal(project, 'safespot-38924', 'This test is scoped to the SafeSpot project.');
  const apiKey = web.match(/apiKey: '([^']+)'/)[1];
  const cliRoot = process.env.FIREBASE_TOOLS_DIR || path.join(process.env.APPDATA, 'npm', 'node_modules', 'firebase-tools');
  const firebase = require(cliRoot);
  const database = await firebase.firestore.databases.get('(default)', {
    project, nonInteractive: true,
  });
  assert.equal(database.locationId, 'nam5');
  const { Client } = require(path.join(cliRoot, 'lib', 'apiv2'));
  // The CLI's authenticated client is used only for seeding and cleaning up
  // this test's exact paths. Normal user operations below use the user token.
  const admin = new Client({ urlPrefix: 'https://firestore.googleapis.com', apiVersion: 'v1' });
  const documentRoot = `/projects/${project}/databases/(default)/documents`;
  const host = 'https://firestore.googleapis.com/v1';
  const runId = `safespot-smoke-${randomUUID()}`;
  const email = `${runId}@example.com`;
  const password = `SafeSpot-Aa9!${randomBytes(24).toString('hex')}`;
  let uid;
  let token;
  const cleanupPaths = new Set();

  async function request(label, url, init = {}, expectedStatus = 200) {
    const response = await fetch(url, {
      ...init,
      signal: AbortSignal.timeout(20000),
    });
    const body = await response.json();
    // Never include request bodies, keys, passwords or tokens in failures.
    assert.equal(response.status, expectedStatus,
      `${label}: HTTP ${response.status} (${body.error?.status || body.error?.message || 'unexpected response'})`);
    return body;
  }

  async function auth(action, body, expectedStatus = 200) {
    return request(`Auth ${action}`,
      `https://identitytoolkit.googleapis.com/v1/accounts:${action}?key=${apiKey}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      }, expectedStatus);
  }

  async function userRequest(label, suffix, method = 'GET', body, expectedStatus = 200) {
    return request(label, `${host}${documentRoot}${suffix}`, {
      method,
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      ...(body ? { body: JSON.stringify(body) } : {}),
    }, expectedStatus);
  }

  try {
    const created = await auth('signUp', { email, password, returnSecureToken: true });
    uid = created.localId;
    token = created.idToken;
    assert.match(uid, /^[A-Za-z0-9_-]+$/);
    const signedIn = await auth('signInWithPassword', { email, password, returnSecureToken: true });
    assert.equal(signedIn.localId, uid);
    token = signedIn.idToken;
    console.log('PASS: live Firebase email/password sign-in.');

    const profilePath = `${documentRoot}/users/${uid}`;
    cleanupPaths.add(profilePath);
    await userRequest('Initial profile read', `/users/${uid}`, 'GET', undefined, 404);
    const now = { timestampValue: new Date().toISOString() };
    await userRequest('Create regular profile', `/users/${uid}`, 'PATCH', {
      fields: {
        email: { stringValue: email },
        displayName: { stringValue: 'Disposable SafeSpot smoke test' },
        role: { stringValue: 'user' },
        createdAt: now,
        lastSeenAt: now,
      },
    });
    await userRequest('Update existing profile',
      `/users/${uid}?updateMask.fieldPaths=displayName&updateMask.fieldPaths=lastSeenAt`, 'PATCH', {
        fields: {
          displayName: { stringValue: 'Disposable SafeSpot sign-in test' },
          lastSeenAt: { timestampValue: new Date().toISOString() },
        },
      });
    console.log('PASS: first-login profile creation and subsequent profile update.');

    await userRequest('Read own inbox', `/users/${uid}:runQuery`, 'POST', {
      structuredQuery: {
        from: [{ collectionId: 'inbox' }],
        orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }],
      },
    });
    const messagePath = `${profilePath}/inbox/${runId}`;
    cleanupPaths.add(messagePath);
    await admin.patch(messagePath, {
      fields: {
        title: { stringValue: 'Disposable smoke-test notice' },
        body: { stringValue: 'Test notice for the disposable test account.' },
        senderEmail: { stringValue: 'SafeSpot smoke test' },
        createdAt: now,
        readAt: { nullValue: null },
      },
    });
    const received = await userRequest('Read test notification', `/users/${uid}/inbox/${runId}`);
    assert.equal(received.fields.title.stringValue, 'Disposable smoke-test notice');
    await userRequest('Save read receipt', `/users/${uid}/inbox/${runId}?updateMask.fieldPaths=readAt`, 'PATCH', {
      fields: { readAt: { timestampValue: new Date().toISOString() } },
    });
    console.log('PASS: inbox query, notification receipt, and read-status update.');

    await userRequest('Prevent self-promotion', `/users/${uid}?updateMask.fieldPaths=role`, 'PATCH', {
      fields: { role: { stringValue: 'admin' } },
    }, 403);
    // Register the exact target before the denied-write test so even a rules
    // regression causing an unexpected successful write is cleaned up.
    const forbiddenNotice = `${documentRoot}/notifications/${runId}`;
    cleanupPaths.add(forbiddenNotice);
    await userRequest('Prevent regular-account broadcasts', `/notifications/${runId}`, 'PATCH', {
      fields: { title: { stringValue: 'Must be denied' }, audience: { stringValue: 'everyone' } },
    }, 403);
    await userRequest('Prevent editing notification content',
      `/users/${uid}/inbox/${runId}?updateMask.fieldPaths=title`, 'PATCH', {
        fields: { title: { stringValue: 'Must be denied' } },
      }, 403);
    console.log('PASS: regular accounts cannot grant admin access, broadcast, or edit received messages.');
  } finally {
    const failures = [];
    for (const documentPath of [...cleanupPaths].reverse()) {
      try {
        assert(documentPath.startsWith(`${documentRoot}/users/${uid}`) ||
          documentPath === `${documentRoot}/notifications/${runId}`);
        await admin.delete(documentPath);
      } catch (error) {
        if (error.status !== 404) failures.push(`test document ${documentPath}`);
      }
    }
    if (token) {
      try { await auth('delete', { idToken: token }); }
      catch (_) { failures.push(`disposable auth account ${uid}`); }
    }
    assert.equal(failures.length, 0, `Cleanup needs attention: ${failures.join(', ')}`);
    if (uid) console.log('CLEANUP: removed the disposable test account and its test documents.');
  }
}

main().then(() => {
  console.log('Live Firebase smoke test passed.');
}).catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
