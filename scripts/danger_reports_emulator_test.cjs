'use strict';

// No npm dependencies, production configuration, CLI credentials, or email APIs.
// Run from the repository root:
// firebase emulators:exec --only auth,firestore --project demo-safespot \
//   --config firebase.emulators.json 'node scripts/danger_reports_emulator_test.cjs'
// Windows: set JAVA_HOME and prepend its bin to PATH in the invoking process.
// REST reference: https://firebase.google.com/docs/firestore/reference/rest/v1/Write
// Emulator limits: https://firebase.google.com/docs/emulator-suite/connect_firestore
// In particular, the emulator does not enforce production composite indexes.

const assert = require('node:assert/strict');
const http = require('node:http');
const { randomBytes, randomUUID } = require('node:crypto');

const PROJECT = 'demo-safespot';
const HOUR = 60 * 60 * 1000;

function emulatorEndpoint(variable) {
  const raw = process.env[variable];
  const match = /^(127\.0\.0\.1|localhost|\[::1\]):([1-9]\d{0,4})$/.exec(raw || '');
  assert.ok(match && Number(match[2]) <= 65535,
    `Safety: ${variable} must explicitly name a loopback host and port (no URL).`);
  // Resolve localhost ourselves; never trust DNS, redirects, or proxy variables.
  return { hostname: match[1] === '[::1]' ? '::1' : '127.0.0.1', port: Number(match[2]) };
}

function environment() {
  assert.equal(process.env.GCLOUD_PROJECT, PROJECT,
    'Safety: GCLOUD_PROJECT must be demo-safespot; invoke with --project demo-safespot.');
  for (const key of ['GOOGLE_CLOUD_PROJECT', 'GCP_PROJECT', 'FIREBASE_PROJECT', 'FIREBASE_PROJECT_ID']) {
    if (process.env[key] !== undefined) {
      assert.ok(process.env[key] === PROJECT, `Safety: ${key} must be demo-safespot.`);
    }
  }
  if (process.env.FIREBASE_CONFIG) {
    let config;
    try { config = JSON.parse(process.env.FIREBASE_CONFIG); } catch {
      throw new Error('Safety: FIREBASE_CONFIG must be inline JSON naming demo-safespot.');
    }
    assert.ok(config?.projectId === PROJECT,
      'Safety: FIREBASE_CONFIG must name demo-safespot.');
  }
  return {
    auth: emulatorEndpoint('FIREBASE_AUTH_EMULATOR_HOST'),
    firestore: emulatorEndpoint('FIRESTORE_EMULATOR_HOST'),
  };
}

// Deliberately use node:http: requests cannot follow redirects or use proxy envs.
// Never surface response bodies, Authorization headers, passwords, or JWTs.
function request(endpoint, path, method = 'GET', body, bearer) {
  assert.ok(path.startsWith('/') && !path.startsWith('//'), 'Only local API paths are allowed.');
  return new Promise((resolve, reject) => {
    const encoded = body === undefined ? undefined : JSON.stringify(body);
    const req = http.request({
      ...endpoint, path, method, agent: false,
      headers: {
        'Content-Type': 'application/json',
        ...(encoded === undefined ? {} : { 'Content-Length': Buffer.byteLength(encoded) }),
        ...(bearer ? { Authorization: `Bearer ${bearer}` } : {}),
      },
    }, (res) => {
      let text = '';
      res.setEncoding('utf8');
      res.on('data', (chunk) => { text += chunk; });
      res.on('error', () => reject(new Error('Local emulator response failed.')));
      res.on('end', () => {
        let data;
        try { data = text ? JSON.parse(text) : {}; } catch {
          reject(new Error(`Local emulator returned non-JSON (HTTP ${res.statusCode}).`));
          return;
        }
        resolve({ status: res.statusCode, data });
      });
    });
    // Concurrent emulator transactions can hold locks for 30 seconds.
    req.setTimeout(45000, () => req.destroy());
    req.on('error', () => reject(new Error('Local emulator request failed or timed out.')));
    req.end(encoded);
  });
}

function expectStatus(response, expected, label) {
  const code = /^[A-Z_]+$/.test(response.data?.error?.status || '')
    ? response.data.error.status : 'no-status';
  assert.equal(response.status, expected, `${label}: HTTP ${response.status} (${code}), expected ${expected}.`);
  return response.data;
}

function denied(response, label) {
  expectStatus(response, 403, label);
  assert.equal(response.data.error?.status, 'PERMISSION_DENIED', `${label}: must be a rules denial.`);
}

const string = (value) => ({ stringValue: value });
const integer = (value) => ({ integerValue: String(value) });
const timestamp = (value) => ({ timestampValue: new Date(value).toISOString() });
const point = (latitude, longitude) => ({ geoPointValue: { latitude, longitude } });
const array = (values) => ({ arrayValue: { values: values.map(integer) } });

// Same numeric quadtree contract as ReportGrid.ancestorCells and the rules.
function cellsFor({ latitude, longitude }) {
  return Array.from({ length: 13 }, (_, level) => {
    const n = 2 ** level;
    const row = Math.min(n - 1, Math.floor(((latitude + 90) / 180) * n));
    const column = Math.min(n - 1, Math.floor(((longitude + 180) / 360) * n));
    return (n * n - 1) / 3 + row * n + column;
  });
}

function fieldFilter(fieldPath, op, value) {
  return { fieldFilter: { field: { fieldPath }, op, value } };
}

