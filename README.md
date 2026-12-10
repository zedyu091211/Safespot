# SafeSpot

SafeSpot is a Flutter app for sharing community safety reports. Drop a flag on the map, attach a photo or short video, and get alerts for nearby incidents or your school's area. The app supports English, Chinese, and Spanish.

## Run a local copy

1. Install Flutter with Dart 3.13.3 or later in the 3.x series, the Firebase CLI, and the FlutterFire CLI.
2. Create or select your Firebase project. Enable the sign-in providers you plan to use under Authentication and create the default Cloud Firestore database.
3. From the repository root, run the commands below, replacing `YOUR_PROJECT_ID` with your Firebase project ID. Choose the platforms you intend to run. The FlutterFire configuration step generates the client settings for your project.

```sh
flutter pub get
firebase login
flutterfire configure --project=YOUR_PROJECT_ID
firebase deploy --only firestore:rules,firestore:indexes --project YOUR_PROJECT_ID
flutter run -d chrome
```

For Android, select your device with `flutter run -d DEVICE_ID`. For Google sign-in on Android, register your signing certificate's SHA-1 with Firebase and download the updated Android client configuration. See the [FlutterFire setup guide](https://firebase.google.com/docs/flutter/setup).

Regular accounts can report incidents immediately after setup. Approved managers use Firebase custom claims. The optional account that can send announcements to everyone is disabled in a fresh checkout. If you operate your own deployment, set its address in the `isTemporarySuperAdmin` function in your private deployment rules and pass the same lowercase address with `--dart-define=SAFESPOT_SUPER_ADMIN_EMAIL=...` when building or running the app.

The project-specific deployment notes and live diagnostic scripts below describe the original SafeSpot Firebase installation. Use your own project ID for a separate installation. Run `flutter test` for the local Flutter suite.

## Password reset emails

From the login page, choose **Forgot password?**, enter the account email, and
choose **Email reset link**. The app calls Firebase Authentication's
`sendPasswordResetEmail` in the configured `safespot-38924` project. Firebase
generates the reset link and sends the email; its hosted page accepts the new
password. Return to SafeSpot to log in after changing it.

In Firebase Console, keep **Authentication > Sign-in method > Email/Password**
enabled and use the default **Authentication > Templates > Password reset**
email/action handler unless a working custom handler has been deployed. No
SMTP credentials, manually constructed reset URL, or additional backend is
needed for this flow.

For a live check, use an existing email/password account whose inbox you control:
request the email in the app, open its link (check spam too), set a new password,
then log in with that password. An accepted request does not confirm delivery
or reveal whether an account exists. Google/Apple account passwords are managed
by those providers.

Automated checks (`flutter analyze --no-pub` and `flutter test --no-pub`) cover
the reset request, loading/confirmation states, validation, cancellation, and
error/retry behavior using fakes. Requests time out after 20 seconds without
claiming failure or delivery; an uncertain request might still arrive. A
session-only 60-second resend cooldown survives reopening the dialog; Firebase
quota errors use five minutes. There are no automatic email retries. This UX
throttle does not replace Firebase's server-side abuse protection. Automated
Flutter tests do not send emails or change real account passwords.

### Delivery configuration and live checks

The live project uses Firebase's **DEFAULT** email delivery. A broken custom
SMTP setup (`://mailjet.com`, port `578`) prevented delivery and was disabled
on 2026-10-21. Keep custom-domain use disabled: `gmail.com` is not a domain
that a personal Gmail user can verify or manage. Existing inactive SMTP values
were not exported to source control. Do not put SMTP passwords or Admin SDK
credentials in the Flutter client.

Read only the non-secret delivery configuration with:

```powershell
node scripts/firebase_email_config.cjs
```

