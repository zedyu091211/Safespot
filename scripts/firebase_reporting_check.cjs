// Default: read-only rules/index verification. --run-live additionally creates
// one disposable Auth account for read-permission checks, then deletes it.
// Never writes incident reports, profiles, emails or notifications.
const assert = require('node:assert/strict');
const { randomBytes, randomUUID } = require('node:crypto');
const { readFileSync } = require('node:fs');
const path = require('node:path');

async function main() {
  const project = 'safespot-38924';
  const root = path.resolve(__dirname, '..');
  const cliRoot = process.env.FIREBASE_TOOLS_DIR ||
    path.join(process.env.APPDATA, 'npm', 'node_modules', 'firebase-tools');
  const firebase = require(cliRoot);
  await firebase.firestore.databases.get('(default)', { project, nonInteractive: true });
  const rules = require(path.join(cliRoot, 'lib', 'gcp', 'rules'));
  const releases = await rules.listAllReleases(project);
  const release = releases.find(value => value.name === `projects/${project}/releases/cloud.firestore`);
  assert.ok(release, 'The production Firestore release must exist.');
  const files = await rules.getRulesetContent(release.rulesetName);
  const localRules = readFileSync(path.join(root, 'firestore.rules'), 'utf8').replace(/\r\n/g, '\n');
  assert.ok(files.some(file => file.content.replace(/\r\n/g, '\n') === localRules),
    'Published rules must match the emulator-tested local source.');
  console.log('PASS: deployed Firestore rules match the tested source.');

  const { Client } = require(path.join(cliRoot, 'lib', 'apiv2'));
  const client = new Client({ urlPrefix: 'https://firestore.googleapis.com', apiVersion: 'v1' });
  const response = await client.get(
    `/projects/${project}/databases/(default)/collectionGroups/dangerReports/indexes`,
    { skipLog: { resBody: true } });
  const expected = JSON.parse(readFileSync(path.join(root, 'firestore.indexes.json'), 'utf8')).indexes;
  for (const index of expected) {
    const found = (response.body.indexes || []).find(value =>
      value.queryScope === index.queryScope &&
      JSON.stringify(value.fields.filter(field => field.fieldPath !== '__name__')) ===
        JSON.stringify(index.fields));
    assert.ok(found, 'Each required reporting index must be deployed.');
    console.log(`INDEX: ${index.fields.map(field => field.fieldPath).join(' + ')} = ${found.state}`);
    if (found.state !== 'READY') {
      console.log('PENDING: Firebase is still building a reporting index; re-run before live acceptance.');
      process.exitCode = 2;
      return;
    }
  }
  if (!process.argv.includes('--run-live')) return;

  const options = readFileSync(path.join(root, 'lib', 'firebase_options.dart'), 'utf8');
  const web = options.match(/static const FirebaseOptions web = FirebaseOptions\(([\s\S]*?)\);/)[1];
  assert.equal(web.match(/projectId: '([^']+)'/)[1], project);
  const apiKey = web.match(/apiKey: '([^']+)'/)[1];
  let token;
  async function request(label, url, body, bearer, status = 200) {
    const result = await fetch(url, {
      method: 'POST', headers: { 'Content-Type': 'application/json',
        ...(bearer ? { Authorization: `Bearer ${bearer}` } : {}) },
      body: JSON.stringify(body), signal: AbortSignal.timeout(20000),
    });
    assert.equal(result.status, status, `${label}: unexpected HTTP status.`);
    return result.json();
  }
  async function auth(action, body) {
    return request(`Auth ${action}`,
      `https://identitytoolkit.googleapis.com/v1/accounts:${action}?key=${apiKey}`, body);
  }
  const endpoint = `https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents:runQuery`;
  try {
    const account = await auth('signUp', {
      email: `safespot-query-${randomUUID()}@example.com`,
      password: `SafeSpot-Aa9!${randomBytes(24).toString('hex')}`, returnSecureToken: true,
    });
    token = account.idToken;
    assert.ok(token && account.localId, 'The disposable reader must be authenticated.');
    const cutoff = new Date(Date.now() - 3600000).toISOString();
    const mapQuery = { structuredQuery: {
      from: [{ collectionId: 'dangerReports' }],
      where: { compositeFilter: { op: 'AND', filters: [
        { fieldFilter: { field: { fieldPath: 'indexCells' }, op: 'ARRAY_CONTAINS_ANY',
          value: { arrayValue: { values: [{ integerValue: '0' }] } } } },
        { fieldFilter: { field: { fieldPath: 'confirmedAt' }, op: 'GREATER_THAN',
          value: { timestampValue: cutoff } } },
      ] } },
      orderBy: [{ field: { fieldPath: 'confirmedAt' }, direction: 'DESCENDING' }],
      // This is a diagnostic only: avoid downloading other users' report data.
      limit: 1,
    } };
    await request('Signed-in spatial query', endpoint, mapQuery, token);
    await request('Signed-in own history query', endpoint, { structuredQuery: {
      from: [{ collectionId: 'dangerReports' }],
      where: { fieldFilter: { field: { fieldPath: 'reporterId' }, op: 'EQUAL',
        value: { stringValue: account.localId } } },
      orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }], limit: 1,
    } }, token);
    await request('Anonymous spatial query denied', endpoint, mapQuery, undefined, 403);
    console.log('PASS: real signed-in spatial/history queries succeed; anonymous access is denied.');
    const documents = endpoint.slice(0, -':runQuery'.length);
    const nearbyQuery = { structuredQuery: {
      from: [{ collectionId: 'nearbyAlerts' }],
      orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }], limit: 1,
    } };
    await request('Own nearby inbox query', `${documents}/users/${account.localId}:runQuery`, nearbyQuery, token);
    await request('Other nearby inbox denied', `${documents}/users/permission-probe-other-user:runQuery`, nearbyQuery, token, 403);
    const areaQuery = { structuredQuery: {
      from: [{ collectionId: 'organizationAreaAlerts' }],
      orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }], limit: 1,
    } };
    await request('Own organization area inbox query', `${documents}/users/${account.localId}:runQuery`, areaQuery, token);
    await request('Other organization area inbox denied', `${documents}/users/permission-probe-other-user:runQuery`, areaQuery, token, 403);
    console.log('PASS: real organization-area inbox query succeeds; other-user area inbox access is denied.');
    await request('Student organization alerts denied', `${documents}/organizations/permission-probe-organization:runQuery`, {
      structuredQuery: { from: [{ collectionId: 'reportAlerts' }],
        orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }], limit: 1 },
    }, token, 403);
    console.log('PASS: real private nearby-inbox query succeeds; other-user inbox and manager-only alerts are denied.');
    console.log('No incident reports or profiles were created or modified.');
  } finally {
    if (token) {
      await auth('delete', { idToken: token });
      console.log('CLEANUP: disposable Auth reader removed.');
    }
  }
}

main().catch(error => {
  // Do not print API response bodies, report data, keys or access tokens.
  console.error(`Reporting deployment check failed (HTTP ${error.status || 'read/assertion error'}).`);
  process.exitCode = 1;
});