async function main() {
  // All safety checks finish before the first network request or fixture write.
  const endpoints = environment();
  const root = `projects/${PROJECT}/databases/(default)/documents`;
  const api = `/v1/${root}`;
  const run = `danger-emulator-${randomUUID()}`;
  const documents = new Set();
  const accounts = [];
  const transactions = new Set();
  let passed = 0;
  let failed = 0;
  const near = { latitude: 51.5, longitude: -0.12 };
  const remote = { latitude: -33.8, longitude: 151.2 };
  const name = (suffix) => {
    const result = `${root}/dangerReports/${run}-${suffix}`;
    documents.add(result);
    return result;
  };
  const firestore = (suffix, method, body, user) =>
    request(endpoints.firestore, `${api}${suffix}`, method, body, user?.token);
  const commit = (writes, user, transaction) =>
    firestore(':commit', 'POST', { writes, ...(transaction ? { transaction } : {}) }, user);
  const read = async (document, user, transaction) => {
    if (transaction) {
      // The emulator's GET ?transaction= adapter cannot decode protobuf bytes.
      // batchGet accepts the same transaction in its JSON body.
      const response = await firestore(':batchGet', 'POST', { documents: [document], transaction }, user);
      if (response.status !== 200) return response;
      const result = response.data.find((row) => row.found || row.missing);
      assert.ok(result, 'Transactional batchGet must return a found or missing document.');
      return result.found ? { status: 200, data: result.found } : { status: 404, data: {} };
    }
    assert.ok(document.startsWith(`${root}/`), 'Only this emulator project can be read.');
    return firestore(`/${document.slice(root.length + 1)}`, 'GET', undefined, user);
  };
  const admin = { token: 'owner' }; // Emulator-only bypass; never used for client assertions.

  function fields(user, location = near) {
    return {
      reporterId: string(user.uid), type: string('fire'), location: { geoPointValue: location },
      radiusMeters: integer(15), details: string('Disposable emulator test fixture'),
      extensionCount: integer(0), indexCells: array(cellsFor(location)),
    };
  }

  function createWrite(document, user, patch = {}, location = near) {
    return {
      update: { name: document, fields: { ...fields(user, location), ...patch } },
      currentDocument: { exists: false },
      updateTransforms: ['createdAt', 'confirmedAt']
        .filter((field) => !Object.hasOwn(patch, field))
        .map((fieldPath) => ({ fieldPath, setToServerValue: 'REQUEST_TIME' })),
    };
  }

  function renewalWrite(document, count, patch = {}, literalConfirmation) {
    const updated = { extensionCount: integer(count), ...patch };
    if (literalConfirmation) updated.confirmedAt = timestamp(literalConfirmation);
    return {
      update: { name: document, fields: updated },
      updateMask: { fieldPaths: Object.keys(updated) },
      currentDocument: { exists: true },
      ...(literalConfirmation ? {} : {
        updateTransforms: [{ fieldPath: 'confirmedAt', setToServerValue: 'REQUEST_TIME' }],
      }),
    };
  }

  function removalWrite(document, patch = {}) {
    return {
      update: { name: document, fields: patch },
      updateMask: { fieldPaths: Object.keys(patch) },
      currentDocument: { exists: true },
      ...(!Object.hasOwn(patch, 'removedAt') ? {
        updateTransforms: [{ fieldPath: 'removedAt', setToServerValue: 'REQUEST_TIME' }],
      } : {}),
    };
  }

  async function seedExpired(document, user, count = 0) {
    const createdAt = timestamp(Date.now() - 3 * HOUR);
    const confirmedAt = timestamp(Date.now() - 2 * HOUR);
    const data = {
      ...fields(user), createdAt, confirmedAt, extensionCount: integer(count),
    };
    expectStatus(await commit([{ update: { name: document, fields: data } }], admin), 200,
      'Seed exact expired fixture with emulator admin');
    return data;
  }

  async function query(structuredQuery, user) {
    return firestore(':runQuery', 'POST', { structuredQuery }, user);
  }

  function nearbyQuery(location, cutoff = Date.now() - HOUR) {
    // A finest-level local viewport cell; ARRAY_CONTAINS_ANY matches watchArea.
    const localCells = [cellsFor(location).at(-1)];
    return {
      from: [{ collectionId: 'dangerReports' }],
      where: { compositeFilter: { op: 'AND', filters: [
        fieldFilter('indexCells', 'ARRAY_CONTAINS_ANY', array(localCells)),
        fieldFilter('confirmedAt', 'GREATER_THAN', timestamp(cutoff)),
      ] } },
      orderBy: [{ field: { fieldPath: 'confirmedAt' }, direction: 'DESCENDING' }],
    };
  }

  const historyQuery = (user) => ({
    from: [{ collectionId: 'dangerReports' }],
    where: fieldFilter('reporterId', 'EQUAL', string(user.uid)),
    orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }],
  });
  const queryDocuments = (response, label) => {
    const rows = expectStatus(response, 200, label);
    assert.ok(Array.isArray(rows), `${label}: expected streamed REST query array.`);
    return rows.flatMap((row) => row.document ? [row.document] : []);
  };

  async function test(label, action) {
    try {
      await action();
      passed++;
      console.log(`PASS ${label}`);
    } catch (error) {
      failed++;
      console.error(`FAIL ${label}: ${error.message}`);
    }
  }

  async function begin(user) {
    const data = expectStatus(await firestore(':beginTransaction', 'POST', {
      options: { readWrite: {} },
    }, user), 200, 'Begin client transaction');
    assert.ok(typeof data.transaction === 'string' && data.transaction.length > 0,
      'Begin client transaction must return a transaction.');
    transactions.add(data.transaction);
    return data.transaction;
  }

  async function rollback(transaction, user) {
    expectStatus(await firestore(':rollback', 'POST', { transaction }, user), 200,
      'Release client transaction');
    transactions.delete(transaction);
  }

  async function createAccount(label) {
    const email = `${run}-${label}@example.invalid`;
    const password = `Emulator-Aa9!${randomBytes(24).toString('hex')}`;
    const response = await request(endpoints.auth,
      '/identitytoolkit.googleapis.com/v1/accounts:signUp?key=emulator-only-key', 'POST', {
        email, password,
        returnSecureToken: true,
      });
    const data = expectStatus(response, 200, 'Create disposable Auth emulator account');
    assert.ok(typeof data.idToken === 'string' && typeof data.localId === 'string',
      'Auth emulator must return an account and token.');
    const user = { uid: data.localId, token: data.idToken, email, password };
    accounts.push(user);
    const claims = JSON.parse(Buffer.from(user.token.split('.')[1], 'base64url').toString('utf8'));
    assert.ok(claims.aud === PROJECT && claims.iss === `https://securetoken.google.com/${PROJECT}`,
      'Safety: Auth token must belong to demo-safespot.');
    return user;
  }

  console.log('Local danger report integration tests: demo-safespot; secrets stay in memory.');
  try {
    const alice = await createAccount('a');
    const bob = await createAccount('b');
    assert.notEqual(alice.uid, bob.uid, 'Two distinct disposable users are required.');
    const activeA = name('active-a');
    const activeB = name('active-b');
    const distant = name('remote');
    const expired = name('expired');
    const expiredFields = await seedExpired(expired, alice, 2);

    await test('authenticated creation uses server timestamps in a client transaction', async () => {
      const transaction = await begin(alice);
      try {
        expectStatus(await read(activeA, alice, transaction), 404, 'Read missing generated ID');
        const result = expectStatus(await commit([createWrite(activeA, alice)], alice, transaction),
          200, 'Create report transaction');
        transactions.delete(transaction);
        const doc = expectStatus(await read(activeA, alice), 200, 'Read created report');
        assert.equal(doc.fields.createdAt.timestampValue, doc.fields.confirmedAt.timestampValue,
          'Both transforms must use the same server time.');
        assert.equal(doc.fields.createdAt.timestampValue,
          result.writeResults[0].transformResults[0].timestampValue,
          'Creation must match the server timestamp transform result.');
        assert.equal(doc.fields.confirmedAt.timestampValue,
          result.writeResults[0].transformResults[1].timestampValue,
          'Confirmation must match the server timestamp transform result.');
        assert.ok(Date.parse(doc.fields.confirmedAt.timestampValue) <= Date.parse(result.commitTime),
          'Server request time must not follow the commit time.');
        assert.equal(doc.fields.extensionCount.integerValue, '0');
        assert.equal(doc.fields.radiusMeters.integerValue, '15');
        assert.ok(!Object.hasOwn(doc.fields, 'expiresAt'), 'Expiry must not be persisted.');
      } finally {
        if (transactions.has(transaction)) await rollback(transaction, alice);
      }
    });

    await test('second user creates a nearby report; remote report stays in its region', async () => {
      expectStatus(await commit([createWrite(activeB, bob)], bob), 200, 'Create second user report');
      expectStatus(await commit([createWrite(distant, bob, {}, remote)], bob), 200, 'Create remote report');
    });

    const validFixtures = [
      ['homicide', { latitude: -90, longitude: -180 }, ''],
      ['accident', { latitude: 90, longitude: -180 }, 'x'.repeat(300)],
      ['fight', { latitude: 0, longitude: 0 }, 'Local test'],
      ['drugs', { latitude: 0, longitude: 179.999999 }, 'Local test'],
      ['fire', { latitude: 0, longitude: -180 }, 'Local test'],
      ['other', { latitude: -45, longitude: 90 }, '🔥'.repeat(300)],
    ];
    for (const [type, location, details] of validFixtures) {
      await test(`valid ${type} creation accepts boundary coordinates/details`, async () => {
        const document = name(`valid-${type}`);
        expectStatus(await commit([createWrite(document, alice, {
          type: string(type), details: string(details),
        }, location)], alice), 200, 'Create valid boundary report');
        const doc = expectStatus(await read(document, bob), 200, 'Other user reads boundary report');
        assert.equal(doc.fields.details.stringValue, details);
        assert.deepEqual(doc.fields.indexCells, array(cellsFor(location)));
      });
    }

    for (const [label, user] of [['owner', alice], ['other user', bob]]) {
      await test(`${label} queries both nearby active flags and excludes expired/remote flags`, async () => {
        const docs = queryDocuments(await query(nearbyQuery(near), user), 'Nearby active query');
        const names = new Set(docs.map((doc) => doc.name));
        assert.ok(names.has(activeA) && names.has(activeB), 'Both local users must see both active flags.');
        assert.ok(!names.has(distant) && !names.has(expired), 'Nearby results must exclude remote and expired reports.');
        for (const doc of docs) {
          assert.ok(Date.parse(doc.fields.confirmedAt.timestampValue) > Date.now() - HOUR,
            'Query must only return unexpired confirmations.');
        }
      });
      await test(`${label} queries the remote region separately`, async () => {
        const docs = queryDocuments(await query(nearbyQuery(remote), user), 'Remote active query');
        const names = new Set(docs.map((doc) => doc.name));
        assert.ok(names.has(distant), 'Remote region must return the distant flag.');
        assert.ok(!names.has(activeA) && !names.has(activeB), 'Remote region must exclude nearby flags.');
      });
    }

    await test('own ordered history includes expired reports and excludes the other user', async () => {
      const docs = queryDocuments(await query(historyQuery(alice), alice), 'Own history');
      assert.ok(docs.some((doc) => doc.name === activeA) && docs.some((doc) => doc.name === expired),
        'Own history must retain active and expired reports.');
      assert.ok(docs.every((doc) => doc.fields.reporterId.stringValue === alice.uid),
        'Own history query must only return this reporter.');
      const times = docs.map((doc) => Date.parse(doc.fields.createdAt.timestampValue));
      assert.deepEqual(times, [...times].sort((a, b) => b - a), 'History must be newest first.');
    });

    await test('anonymous direct read, nearby query, history query, and create are denied', async () => {
      denied(await read(activeA), 'Anonymous read');
      denied(await query(nearbyQuery(near)), 'Anonymous nearby query');
      denied(await query(historyQuery(alice)), 'Anonymous history query');
      denied(await commit([createWrite(name('anonymous-create'), alice)]), 'Anonymous create');
    });

    const forgedCreates = [
      ['reporter identity', { reporterId: string(bob.uid) }],
      ['createdAt', { createdAt: timestamp(Date.now() - HOUR) }],
      ['confirmedAt', { confirmedAt: timestamp(Date.now() + HOUR) }],
      ['index cells', { indexCells: array(cellsFor(remote)) }],
      ['index cell count', { indexCells: array([0]) }],
      ['coordinate/index mismatch', { location: { geoPointValue: remote } }],
      ['noncanonical longitude', { location: point(0, 180), indexCells: array(cellsFor({ latitude: 0, longitude: 180 })) }],
      ['type', { type: string('unsupported') }],
      ['radius', { radiusMeters: integer(16) }],
      ['legacy radius on a new report', { radiusMeters: integer(200) }],
      ['removedAt on creation', { removedAt: timestamp(Date.now()) }],
      ['details length', { details: string('x'.repeat(301)) }],
      ['Unicode details length', { details: string('🔥'.repeat(301)) }],
      ['multiline details length', { details: string('x\n'.repeat(150) + 'x') }],
      ['details type', { details: integer(1) }],
      ['initial extension count', { extensionCount: integer(1) }],
      ['extra expiresAt', { expiresAt: timestamp(Date.now() + 10 * HOUR) }],
    ];
    for (const [label, patch] of forgedCreates) {
      await test(`create rejects forged ${label}`, async () => {
        const document = name(`forged-create-${passed}-${failed}`);
        denied(await commit([createWrite(document, alice, patch)], alice), `Forged create ${label}`);
        expectStatus(await read(document, admin), 404, 'Denied create leaves no document');
      });
    }

    await test('nonowner cannot renew an expired report', async () => {
      denied(await commit([renewalWrite(expired, 3)], bob), 'Nonowner renewal');
    });
    await test('owner cannot renew before expiry', async () => {
      denied(await commit([renewalWrite(activeA, 1)], alice), 'Early renewal');
    });

    const forbiddenRenewals = [
      ['createdAt', { createdAt: timestamp(Date.now() - HOUR) }],
      ['index cells', { indexCells: array(cellsFor(remote)) }],
      ['coordinates with matching cells', { location: { geoPointValue: remote }, indexCells: array(cellsFor(remote)) }],
      ['type', { type: string('other') }],
      ['radius', { radiusMeters: integer(201) }],
      ['details', { details: string('Changed after creation') }],
      ['reporter identity', { reporterId: string(bob.uid) }],
      ['extra expiresAt', { expiresAt: timestamp(Date.now() + 10 * HOUR) }],
    ];
    for (const [label, patch] of forbiddenRenewals) {
      await test(`renewal rejects changed ${label}`, async () => {
        denied(await commit([renewalWrite(expired, 3, patch)], alice), `Changed ${label}`);
      });
    }
    for (const count of [2, 4, -1]) {
      await test(`renewal rejects extension count ${count} instead of +1`, async () => {
        denied(await commit([renewalWrite(expired, count)], alice), 'Invalid extension count');
      });
    }
    await test('renewal rejects a forged confirmation timestamp', async () => {
      denied(await commit([renewalWrite(expired, 3, {}, Date.now() + HOUR)], alice),
        'Forged renewal timestamp');
    });
    await test('all rejected renewals leave the expired fixture unchanged', async () => {
      const doc = expectStatus(await read(expired, alice), 200, 'Read unmodified expired report');
      assert.deepEqual(doc.fields, expiredFields);
    });

    await test('owner renews after expiry in a transaction; only timestamp and +1 change', async () => {
      const transaction = await begin(alice);
      try {
        const before = expectStatus(await read(expired, alice, transaction), 200, 'Transaction read');
        const next = Number(before.fields.extensionCount.integerValue) + 1;
        const result = expectStatus(await commit([renewalWrite(expired, next)], alice, transaction),
          200, 'Expired renewal transaction');
        transactions.delete(transaction);
        const after = expectStatus(await read(expired, bob), 200, 'Other user reads renewed report');
        assert.equal(after.fields.extensionCount.integerValue, '3');
        assert.equal(after.fields.confirmedAt.timestampValue,
          result.writeResults[0].transformResults[0].timestampValue,
          'Renewal must match the server timestamp transform result.');
        assert.ok(Date.parse(after.fields.confirmedAt.timestampValue) <= Date.parse(result.commitTime));
        assert.ok(Date.parse(after.fields.confirmedAt.timestampValue) > Date.now() - HOUR);
        const immutable = (data) => Object.fromEntries(Object.entries(data)
          .filter(([key]) => !['confirmedAt', 'extensionCount'].includes(key)));
        assert.deepEqual(immutable(after.fields), immutable(before.fields), 'Renewal preserves all report content.');
        const docs = queryDocuments(await query(nearbyQuery(near), bob), 'Renewed nearby query');
        assert.ok(docs.some((doc) => doc.name === expired), 'Renewed report must reappear for nearby users.');
        denied(await commit([renewalWrite(expired, 4)], alice), 'Immediate second renewal');
      } finally {
        if (transactions.has(transaction)) await rollback(transaction, alice);
      }
    });

    await test('concurrent renewals commit exactly once with an optimistic transaction precondition', async () => {
      const document = name('concurrent');
      await seedExpired(document, alice, 5);
      // Flutter mobile transactions use optimistic document-version preconditions.
      // Two reads of the same version model two clients before either commits.
      const reads = await Promise.all([read(document, alice), read(document, alice)]);
      const snapshots = reads.map((response) => expectStatus(response, 200, 'Concurrent read'));
      assert.equal(snapshots[0].updateTime, snapshots[1].updateTime);
      const writes = snapshots.map((snapshot) => ({
        ...renewalWrite(document, Number(snapshot.fields.extensionCount.integerValue) + 1),
        currentDocument: { updateTime: snapshot.updateTime },
      }));
      const attempts = await Promise.all(writes.map((write) => commit([write], alice)));
      assert.equal(attempts.filter((response) => response.status === 200).length, 1,
        'Exactly one concurrent version-checked renewal may commit.');
      const loser = attempts.find((response) => response.status !== 200);
      assert.ok(['FAILED_PRECONDITION', 'ABORTED', 'PERMISSION_DENIED'].includes(loser.data.error?.status),
        'Losing renewal must fail its version precondition or renewal gate.');
      const after = expectStatus(await read(document, alice), 200, 'Read race result');
      assert.equal(after.fields.extensionCount.integerValue, '6', 'Race must add exactly one extension.');
      denied(await commit([renewalWrite(document, 7)], alice), 'Retried loser after refresh');
    });

    await test('other users and anonymous users cannot remove a flag', async () => {
      denied(await commit([removalWrite(activeA)], bob), 'Other-user removal');
      denied(await commit([removalWrite(activeA)], null), 'Anonymous removal');
    });
    for (const [label, patch] of [
      ['forged removal time', { removedAt: timestamp(Date.now() + HOUR) }],
      ['radius', { radiusMeters: integer(16) }],
      ['category', { type: string('other') }],
      ['owner', { reporterId: string(bob.uid) }],
      ['details', { details: string('Changed during removal') }],
      ['TTL', { expiresAt: timestamp(Date.now() + HOUR) }],
    ]) {
      await test(`removal rejects changed ${label}`, async () => {
        denied(await commit([removalWrite(activeA, patch)], alice), label);
      });
    }
    await test('owner removes an active flag using only a server timestamp; history remains readable', async () => {
      const before = expectStatus(await read(activeA, alice), 200, 'Read flag before removal');
      const result = expectStatus(await commit([removalWrite(activeA)], alice), 200, 'Owner removal');
      const after = expectStatus(await read(activeA, bob), 200, 'Other user observes removal');
      assert.equal(after.fields.removedAt.timestampValue,
        result.writeResults[0].transformResults[0].timestampValue);
      const { removedAt, ...retained } = after.fields;
      assert.deepEqual(retained, before.fields, 'Removal must retain all original history data.');
      assert.ok(removedAt, 'Clients filter removedAt records out of live circles/flags.');
      denied(await commit([removalWrite(activeA)], alice), 'Changing an existing removal timestamp');
      denied(await commit([removalWrite(activeA, { removedAt: { nullValue: null } })], alice), 'Undo removal');
    });
    await test('an expired removed flag cannot be extended or restored', async () => {
      const document = name('removed-expired');
      await seedExpired(document, alice);
      expectStatus(await commit([removalWrite(document)], alice), 200, 'Remove expired flag');
      denied(await commit([renewalWrite(document, 1)], alice), 'Renew removed flag');
    });
    await test('owner can remove a legacy 200 m flag without rewriting its contents', async () => {
      const document = name('removed-legacy');
      await seedExpired(document, alice);
      expectStatus(await commit([{
        update: { name: document, fields: { radiusMeters: integer(200) } },
        updateMask: { fieldPaths: ['radiusMeters'] },
      }], admin), 200, 'Seed legacy radius');
      expectStatus(await commit([removalWrite(document)], alice), 200, 'Remove legacy flag');
      const after = expectStatus(await read(document, alice), 200, 'Read legacy history');
      assert.equal(after.fields.radiusMeters.integerValue, '200');
      assert.ok(after.fields.removedAt);
    });

    await test('clients cannot delete history, including their own reports', async () => {
      denied(await commit([{ delete: activeA }], alice), 'Owner delete');
      denied(await commit([{ delete: activeA }], bob), 'Other user delete');
    });

    // Organization notifications use the same atomic commit as the report,
    // without granting students permission to send arbitrary inbox messages.
    const managers = await Promise.all(['manager-a1', 'manager-a2', 'manager-b'].map(createAccount));
    for (const manager of managers) {
      expectStatus(await request(endpoints.auth,
        `/identitytoolkit.googleapis.com/v1/projects/${PROJECT}/accounts:update`, 'POST',
        { localId: manager.uid, customAttributes: JSON.stringify({ admin: true }) }, 'owner'),
        200, 'Emulator admin grants manager claim');
      const signedIn = expectStatus(await request(endpoints.auth,
        '/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=emulator-only-key', 'POST',
        { email: manager.email, password: manager.password, returnSecureToken: true }), 200, 'Refresh manager token');
      manager.token = signedIn.idToken;
    }
    const [managerA1, managerA2, managerB] = managers;
    const unitA = `school-${run}-a`, unitB = `school-${run}-b`;
    const unitPath = (id) => { const doc = `${root}/organizations/${id}`; documents.add(doc); return doc; };
    const profilePath = (user) => { const doc = `${root}/users/${user.uid}`; documents.add(doc); return doc; };
    const alertPath = (unit, report) => {
      const doc = `${root}/organizations/${unit}/reportAlerts/${report.split('/').at(-1)}`;
      documents.add(doc); return doc;
    };
    const catalogWrite = (id, user) => ({ update: { name: unitPath(id), fields: {
      name: string(id === unitA ? 'Emulator School A' : 'Emulator School B'), createdBy: string(user.uid),
    } }, updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }] });
    const selectWrite = (user, unit) => ({ update: { name: profilePath(user), fields: {
      organizationId: unit === null ? { nullValue: null } : string(unit),
    } }, updateMask: { fieldPaths: ['organizationId'] } });
    const organizationAlertWrite = (report, user, unit, patch = {}, location = near) => ({
      update: { name: alertPath(unit, report), fields: {
        reportId: string(report.split('/').at(-1)), reporterId: string(user.uid),
        organizationId: string(unit), incidentType: string('fire'),
        details: fields(user, location).details, location: fields(user, location).location, ...patch,
      } }, currentDocument: { exists: false },
      updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
    });
    for (const user of [alice, bob, ...managers]) {
      expectStatus(await commit([{ update: { name: profilePath(user), fields: {
        email: string(user.email), displayName: string('Disposable fixture'),
        role: string(managers.includes(user) ? 'admin' : 'user'),
      } } }], user), 200, 'Create real-rule protected profile');
    }
    await test('only approved managers can add organizations', async () => {
      denied(await commit([catalogWrite(unitA, alice)], alice), 'Student cannot add catalog entries');
      expectStatus(await commit([catalogWrite(unitA, managerA1)], managerA1), 200, 'Manager adds school A');
      expectStatus(await commit([catalogWrite(unitB, managerB)], managerB), 200, 'Manager adds school B');
    });
    await test('students and managers select units without granting themselves admin access', async () => {
      for (const user of [alice, bob, managerA1, managerA2]) {
        expectStatus(await commit([selectWrite(user, unitA)], user), 200, 'Select A');
      }
      expectStatus(await commit([selectWrite(managerB, unitB)], managerB), 200, 'Select B');
      denied(await commit([{ update: { name: profilePath(alice), fields: {
        role: string('admin'), organizationId: string(unitA),
      } }, updateMask: { fieldPaths: ['role', 'organizationId'] } }], alice), 'Self-promotion via selection');
      denied(await commit([selectWrite(alice, 'does-not-exist')], alice), 'Unknown unit');
    });
    const unitReport = name('organization-valid');
    await test('organization reports require a matching atomic alert', async () => {
      denied(await commit([createWrite(unitReport, alice, { organizationId: string(unitA) })], alice), 'Omitted alert');
      denied(await commit([organizationAlertWrite(unitReport, alice, unitA)], alice), 'Spoof alert without report');
      denied(await commit([
        createWrite(unitReport, alice, { organizationId: string(unitA) }),
        organizationAlertWrite(unitReport, alice, unitA, { details: string('Fabricated message') }),
      ], alice), 'Alert contents must match report');
      denied(await commit([createWrite(name('organization-omitted'), alice)], alice), 'Cannot omit selected organization');
      expectStatus(await commit([
        createWrite(unitReport, alice, { organizationId: string(unitA) }),
        organizationAlertWrite(unitReport, alice, unitA),
      ], alice), 200, 'Atomic report and alert');
    });
    await test('every same-unit manager can read alerts; other units and students cannot', async () => {
      for (const manager of [managerA1, managerA2]) {
        expectStatus(await read(alertPath(unitA, unitReport), manager), 200, 'Same unit manager');
      }
      denied(await read(alertPath(unitA, unitReport), managerB), 'Other unit manager');
      denied(await read(alertPath(unitA, unitReport), alice), 'Student alert access');
      denied(await read(alertPath(unitA, unitReport), null), 'Anonymous alert access');
    });
    await test('atomic unit reports work at poles and maximum Unicode detail length', async () => {
      for (const latitude of [-90, 0, 90]) {
        const report = name(`unit-boundary-${latitude}`);
        const location = { latitude, longitude: 179.999999 };
        const patch = { details: string('🧭'.repeat(300)) };
        expectStatus(await commit([
          createWrite(report, alice, { ...patch, organizationId: string(unitA) }, location),
          organizationAlertWrite(report, alice, unitA, patch, location),
        ], alice), 200, 'Unit report boundary and rule evaluation budget');
      }
    });
    await test('manager inbox alert queries enforce organization access', async () => {
      const alertsQuery = (user) => firestore(`/organizations/${unitA}:runQuery`, 'POST', {
        structuredQuery: {
          from: [{ collectionId: 'reportAlerts' }],
          orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }],
        },
      }, user);
      for (const manager of [managerA1, managerA2]) {
        const alerts = queryDocuments(await alertsQuery(manager), 'Same-unit inbox query');
        assert.ok(alerts.some((document) => document.fields.reportId.stringValue === unitReport.split('/').at(-1)));
      }
      denied(await alertsQuery(managerB), 'Other unit inbox query');
      denied(await alertsQuery(alice), 'Student manager inbox query');
      denied(await alertsQuery(null), 'Anonymous inbox query');
    });
    await test('students cannot forge another unit alert or send arbitrary personal notifications', async () => {
      const report = name('organization-wrong-unit');
      denied(await commit([createWrite(report, alice, { organizationId: string(unitB) }),
        organizationAlertWrite(report, alice, unitB)], alice), 'Wrong unit at report creation');
      const target = `${root}/users/${managerA1.uid}/inbox/${run}-forged`;
      documents.add(target);
      denied(await commit([{ update: { name: target, fields: { title: string('forged'), audience: string('everyone') } } }], alice),
        'Student personal inbox write');
    });
    await test('unit alert read receipts are private and manager-specific', async () => {
      const reportId = unitReport.split('/').at(-1);
      const receipt = `${root}/users/${managerA1.uid}/organizationReportReads/unit:${unitA}:${reportId}`;
      documents.add(receipt);
      expectStatus(await commit([{ update: { name: receipt, fields: {
        organizationId: string(unitA), reportId: string(reportId),
      } }, updateTransforms: [{ fieldPath: 'readAt', setToServerValue: 'REQUEST_TIME' }] }], managerA1), 200, 'Manager read receipt');
      const receipts = queryDocuments(await firestore(`/users/${managerA1.uid}:runQuery`, 'POST', {
        structuredQuery: { from: [{ collectionId: 'organizationReportReads' }],
          where: fieldFilter('organizationId', 'EQUAL', string(unitA)) },
      }, managerA1), 'Own organization read-receipt query');
      assert.equal(receipts.length, 1);
      denied(await read(receipt, managerA2), 'Other manager cannot read receipt');
      const studentReceipt = `${root}/users/${alice.uid}/organizationReportReads/unit:${unitA}:${reportId}`;
      documents.add(studentReceipt);
      denied(await commit([{ update: { name: studentReceipt, fields: {
        organizationId: string(unitA), reportId: string(reportId),
      } }, updateTransforms: [{ fieldPath: 'readAt', setToServerValue: 'REQUEST_TIME' }] }], alice), 'Student manager-receipt write');
      denied(await commit([{ delete: alertPath(unitA, unitReport) }], managerA1), 'Managers cannot delete shared alerts');
    });
    await test('leaving a unit revokes manager alert access and does not rewrite report membership', async () => {
      expectStatus(await commit([selectWrite(managerA1, unitB)], managerA1), 200, 'Switch manager unit');
      denied(await read(alertPath(unitA, unitReport), managerA1), 'Former unit access');
      expectStatus(await read(alertPath(unitA, unitReport), managerA2), 200, 'Other manager still receives alert');
      expectStatus(await commit([selectWrite(alice, unitB)], alice), 200, 'Reporter changes unit');
      const unchanged = expectStatus(await read(unitReport, alice), 200, 'Original report stays in original unit');
      assert.equal(unchanged.fields.organizationId.stringValue, unitA);
    });
    const survey = name('survey');
    const surveyId = survey.split('/').at(-1);
    const voters = [];
    for (let index = 0; index < 10; index++) voters.push(await createAccount(`voter-${index}`));
    const surveyData = { ...fields(alice), createdAt: timestamp(Date.now() - 60000),
      confirmedAt: timestamp(Date.now() - 60000), presentVotes: integer(0), absentVotes: integer(0) };
    expectStatus(await commit([{ update: { name: survey, fields: surveyData } }], admin), 200, 'Seed survey fixture');
    const votePath = (user, report = survey) => {
      const path = `${report}/votes/${user.uid}`; documents.add(path); return path;
    };
    const voteWrite = (user, present, patch = {}, report = survey) => ({
      update: { name: votePath(user, report), fields: {
        isPresent: { booleanValue: present }, round: integer(0), voterLocation: { geoPointValue: near }, ...patch,
      } }, updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
    });
    const countWrite = (yes, no, report = survey) => ({ update: { name: report, fields: {
      presentVotes: integer(yes), absentVotes: integer(no),
    } }, updateMask: { fieldPaths: ['presentVotes', 'absentVotes'] } });
    await test('survey rejects forged totals, unpaired votes and reporter self-votes', async () => {
      denied(await commit([countWrite(0, 10)], voters[0]), 'Forged counters');
      denied(await commit([voteWrite(voters[0], false)], voters[0]), 'Vote without counter increment');
      denied(await commit([voteWrite(alice, false), countWrite(0, 1)], alice), 'Reporter self vote');
      denied(await commit([voteWrite(voters[0], false), countWrite(0, 2)], voters[0]), 'Increment by two');
      denied(await commit([voteWrite(voters[0], false), countWrite(0, 1)], null), 'Anonymous vote');
    });
    await test('survey rejects distant, stale-round and forged-identity votes', async () => {
      denied(await commit([voteWrite(voters[0], false, { voterLocation: { geoPointValue: remote } }), countWrite(0, 1)], voters[0]), 'Distant vote');
      denied(await commit([voteWrite(voters[0], false, { round: integer(1) }), countWrite(0, 1)], voters[0]), 'Wrong period');
      denied(await commit([voteWrite(voters[1], false), countWrite(0, 1)], voters[0]), 'Other account vote');
    });
    await test('ten distinct nearby accounts produce exactly three Yes and seven No', async () => {
      for (let i = 0; i < voters.length; i++) {
        const present = i < 3;
        expectStatus(await commit([voteWrite(voters[i], present), countWrite(Math.min(i + 1, 3), Math.max(i - 2, 0))], voters[i]), 200, 'Atomic distinct vote');
      }
      const result = expectStatus(await read(survey, voters[0]), 200, 'Public aggregate');
      assert.equal(result.fields.presentVotes.integerValue, '3');
      assert.equal(result.fields.absentVotes.integerValue, '7');
    });
    await test('votes cannot be repeated, changed, deleted or read by other users', async () => {
      denied(await commit([voteWrite(voters[0], false), countWrite(3, 8)], voters[0]), 'Second vote');
      denied(await commit([voteWrite(voters[0], true), countWrite(4, 7)], voters[0]), 'Changed answer');
      denied(await commit([{ delete: votePath(voters[0]) }], voters[0]), 'Delete vote to vote again');
      expectStatus(await read(votePath(voters[0]), voters[0]), 200, 'Own private vote');
      denied(await read(votePath(voters[0]), voters[1]), 'Other user cannot read location check');
      denied(await read(votePath(voters[0]), managerA2), 'Manager cannot read private vote');
    });
    await test('expired and removed reports reject survey answers', async () => {
      for (const removed of [false, true]) {
        const report = name(removed ? 'survey-removed' : 'survey-expired');
        expectStatus(await commit([{ update: { name: report, fields: {
          ...surveyData,
          confirmedAt: timestamp(removed ? Date.now() - 60000 : Date.now() - HOUR - 1000),
          ...(removed ? { removedAt: timestamp(Date.now()) } : {}),
        } } }], admin), 200, 'Closed survey fixture');
        denied(await commit([voteWrite(voters[0], false, {}, report), countWrite(0, 1, report)], voters[0]), 'Closed survey');
      }
    });
    await test('renewal starts a fresh survey period without reusing old answers', async () => {
      expectStatus(await commit([{ update: { name: survey, fields: { confirmedAt: timestamp(Date.now() - HOUR - 1000) } },
        updateMask: { fieldPaths: ['confirmedAt'] } }], admin), 200, 'Expire exact fixture');
      expectStatus(await commit([renewalWrite(survey, 1, { presentVotes: integer(0), absentVotes: integer(0) })], alice), 200, 'Renew and reset');
      denied(await commit([voteWrite(voters[0], false), countWrite(0, 1)], voters[0]), 'Prior period cannot vote');
      expectStatus(await commit([voteWrite(voters[0], false, { round: integer(1) }), countWrite(0, 1)], voters[0]), 200, 'One fresh answer');
    });
    const nearbyDoc = (user, id = `${surveyId}:1`) => {
      const path = `${root}/users/${user.uid}/nearbyAlerts/${id}`; documents.add(path); return path;
    };
    const currentSurvey = expectStatus(await read(survey, alice), 200, 'Current report for alert');
    const nearbyWrite = (user, patch = {}, id) => ({ update: { name: nearbyDoc(user, id), fields: {
      reportId: string(surveyId), incidentType: string('fire'), details: surveyData.details,
      location: surveyData.location, reportCreatedAt: surveyData.createdAt,
      confirmedAt: currentSurvey.fields.confirmedAt, extensionCount: integer(1),
      observedLocation: surveyData.location, readAt: { nullValue: null }, ...patch,
    } }, currentDocument: { exists: false }, updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }] });
    await test('nearby alerts require a matching active report within circle overlap distance', async () => {
      denied(await commit([nearbyWrite(voters[0], { observedLocation: { geoPointValue: remote } })], voters[0]), 'Remote alert');
      denied(await commit([nearbyWrite(voters[0], { details: string('Fabricated danger') })], voters[0]), 'Forged event details');
      denied(await commit([nearbyWrite(voters[0], { extensionCount: integer(0) })], voters[0]), 'Stale alert');
      denied(await commit([nearbyWrite(voters[0], {}, 'random')], voters[0]), 'Noncanonical alert ID');
      denied(await commit([nearbyWrite(voters[1])], voters[0]), 'Cannot alert another account');
      expectStatus(await commit([nearbyWrite(voters[0])], voters[0]), 200, 'Nearby alert');
    });
    await test('nearby inbox records are private, readable in order, and content immutable', async () => {
      expectStatus(await read(nearbyDoc(voters[0]), voters[0]), 200, 'Own alert');
      denied(await read(nearbyDoc(voters[0]), voters[1]), 'Private alert location');
      denied(await commit([{ update: { name: nearbyDoc(voters[0]), fields: { details: string('Changed') } },
        updateMask: { fieldPaths: ['details'] } }], voters[0]), 'Cannot forge alert after creation');
      expectStatus(await commit([{ update: { name: nearbyDoc(voters[0]), fields: {} },
        updateTransforms: [{ fieldPath: 'readAt', setToServerValue: 'REQUEST_TIME' }], updateMask: { fieldPaths: [] } }], voters[0]), 200, 'Own read receipt');
      const inbox = queryDocuments(await firestore(`/users/${voters[0].uid}:runQuery`, 'POST', {
        structuredQuery: { from: [{ collectionId: 'nearbyAlerts' }],
          orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }] },
      }, voters[0]), 'Nearby inbox query');
      assert.equal(inbox.length, 1);
    });
    const areaWrite = (unit, center, radius, patch = {}) => ({ update: { name: unitPath(unit), fields: {
      areaCenter: { geoPointValue: center }, areaRadiusMeters: integer(radius), ...patch,
    } }, updateMask: { fieldPaths: ['areaCenter', 'areaRadiusMeters', ...Object.keys(patch)] },
      updateTransforms: [{ fieldPath: 'areaUpdatedAt', setToServerValue: 'REQUEST_TIME' }] });
    await test('only approved managers can configure a bounded organization area', async () => {
      denied(await commit([areaWrite(unitA, near, 500)], bob), 'Student cannot repoint school');
      denied(await commit([areaWrite(unitA, near, 49)], managerA2), 'Radius below minimum');
      denied(await commit([areaWrite(unitA, near, 5001)], managerA2), 'Radius above maximum');
      denied(await commit([areaWrite(unitA, near, 500, { name: string('Renamed') })], managerA2), 'Area change cannot rewrite directory identity');
      expectStatus(await commit([areaWrite(unitA, near, 500)], managerA2), 200, 'Manager configures school');
    });
    const areaDoc = (user, report = survey, unit = unitA, round = 1) => {
      const path = `${root}/users/${user.uid}/organizationAreaAlerts/${unit}:${report.split('/').at(-1)}:${round}`;
      documents.add(path); return path;
    };
    const areaAlertWrite = (user, patch = {}, report = survey, source = currentSurvey.fields, unit = unitA, round = 1) => ({
      update: { name: areaDoc(user, report, unit, round), fields: {
        organizationId: string(unit), reportId: string(report.split('/').at(-1)),
        incidentType: source.type, details: source.details, location: source.location,
        reportCreatedAt: source.createdAt, confirmedAt: source.confirmedAt, extensionCount: integer(round),
        readAt: { nullValue: null }, ...patch,
      } }, currentDocument: { exists: false },
      updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }],
    });
    await test('regular and manager members receive outsiders reports by geographic area', async () => {
      assert.equal(expectStatus(await read(profilePath(alice), admin), 200, 'Reporter membership').fields.organizationId.stringValue, unitB);
      for (const member of [bob, managerA2]) {
        expectStatus(await commit([areaAlertWrite(member)], member), 200, 'Member area alert for report by another organization');
      }
      denied(await commit([areaAlertWrite(alice)], alice), 'Nonmember cannot create school A alert');
      denied(await commit([areaAlertWrite(voters[0])], voters[0]), 'No organization cannot subscribe to school A');
      denied(await commit([areaAlertWrite(managerA2)], bob), 'Cannot create alert in another inbox');
    });
    await test('organization area alerts include the surroundings and reject distant, closed and forged reports', async () => {
      for (const [suffix, meters, allowed, closed] of [
        ['around', 600, true, false], ['distant', 700, false, false], ['closed', 0, false, true],
      ]) {
        const report = name(`area-${suffix}`);
        const location = { latitude: near.latitude + meters / 6371000 * 180 / Math.PI, longitude: near.longitude };
        const source = { ...fields(alice, location), createdAt: timestamp(Date.now() - 60000),
          confirmedAt: timestamp(closed ? Date.now() - HOUR - 1000 : Date.now() - 60000) };
        expectStatus(await commit([{ update: { name: report, fields: source } }], admin), 200, 'Seed exact region fixture');
        const result = await commit([areaAlertWrite(bob, {}, report, source, unitA, 0)], bob);
        if (allowed) expectStatus(result, 200, 'Report in surroundings'); else denied(result, 'Out of bounds or expired');
      }
      denied(await commit([areaAlertWrite(managerA1, { details: string('Fabricated event') })], managerA1), 'Wrong member or event contents');
      const clone = name('area-forgery');
      expectStatus(await commit([{ update: { name: clone, fields: currentSurvey.fields } }], admin), 200, 'Forgery fixture');
      denied(await commit([areaAlertWrite(bob, { details: string('Fabricated event') }, clone)], bob), 'Member cannot fabricate event contents');
      denied(await commit([areaAlertWrite(alice, {}, clone, currentSurvey.fields, unitB)], alice), 'School without configured area');
    });
    await test('organization area inbox and read status are private and event contents immutable', async () => {
      expectStatus(await read(areaDoc(bob), bob), 200, 'Own area alert');
      denied(await read(areaDoc(bob), managerA2), 'Another member cannot read private area inbox');
      denied(await commit([{ update: { name: areaDoc(bob), fields: { details: string('Changed') } },
        updateMask: { fieldPaths: ['details'] } }], bob), 'Cannot alter saved event');
      expectStatus(await commit([{ update: { name: areaDoc(bob), fields: {} }, updateMask: { fieldPaths: [] },
        updateTransforms: [{ fieldPath: 'readAt', setToServerValue: 'REQUEST_TIME' }] }], bob), 200, 'Own area read receipt');
      const inbox = queryDocuments(await firestore(`/users/${bob.uid}:runQuery`, 'POST', {
        structuredQuery: { from: [{ collectionId: 'organizationAreaAlerts' }],
          orderBy: [{ field: { fieldPath: 'createdAt' }, direction: 'DESCENDING' }] },
      }, bob), 'Ordered own organization area inbox');
      assert.ok(inbox.length >= 2);
    });
    await test('leaving an organization stops new area alerts while preserving personal history', async () => {
      expectStatus(await commit([selectWrite(bob, unitB)], bob), 200, 'Leave school A');
      const report = name('area-after-leaving');
      expectStatus(await commit([{ update: { name: report, fields: currentSurvey.fields } }], admin), 200, 'New report after leaving');
      denied(await commit([areaAlertWrite(bob, {}, report)], bob), 'Old unit no longer subscribed');
      expectStatus(await read(areaDoc(bob), bob), 200, 'Own historical alert remains readable');
    });
    await test('mapped organization membership supports geographic alerts and valid member reports', async () => {
      const id = 'place-' + 'b'.repeat(64);
      const profile = profilePath(bob);
      const place = {id:string(id),name:string('Test cafe'),category:string('Food and drink'),
        areaCenter:point(near.latitude,near.longitude),areaRadiusMeters:integer(50)};
      const select = (data) => ({update:{name:profile,fields:{organizationId:string(id),mapPlace:{mapValue:{fields:data}}}},
        updateMask:{fieldPaths:['organizationId','mapPlace']}});
      denied(await commit([select({...place,areaRadiusMeters:integer(5000)})],bob),'Invalid category radius');
      expectStatus(await commit([select(place)],bob),200,'Select map place');
      const report=name('mapped-cafe');
      expectStatus(await commit([createWrite(report,bob,{organizationId:string(id),advisoryRadiusMeters:integer(75)}),
        organizationAlertWrite(report,bob,id)],bob),200,'Mapped member publishes flag and group alert');
      expectStatus(await commit([areaAlertWrite(bob,{},survey,currentSurvey.fields,id,1)],bob),200,'Mapped area alert');
      const resize = (value) => ({update:{name:report,fields:{advisoryRadiusMeters:integer(value)}},
        updateMask:{fieldPaths:['advisoryRadiusMeters']}});
      denied(await commit([resize(50)],alice),'Other user cannot resize');
      denied(await commit([resize(101)],bob),'Oversized radius');
      expectStatus(await commit([resize(5)],bob),200,'Owner resizes');
      expectStatus(await commit([removalWrite(report)],bob),200,'Owner removes');
      denied(await commit([resize(20)],bob),'Removed flag cannot be resized');
      const saved = profile + '/previousOrganizations/' + id;
      documents.add(saved);
      const switchUnit = {update:{name:profile,fields:{organizationId:string(unitB)}},
        updateMask:{fieldPaths:['organizationId','mapPlace']}};
      denied(await commit([{update:{name:saved,fields:{...place,name:string('Wrong name')}}},switchUnit],bob),
        'Cannot rewrite map place details when switching');
      expectStatus(await commit([{update:{name:saved,fields:place}},switchUnit],bob),200,'Save previous map place when switching');
      assert.deepEqual(expectStatus(await read(saved,bob),200,'Read personal map place').fields,place);
      expectStatus(await commit([{delete:saved}],bob),200,'Remove personal map place');
      expectStatus(await commit([select(place)],bob),200,'Rejoin map place');
      expectStatus(await commit([{update:{name:profile,fields:{organizationId:{nullValue:null}}},
        updateMask:{fieldPaths:['organizationId','mapPlace']}}],bob),200,'Leave map place');
    });
    for (const owner of [alice, managerA1]) {
      await test(`${owner === alice ? 'student' : 'manager'} can remove just their previous organization`, async () => {
        const history = (id) => {
          const path = profilePath(owner) + '/previousOrganizations/' + id;
          documents.add(path);
          return path;
        };
        expectStatus(await commit([selectWrite(owner,unitA)],owner),200,'Start in A');
        expectStatus(await commit([selectWrite(bob,unitA)],bob),200,'Second member stays in A');
        const entry = {update:{name:history(unitA),fields:{name:string('Emulator School A')}}};
        denied(await commit([{update:{name:history(unitB),fields:{name:string('Emulator School B')}}}],owner),'Cannot save an unrelated unit');
        expectStatus(await commit([entry,{delete:history(unitB)},selectWrite(owner,unitB)],owner),200,'Switch to B');
        expectStatus(await read(history(unitA),owner),200,'Owner can see previous school');
        for (const other of [bob,managerB]) {
          denied(await read(history(unitA),other),'Personal history is private');
          denied(await commit([{delete:history(unitA)}],other),'Another account cannot remove a personal entry');
        }
        expectStatus(await commit([{delete:history(unitA)}],owner),200,'Remove previous A');
        expectStatus(await read(history(unitA),owner),404,'Personal entry was removed');
        assert.deepEqual(expectStatus(await read(profilePath(owner),owner),200,'Current membership').fields.organizationId,string(unitB));
        assert.deepEqual(expectStatus(await read(profilePath(bob),bob),200,'Other membership').fields.organizationId,string(unitA));
        expectStatus(await read(unitPath(unitA),owner),200,'Shared school still available');
        expectStatus(await commit([selectWrite(owner,null),{delete:history(unitB)}],owner),200,'Leave current school');
      });
    }
    const mediaReport = name('media');
    await seedExpired(mediaReport, alice);
    const mediaWrites = (slot, size, mime = 'video/mp4') => {
      const manifest = mediaReport + '/attachments/' + slot;
      documents.add(manifest);
      const writes = [{ update: { name: manifest, fields: {
        size: integer(size), mime: string(mime), digest: string('a'.repeat(64)),
      } }, updateTransforms: [{ fieldPath: 'createdAt', setToServerValue: 'REQUEST_TIME' }] }];
      for (let pos = 0; pos * 524288 < size; pos++) {
        const part = manifest + '/mediaParts/' + pos;
        documents.add(part);
        writes.push({ update: { name: part, fields: {
          position: integer(pos), payload: { bytesValue: Buffer.alloc(Math.min(524288, size - pos * 524288), pos + 1).toString('base64') },
        } } });
      }
      return writes;
    };
    await test('report owner can attach a full-size video after expiry; signed-in viewer can list and read all parts', async () => {
      const writes = mediaWrites('0', 6 * 1024 * 1024);
      expectStatus(await commit(writes, alice), 200, 'Full attachment commit');
      const queryResult = await firestore('/' + mediaReport.slice(root.length + 1) + ':runQuery', 'POST',
        { structuredQuery: { from: [{ collectionId: 'attachments' }] } }, bob);
      assert.ok(expectStatus(queryResult, 200, 'Read attachment list').some(row => row.document));
      for (const write of writes.slice(1)) {
        const doc = expectStatus(await read(write.update.name, bob), 200, 'Read binary part');
        assert.equal(doc.fields.payload.bytesValue, write.update.fields.payload.bytesValue);
      }
      denied(await read(writes[1].update.name), 'Anonymous binary download');
      denied(await read(writes[0].update.name), 'Anonymous attachment details');
    });
    await test('attachment writes are owner-only, bounded, immutable and atomic', async () => {
      const photo = mediaWrites('1', 1250, 'image/jpeg');
      denied(await commit(photo, bob), 'Other user cannot attach a file');
      denied(await commit(photo), 'Anonymous upload');
      denied(await commit([photo[1]], alice), 'No orphan file parts');
      const bad = structuredClone(photo);
      bad[1].update.fields.payload.bytesValue = 'AQI=';
      denied(await commit(bad, alice), 'Incomplete payload');
      expectStatus(await read(photo[0].update.name, alice), 404, 'No partial attachment visible');
      denied(await commit(mediaWrites('1', 20, 'text/html'), alice), 'Unsupported MIME');
      denied(await commit(mediaWrites('3', 20), alice), 'Fourth slot');
      const oversized = mediaWrites('1', 20);
      oversized[0].update.fields.size = integer(6291457);
      denied(await commit(oversized, alice), 'Oversized manifest');
      expectStatus(await commit(photo, alice), 200, 'Add photo later');
      denied(await commit(photo, alice), 'Cannot overwrite completed attachment');
      denied(await commit([photo[1]], bob), 'Cannot edit payload');
    });
    await test('removing the flag revokes online media reads and further additions', async () => {
      expectStatus(await commit([removalWrite(mediaReport)], alice), 200, 'Remove media report');
      denied(await read(mediaReport + '/attachments/0/mediaParts/0', bob), 'Removed media hidden');
      denied(await commit(mediaWrites('2', 10), alice), 'Cannot add to removed flag');
    });
  } finally {
    // Only this run's exact IDs/accounts are removed; no shared-emulator flush.
    for (const transaction of transactions) {
      await test('cleanup open transaction', () => rollback(transaction, accounts[0]));
    }
    await test('cleanup exact disposable Firestore documents', async () => {
      const names = [...documents];
      for (let offset = 0; offset < names.length; offset += 100) {
        expectStatus(await commit(names.slice(offset, offset + 100).map((document) => ({ delete: document })),
          admin), 200, 'Remove exact fixture documents');
      }
      for (const document of names) {
        expectStatus(await read(document, admin), 404, 'Verify fixture removed');
      }
    });
    for (const user of accounts) {
      await test('cleanup disposable Auth emulator account', async () => {
        expectStatus(await request(endpoints.auth,
          '/identitytoolkit.googleapis.com/v1/accounts:delete?key=emulator-only-key',
          'POST', { idToken: user.token }), 200, 'Delete disposable account');
      });
    }
    console.log(`Danger report emulator tests: ${passed} passed, ${failed} failed.`);
    if (failed) process.exitCode = 1;
  }
}

main().catch((error) => {
  console.error(`FAIL emulator test setup: ${error.message}`);
  process.exitCode = 1;
});
