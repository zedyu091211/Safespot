// Read-only by default. Explicit flags change only email-related fields.
// Never writes SMTP credentials, access tokens or reset links to logs.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const path = require('node:path');

async function main() {
  const project = 'safespot-38924';
  const cliRoot = process.env.FIREBASE_TOOLS_DIR ||
    path.join(process.env.APPDATA, 'npm', 'node_modules', 'firebase-tools');
  const firebase = require(cliRoot);
  // Initialize the existing CLI login; never extract or save its access token.
  await firebase.firestore.databases.get('(default)', { project, nonInteractive: true });
  const { Client } = require(path.join(cliRoot, 'lib', 'apiv2'));
  const client = new Client({
    urlPrefix: 'https://identitytoolkit.googleapis.com', apiVersion: 'admin/v2',
  });
  const resource = `/projects/${project}/config`;
  const privateLogs = { skipLog: { body: true, resBody: true, queryParams: true } };
  const read = async () => (await client.get(resource, privateLogs)).body;
  let config = await read();

  if (process.argv.includes('--restore-default-sender')) {
    const callbackUri = config.notification.sendEmail.callbackUri;
    await client.patch(resource, {
      notification: { sendEmail: {
        method: 'DEFAULT', dnsInfo: { useCustomDomain: false },
      } },
    }, { ...privateLogs, queryParams: { updateMask:
      'notification.sendEmail.method,notification.sendEmail.dnsInfo.useCustomDomain' } });
    config = await read();
    assert.equal(config.notification.sendEmail.method, 'DEFAULT');
    assert.equal(config.notification.sendEmail.dnsInfo?.useCustomDomain || false, false);
    assert.equal(config.notification.sendEmail.callbackUri, callbackUri);
    console.log('PASS: Firebase default email delivery restored; action handler unchanged.');
  }

  if (process.argv.includes('--apply-template')) {
    const template = JSON.parse(readFileSync(
      path.join(__dirname, '..', 'firebase', 'password_reset_template.json'), 'utf8'));
    assert.match(template.body, /%LINK%/);
    const before = config.notification.sendEmail;
    const updateMask = Object.keys(template)
      .map(key => `notification.sendEmail.resetPasswordTemplate.${key}`).join(',');
    await client.patch(resource, {
      notification: { sendEmail: {
        resetPasswordTemplate: template,
      } },
    }, { ...privateLogs, queryParams: { updateMask } });
    config = await read();
    const after = config.notification.sendEmail;
    assert.equal(after.callbackUri, before.callbackUri, 'Do not replace the working action handler.');
    for (const [key, value] of Object.entries(template)) {
      assert.equal(after.resetPasswordTemplate[key] || '', value);
    }
    console.log('PASS: SafeSpot reset template applied and verified.');
  }

  const email = config.notification?.sendEmail || {};
  const smtp = email.smtp || {};
  console.log(JSON.stringify({
    project,
    passwordSignInEnabled: config.signIn?.email?.enabled,
    deliveryMethod: email.method,
    senderDisplayName: email.resetPasswordTemplate?.senderDisplayName,
    subject: email.resetPasswordTemplate?.subject,
    callbackUri: email.callbackUri,
    customDomainEnabled: email.dnsInfo?.useCustomDomain || false,
    pendingDomain: email.dnsInfo?.pendingCustomDomain,
    ...(email.method === 'CUSTOM_SMTP' ? { smtp: {
      host: smtp.host, port: smtp.port, securityMode: smtp.securityMode,
      senderDomain: smtp.senderEmail?.split('@')[1],
      usernameConfigured: !!smtp.username, passwordConfigured: !!smtp.password,
    } } : {}),
  }, null, 2));
}

main().catch(error => {
  // API errors can include response bodies or credentials; do not dump them.
  const code = error.context?.body?.error?.message?.match(/^[A-Z][A-Z_0-9]+/)?.[0];
  console.error(`Email configuration check failed (HTTP ${error.status || 'unknown'}, ${code || 'see Firebase Console'}).`);
  process.exitCode = 1;
});