`--restore-default-sender` explicitly restores Firebase delivery without changing
sign-in providers, passwords, the action handler, or unrelated authentication
settings. A proposed SafeSpot-branded template is saved in
`firebase/password_reset_template.json`. **It is not currently applied**:
on 2026-10-21 the backend rejected template updates with
`EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`, including sender-name/subject-only changes.
On 2026-10-28 the current default project template was verified to send as
`safespot <noreply@safespot-38924.firebaseapp.com>`, with subject
`Reset your password for safespot`. This working default is intentionally kept.
No custom template or action handler is needed. If retrying the separate
`--apply-template` option later, resolve any backend restriction with Firebase
Support; do not disable security features as a workaround.

To verify real password-reset links without sending any email:

```powershell
node scripts/firebase_password_reset_test.cjs --run-live
```

This uses the existing authenticated Firebase CLI, creates a disposable account,
generates an action link without sending email, verifies the hosted page, resets
only that account's password, checks old/new passwords and single-use behavior,
and deletes the disposable account in `finally`. Passwords, tokens and reset
links are never printed or saved. To send exactly one real reset email as an
additional delivery check, explicitly add `--send-email-to=YOUR_TEST_ADDRESS`.
An API success alone is not evidence that the email reached an inbox.

A fresh delivery check on 2026-10-28 confirmed that the reset email reached the
connected test Gmail **INBOX**, not **SPAM**, with SPF and DKIM passing. The full
link/reset/new-password sign-in flow also passed using a disposable account,
which was removed; the user's existing password was not changed. Previous reset emails were labeled
spam despite passing SPF and DKIM. A single successful delivery is not a
guarantee for future messages or other recipients. For more control over sender
reputation, use a domain you own and complete Firebase's prescribed DNS
verification, SPF/DKIM and DMARC setup. Never spoof an unverified sender or add
marketing content to password-reset emails.

A Mailjet account registered with Gmail is not the same as an authenticated
sender domain. Since this project currently has only a Gmail sender address,
do not switch its working Firebase delivery to Mailjet using a Gmail From header.
Mailjet itself advises against free-webmail sender addresses because domain
authentication cannot be configured by that mailbox's owner. For a later
Mailjet migration, first verify a domain you own and configure its SPF/DKIM and
DMARC as instructed by the providers. Mailjet SMTP uses an API key and secret,
not the Mailjet website password or Gmail password. Keep those secrets only in
server-side/provider settings, never in Flutter, source control, or chat.

