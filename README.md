# TOTOTL INTGRX — Unified QA Release Candidate

Flutter/Dart mobile source for Android, with English, Arabic and **Español (México) (`es-MX`)** UI support.

This is a **testable release candidate**, not a production-certified build. It retains the existing Stripe idempotency and recovery flow, local-first chat, FCM integration and contract state handling. It also includes the company pilot directory and the new backend notification preferences.

## One-pass technical test (Windows)

Open PowerShell from this folder:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\QA_ALL_IN_ONE.ps1
```

The script runs Flutter dependency resolution, static analysis, tests and a debug APK build, recording every exit code in `qa_results_.../summary.json`. For interactive device testing, run `flutter run` or `./QA_ALL_IN_ONE.ps1 -RunOnDevice` from PowerShell. Use **test accounts and Stripe Test Mode only**.

For detailed end-to-end steps, see `QA_CHECKLIST_AR.md` and the screen-by-screen CSV (`QA_SCREEN_MATRIX.csv`). The latest backend HTML and OpenAPI source are under `docs/`.

## Known limitations

- Source verification here did **not** execute Flutter on a device; test results must be captured on your Windows environment.
- There is no iOS directory in the supplied original project.
- The debug signing configuration has been removed from Release. The client must provision private signing credentials as explained in `RELEASE_SIGNING_AR.md`; unsigned builds are **not deliverable**.
- Backend rate limits and 503 failures cannot be eliminated by Flutter alone.
- The legal/Privacy copy is explanatory and requires jurisdiction-specific review before launch.

## Platform management additions (December 5, 2026)

Admin accounts: tap the platform-dashboard icon in the admin header to open **Platform administration**. The five tabs expose platform statistics; paginated jobs, applications and reviews; review hide/restore; and plan create/edit/provider synchronisation. These are server-authoritative and no mutation is auto-replayed. All backend operations require an administrator account.

The old `TOTOTL_PHASE14_HTML_COVERAGE_AUDIT.csv` is historical and must not be used as the current acceptance record. See `docs/audit/CLIENT_COVERAGE_STATUS.csv` instead. A successful source audit does **not** certify the app as ready for customer deployment.
