// Opt-in: node scripts/firebase_password_reset_test.cjs --run-live
// Uses a disposable account. No emails sent unless --send-email-to=... is given.
// Passwords, tokens, action links and action codes stay in memory only.
const assert = require('node:assert/strict');
const { randomBytes, randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const path = require('node:path');

async function main() {
  assert.ok(process.argv.includes('--run-live'), 'Use --run-live to opt in.');
  const options = readFileSync(path.join(__dirname, '..', 'lib', 'firebase_options.dart'), 'utf8');
  const web = options.match(/static const FirebaseOptions web = FirebaseOptions\(([\s\S]*?)\);/)[1];
  const project = web.match(/projectId: '([^']+)'/)[1];
  const apiKey = web.match(/apiKey: '([^']+)'/)[1];
  assert.equal(project, 'safespot-38924');
  const cliRoot = process.env.FIREBASE_TOOLS_DIR ||
    path.join(process.env.APPDATA, 'npm', 'node_modules', 'firebase-tools');
  const firebase = require(cliRoot);
  await firebase.firestore.databases.get('(default)', { project, nonInteractive: true });
  const { Client } = require(path.join(cliRoot, 'lib', 'apiv2'));
  const admin = new Client({ urlPrefix: 'https://identitytoolkit.googleapis.com', apiVersion: 'v1' });
  const privateLogs = { skipLog: { body: true, resBody: true, queryParams: true } };
  const email = `safespot-reset-${randomUUID()}@example.com`;
  const oldPassword = `SafeSpot-Aa9!${randomBytes(24).toString('hex')}`;
  const newPassword = `SafeSpot-Bb8!${randomBytes(24).toString('hex')}`;
  let uid;

  async function auth(action, body, status = 200) {
    const response = await fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:${action}?key=${apiKey}`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body), signal: AbortSignal.timeout(20000),
      });
    const result = await response.json();
    const code = result.error?.message?.match(/^[A-Z][A-Z_0-9]+/)?.[0];
    assert.equal(response.status, status, `${action}: HTTP ${response.status}, ${code || 'unexpected response'}`);
    return result;
  }

  try {
    const account = await auth('signUp', { email, password: oldPassword, returnSecureToken: true });
    uid = account.localId;
    assert.ok(uid, 'Disposable account created.');
    const generated = await admin.post('/accounts:sendOobCode', {
      requestType: 'PASSWORD_RESET', email, targetProjectId: project, returnOobLink: true,
    }, privateLogs);
    const link = new URL(generated.body.oobLink);
    assert.ok(link.protocol === 'https:' && link.hostname === `${project}.firebaseapp.com`,
      'Reset link uses the expected HTTPS Firebase domain.');
    assert.ok(link.pathname === '/__/auth/action' && link.searchParams.get('mode') === 'resetPassword',
      'Reset link uses the hosted password-reset handler.');
    const code = link.searchParams.get('oobCode');
    assert.ok(code, 'A single-use action code was generated.');
    const page = await fetch(`${link.origin}${link.pathname}`, { signal: AbortSignal.timeout(20000) });
    assert.equal(page.status, 200, 'Firebase hosted reset page is reachable.');
    console.log('PASS: real Firebase HTTPS password-reset link generated and hosted page reachable.');

    const verified = await auth('resetPassword', { oobCode: code });
    assert.ok(verified.email === email && verified.requestType === 'PASSWORD_RESET',
      'Action code is valid for the disposable account.');
    await auth('resetPassword', { oobCode: code, newPassword });
    await auth('signInWithPassword', { email, password: oldPassword, returnSecureToken: true }, 400);
    const signedIn = await auth('signInWithPassword', { email, password: newPassword, returnSecureToken: true });
    assert.ok(signedIn.localId === uid, 'The new password signs in to the same test account.');
    await auth('resetPassword', { oobCode: code }, 400);
    console.log('PASS: password changed, old password rejected, new password accepted, used link rejected.');

    const recipient = process.argv.find(arg => arg.startsWith('--send-email-to='))?.split('=').slice(1).join('=');
    if (recipient) {
      assert.match(recipient, /^[^\s@]+@[^\s@]+\.[^\s@]+$/);
      await auth('sendOobCode', { requestType: 'PASSWORD_RESET', email: recipient });
      console.log('PASS: one reset-email request accepted for the specified mailbox; delivery must be checked separately.');
    }
  } finally {
    if (uid) {
      await admin.post(`/projects/${project}/accounts:delete`, { localId: uid }, privateLogs);
      console.log('CLEANUP: disposable Firebase account removed.');
    }
  }
}

main().catch(error => {
  const code = error.context?.body?.error?.message?.match(/^[A-Z][A-Z_0-9]+/)?.[0];
  // Never dump request/response bodies, assertion values, links or tokens.
  console.error(`Password-reset live check failed (${code || 'request/assertion failed'}).`);
  process.exitCode = 1;
});
