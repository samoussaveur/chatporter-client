# ChatPorter experimental workflow module

This branch adds a professional transport-request workflow to Twake Chat.
Normal Matrix messaging and existing navigation remain available.
The client communicates with a separate Rust/Axum/PostgreSQL service.

The location catalog contains only three invented demonstration entries.
No institution, real service, room, spatial catalog, patient, credential,
backup, runtime database or private document is included. Store private
deployment catalogs outside public repositories.

The request form, explicit transport requirements, assignment, instruction
waiting, resumption, closure, reopening and stable public references are
experimental. All authenticated users can read requests and their exchanges.
Only trusted service roles can manage the workflow; the server is authoritative.
Request data and exchanges in PostgreSQL do not inherit Matrix E2EE.

Configure CHATPORTER_API_URL when building. Backend setup is documented in
the separate chatporter-service repository. Upstream Flutter/build/codegen
requirements still apply. This is an alpha preview, not a production release.

## October 2026 additions

The messaging search bar includes a personnel section and opens an existing or new
private conversation. Authorized offline users are included. Enable the personal
contact fallback with --dart-define=CHATPORTER_CONTACTS_ENABLED=true when the
separate ChatPorter service is deployed; native ToM contacts remain the default.
Administrators have a permanent-deletion action with two confirmation dialogs;
authorization and concurrency checks remain on the server.

The published catalog is synthetic. The existing form tests retain their assertions
with demonstration identifiers/labels replacing the private deployment catalog.
Backend-only HL7 v2.6/FHIR R4 adapters are in the separate service repository; no
live clinical connection or patient prefill is available in this client.

## Reproducing the focused checks

```sh
flutter pub get --enforce-lockfile
flutter test --concurrency=1 --dart-define=CHATPORTER_CONTACTS_ENABLED=true test/modules/brancardage test/modules/directory test/modules/contacts
flutter analyze lib/modules/brancardage lib/modules/directory lib/data/network/contact/address_book_api.dart lib/domain/usecase/contacts/get_tom_contacts_interactor.dart lib/pages/search/search.dart lib/pages/search/search_view.dart test/modules/brancardage test/modules/directory test/modules/contacts
```

The contacts API integration fixture explicitly requires the compile-time fallback
flag. Omitting it fails that configuration assertion rather than silently skipping
the fallback test. These focused checks do not qualify the complete upstream suite
or a live institutional deployment.

The request workflow starts by choosing one of four request types. Patient
identifiers are optional. Specimen and equipment requests can include patient
identification when needed. Specimen requests can have multiple ordered
destinations under one assignment and closure. Admins and regulators can delete requests
after two confirmations. The Administration entry in Settings is limited to
admins. It manages roles and account lifecycle when the service is configured
with a dedicated Synapse server. The Contacts tab includes the staff directory.

## Activity dashboard

Settings → Activité de brancardage is available to authorized administrators
and regulators. The dashboard and Administration open as full-width pages with
a back button to Settings. The activity dashboard filters aggregate volumes
and lead times by date, request type, origin and destination. CSV and the web
print report use server-filtered results.

For a demo installation, compile with
`--dart-define=CHATPORTER_DEFER_DEVICE_VERIFICATION=true` to open the
application directly after signing in. Encrypted history still requires its
keys, and device verification remains available from security settings.