References: [Firebase Flutter password reset](https://firebase.google.com/docs/auth/flutter/manage-users#send_a_password_reset_email)
and [Firebase's hosted email action handler](https://firebase.google.com/docs/auth/custom-email-handler),
[custom sender domains](https://firebase.google.com/docs/auth/email-custom-domain),
and [Gmail sender guidelines](https://support.google.com/mail/answer/81126?hl=en).
See also [Mailjet sender-address guidance](https://www.mailjet.com/email-playbook/deliverability/sender-address/)
and [Mailjet SMTP credentials](https://documentation.mailjet.com/hc/en-us/articles/360043229473-How-can-I-configure-my-SMTP-parameters).

## Community map

After signing in, the second bottom navigation button (**Map**) opens an
interactive OpenStreetMap street map. Drag to pan, pinch/scroll or use the
zoom buttons, and use Reset map view to return to the current starting area.
The map keeps its position when switching to Home or Profile, and only
starts requesting tiles once the Map tab has been opened. A failed tile
request shows a connection message with a Retry button.

On the first visit to Map in a signed-in session, choose **Use my location**
or **Browse without location**. Location access is requested only after opting
in. Allowing it centers the map at a neighborhood zoom with a location marker;
declining it leaves the map fully usable through manual pan and zoom. The
location button can be used later, and Hide my location removes the marker.
The choice and camera are retained when changing tabs.

After the explicit initial permission flow, foreground location updates move
the user's marker and 15 m personal circle as the device moves (high accuracy,
5 m distance filter).
The camera follows until the user drags/zooms the map; the location button
recenters and resumes following. The map camera pauses on other pages, while
the authorized nearby-alert monitor continues across Home, Profile and inbox
pages. GPS and nearby-report subscriptions stop when hiding location,
backgrounding the app, signing out or disposing it. Devices
that cannot confirm a location grant fall back to manual browsing.
Continuous coordinates stay in memory. Recording a nearby alert or submitting
a survey answer saves one location check in a private, account-owned document;
these checks cannot be read by other users or managers. The location choice
explains this before opting in. Other users never see a live user-position dot.
Permission denial, disabled location services, unsupported devices, and timeouts
show a recoverable message with a manual-browsing option. Switching to manual
browsing ignores any late lookup result. Reset map view returns to the detected
area when location is enabled, or the world overview when browsing manually.

Android includes foreground approximate/precise location permissions, and
Apple targets include the location usage descriptions. Browser geolocation
requires HTTPS or a trustworthy local development origin such as localhost.
This project uses Swift Package Manager on Apple platforms; when preparing
an iOS build for submission, use `BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter build ios`
to compile the location plugin for when-in-use permission only.

This uses the existing `flutter_map` integration and needs no Google Maps API
key. Map credits link to [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).
Tile requests use HTTPS, an app identifier, and the library's standard HTTP
caching in accordance with [OpenStreetMap's tile policy](https://operations.osmfoundation.org/policies/tiles/).

## Community danger flags

Reporters can add a JPEG, PNG, MP4 or MOV when placing a flag, or open **My reports → View or add attachments** later. Each report accepts three files of up to 6 MiB each. A failed upload can be retried on the published flag. Signed-in viewers can open the attachments from the flag details. Removing a flag also revokes online access to its media.

This configuration uses the existing Firestore database. Each attachment and its 512 KiB binary parts are committed together under the report. Only the attachment list loads when opened. Viewing a file downloads its parts and verifies its SHA-256 digest. Media uses the project's Firestore storage and read/write quotas.

### Nearby surveys and area alerts

Opening a flag or a report notification shows a live **Is this event still
happening?** survey. Nearby signed-in accounts may answer Yes or No once per
reporting period; the reporter cannot vote on their own flag. Voting requests a
fresh position and requires a server-checked distance of at most 30 m. A
transaction writes the private vote and the aggregate counters together. Rules
reject duplicate/changed votes, forged counters, distant votes and votes on
expired or removed reports. One account is counted once; this does not verify
that separate accounts belong to separate humans or attest physical GPS accuracy.

With **at least 10 responses** and **at least 70% No**, the flag and circle fade
to gray and display **Possibly incorrect report**. The condition is recalculated
from the current totals, so later Yes responses can restore the normal color.
The flag remains visible and retains the original expiry/removal behavior. A
poll result does not establish that the area is safe. Renewing an expired flag
starts a new reporting period with fresh counters; prior-period private votes
cannot be reused to increment the new period.

After opting into location, the foreground monitor watches reports around the
device independently of the map camera. Both the personal and flag circles have
a 15 m radius; overlap at a center distance of 30 m or less triggers an alert.
This covers newly reported nearby events and walking toward existing flags.
Alerts are saved to the user's private `nearbyAlerts` inbox, contribute to the
unread badge and show an in-app banner. Each event/period alerts an account once,
including across app restarts; the app does not repeatedly alert on GPS jitter
or re-entry in the same period. Renewed reports can alert again.

The user's selected organization does not restrict nearby alerts. Organization
manager notifications continue separately. All report notifications open the
current event's category, description, status, times and survey, with a map
button that centers the event and opens its details even after expiry/removal.
Location opt-out keeps manual browsing/reporting available. Alerts work only
while SafeSpot is open and connected; no closed-app location tracking or native
push service is introduced. GPS and movement are simulated in regression tests;
on-device walking/permission behavior still needs a physical-device check.

The survey/nearby-alert update passed 146 Flutter tests (9 optional Dart emulator
fixtures skipped) and 92 isolated Firebase emulator checks. The rules were
deployed to `safespot-38924`; production read probes confirmed matching published
rules, ready report indexes, signed-in map/history access, own nearby-inbox
access, and denial of other-user inbox and student access to manager alerts.
The production probe created no reports, profiles or notifications and deleted
its disposable Auth account. Recheck with
`node scripts/firebase_reporting_check.cjs --run-live`.

On Map, choose **Drop a flag**, tap the incident location, select a category,
optionally add up to 300 characters of details, and choose **Publish flag**.
Long-pressing the map also starts a report. At world zoom, the first tap zooms
in so the user can choose a precise location instead of posting an ambiguous pin.
Location permission is not needed to browse or report manually.

Each report has a category-colored flag and a **15 m radius advisory circle**:
Homicide (dark red), Accident (orange), Fight (purple), Drugs (indigo), Fire
(red-orange), Other (teal). Labels/icons supplement color. These are unverified
community reports, not official incident confirmations or exact danger boundaries;
SafeSpot is not an emergency service. Do not post identities or contact details.
Existing records saved with the original 200 m radius remain readable and are
rendered at 15 m too; no bulk rewrite of user reports is performed. New reports
must use 15 m under the deployed rules, so reload/update older app builds.

All signed-in accounts can see reports in the viewed area, including reports
from other users. Tapping anyone's flag opens its incident category and full
details, original report timestamp, latest confirmation/extension timestamp
(when extended), extension count, and expiry timestamp. Times include seconds
and are explicitly displayed in the viewer's device-local time. Reports without
details say so instead of showing a blank description. Other viewers do not
get removal or extension controls; these remain reporter-only.
Allowing location starts with a nearby view; panning or zooming
anywhere else loads that area's reports without forcing the camera back. Firestore
uses a verified hierarchical spatial index with at most 20 query cells and an
active-time cutoff, rather than downloading worldwide expired history. A small
viewport preload margin avoids re-querying after every GPS update. Circles whose
centers are just outside the viewport can still be drawn at its edge.

Every published flag expires **one hour after its server-confirmed timestamp**.
Flags/circles disappear automatically without waiting for another database write.
Expired documents are retained for **My reports**, available from Map, Profile,
and the drawer. Only the original reporter may confirm that danger remains and
extend an **already expired** flag for one more hour. A transaction plus security
rules prevent early, other-user, forged-duration and duplicate concurrent renewals.
The reporter can also choose **Remove flag** from the flag's map details or
My reports, for either an active or expired flag. After confirmation, an online
transaction records a server `removedAt` timestamp. All viewers stop showing
the flag and its circle, while history keeps a **Removed** record. Removed flags
cannot be extended, restored, or edited; reporting a new incident needs a new flag.
Only the original reporter may remove it. Physical deletion remains forbidden,
preserving the original report details and avoiding irreversible data loss.
Creation also uses a transaction, so offline submissions are not silently queued
to appear later as new incidents. A UI timeout cannot cancel a transaction already
in progress; check history before repeating an uncertain submission.

The persisted report includes the reporter's UID, selected incident coordinates,
category, details, fixed radius, verified spatial cells, timestamps, extension
count, and optional removal timestamp. It does **not** include the user's live GPS position, name or email. Reports
and retained report history are readable by signed-in users under the rules;
the history screen filters to the current user's records, not a private backend
archive. UI/query timing uses the device clock; expiry and renewal permissions
are enforced using Firestore server time, so devices should use automatic time.

Offline/cache-only map snapshots show an availability warning instead of
presenting an empty area as confirmed safe. Map browsing remains available.
Publishing and extending have bounded waits, retain drafts on failure, and
never retry automatically. Removal also has a bounded wait, requires confirmation,
does not queue offline, and can be retried idempotently after checking history.

### Deploying the report backend

The project owner authorized deployment on 2026-10-28. The tested rules and
two reporting indexes were deployed to `safespot-38924`, and the published rules
were checked against the tested local source. Existing notification rules are
preserved. A subsequent tested rule update enforces the 15 m radius and
reporter-only removal without changing those notification permissions. To
redeploy after future reviewed changes, deploy only Firestore:

```powershell
firebase deploy --only firestore --project safespot-38924 --non-interactive
```

Both `dangerReports` composite indexes must finish building (`READY`) before
live map/history queries work. On 2026-10-28 both indexes reached `READY`, and
the production signed-in spatial/history queries and anonymous-read denial
passed. No incident reports or profiles were created by this verification;
the disposable Auth reader was removed. Recheck rule equality and index state with:

```powershell
node scripts/firebase_reporting_check.cjs
```

Add `--run-live` to verify the real signed-in spatial/history queries and denial
of anonymous reads. This creates and deletes only one disposable Auth account;
it does not publish any fake danger reports, profiles, emails or notifications.
No user report data, access tokens or passwords are printed. Deployment/checking
does not publish a Flutter web build or deploy any functions.

### Verification

Flutter regression tests cover category colors/circles, precise pin placement,
submission validation/failure, automatic expiry, own-history renewal, another
user's nearby/remote reports, GPS movement/follow-pause behavior, and cancellation
when leaving the map/history. Removal tests cover map/history actions, confirmation
cancellation, failure/retry, other-user visibility, retained history, and legacy
200 m compatibility. Device movement is simulated in tests; physically
walking with an Android/iOS device still needs an on-device acceptance check.

The isolated security/integration suite uses only loopback emulators and a
`demo-safespot` project; it cannot write fake incidents to the production map:

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
firebase emulators:exec --only auth,firestore --project demo-safespot --config firebase.emulators.json "node scripts/danger_reports_emulator_test.cjs"
```

The suite verifies shared nearby/remote queries, server timestamps, expired
history, renewal transactions, concurrent renewal, anonymous access restrictions,
and forged owner/category/coordinate/radius/TTL/spatial-index denials. It also
checks owner-only removal, immutable history, server removal time, and prevention
of revival or extension after removal. Fixtures
and emulator accounts are cleaned up. Emulator checks do not validate production
composite-index readiness. Additional Dart rules fixtures in
`test/danger_report_rules_test.dart` run only when a loopback
`FIRESTORE_EMULATOR_HOST` is provided; regular Flutter tests skip them safely.

## Notification connection and Firestore setup

### Languages and organizations

Organization members can now receive **geographic area alerts**, even when they
are elsewhere and have not enabled personal location. A manager sets the real
site location in **Profile → Organization / school → select the organization →
Set alert area**. Choose a center on the map and a radius from 50 to 5,000 m
(500 m initially); the map previews the site and its 100 m surrounding buffer.
Regular members can view this area but cannot edit it. Organizations created
before this update need an area configured; names alone do not identify a real
map location.

All selected members, including regular/student accounts, receive active reports
whose 15 m flag circles intersect the site or its surrounding buffer, regardless
of the reporter's organization. A separate foreground monitor follows the chosen
organization, independently of the member's position and map camera. It saves
private `organizationAreaAlerts` inbox entries with event details and the map
button, once per organization/event/reporting period. Switching or leaving an
organization stops new alerts from its area; already saved personal history
remains readable. Existing manager notifications for member-submitted reports
continue separately. Alerts retain the previously selected **app open** behavior;
this does not add closed-app push delivery.

Manager area updates and private area inboxes are enforced in Firestore rules.
Area edits use an online transaction and retain the draft on failure. The
organization notification flow uses no personal GPS coordinates. Flag icons are
slightly larger (34 px inside a 56 px marker); their danger circles stay 15 m.

On 2026-11-18, this update passed 156 Flutter tests (9 optional Dart emulator
fixtures skipped), 97 local Firebase emulator checks and clean static analysis.
The tested rules were deployed to `safespot-38924`. Live read probes verified
rule equality, ready report indexes, own organization-area inbox access and
denial of access to another user's inbox. No production reports or organization
areas were created during verification; the disposable Auth reader was removed.

The login page and Profile page offer English, simplified Chinese and Spanish.
The language choice is remembered on the device/browser, and switching languages
preserves the current page and entered form text. Application labels, validation,
map/report controls, timestamps' labels and notification controls are translated.
User-authored reports, messages, names and organization names retain their original
text. Firebase Auth receives the language code for subsequent password-reset
emails; delivery still uses the existing Firebase email configuration.

In **Profile → Organization / school**, both regular/student accounts and approved
managers can select one existing organization, change it or choose No organization.
Approved managers can add a school/organization to the shared directory. Names are
normalized for duplicate detection. Joining a school does not grant manager rights;
those still require trusted Firebase claims or the existing superadmin account.

New flags capture the reporter's organization from their account profile. The
report and its matching `organizations/{id}/reportAlerts/{reportId}` record are
saved in one online Firestore transaction. Rules reject a selected-unit report
without its matching alert, fake alert contents, self-promotion and cross-unit
alert reads. Students cannot send arbitrary notifications. Unaffiliated accounts
can still report normally without generating an organization alert.

Every approved manager currently in that organization receives its report alerts
in the existing inbox and unread badge. Opening one shows category, details and
time, with a button to view its location on the map. Read receipts are private to
each manager. Changing organization removes access to the old organization's
alerts; the report's original organization remains unchanged. Existing reports
are not retroactively assigned. Alerts remain as history when a flag expires or
is removed, so its map location may no longer contain an active flag.

These are in-app notifications delivered live while connected, retained for the
next sign-in. They do not add background phone push, email delivery, Cloud
Functions or billing changes. The organization directory, alerts and receipts
use ordinary single-field indexes; the two existing report indexes are unchanged.
Regression tests cover all three languages, state preservation, organization
selection/creation, manager delivery and independent read status. The local
emulator suite additionally tests role separation, atomic writes, organization
query permissions, geographic boundaries and leaving an organization.

On 2026-11-04, the organization rules passed 74 local emulator checks and were
deployed to `safespot-38924`. The published source matched the tested local rules,
and both existing report indexes remained `READY`. All 130 Flutter regression
tests passed (9 optional Dart emulator fixtures skipped; security coverage ran
separately in the local emulator suite), and static analysis reported no issues.

Authentication and Cloud Firestore must both be configured. The project's
default Standard Firestore database uses the United States multi-region
`nam5`. Its configuration and notification access rules are stored in
`firebase.json` and `firestore.rules`. Deploy only these rules with:

```powershell
firebase deploy --only firestore:rules --project safespot-38924 --non-interactive
```

Home, Map, and Profile open immediately after signing in while the notification
profile syncs in the background. A connection failure shows a small banner
instead of replacing the app. Transient failures retry after 30 seconds, on
returning to the app, or with Retry. Notification startup and inbox loading
have bounded waits, and opening a downloaded message does not wait for its
read receipt to sync. Recipient choices load on demand and can be retried
without discarding a notification draft.

The regression tests simulate a pending profile, Firestore unavailability,
timeouts, permissions errors, recovery, and offline message reads. The
optional live smoke test uses the project's configured web API key and an
authenticated Firebase CLI installation:

```powershell
node scripts/firebase_smoke_test.cjs --run-live
```

It creates a disposable account and test documents, verifies real sign-in,
profile/inbox operations and regular-account restrictions, then removes its
test data. Passwords and tokens are never printed or saved. Set
`FIREBASE_TOOLS_DIR` if the Firebase CLI is installed somewhere other than
the usual Windows global npm directory.
