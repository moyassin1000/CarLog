# CarLog
Android car maintenance and expense tracker. Development version 1.0.0+1.

## Build
Run the Android build workflow in Actions; it creates an Android scaffold using Flutter and uploads a debug APK and a development AAB. The AAB is not a production-signed release.
Local: Flutter stable, Android SDK, Java 17; run flutter create --platforms=android --org com.moyassin --project-name carlog --no-pub . then add the AdMob test app ID to AndroidManifest as in CI, flutter pub get and flutter run.

## Implemented baseline
Animated local entry, multiple vehicles, odometer, maintenance/oil/fuel/expense/insurance/inspection records, due date and mileage status in the dashboard, local SQLite persistence, English/Arabic, dark/light themes, test-only AdMob banner.
No account is required. Cloud login/sync, scheduled OS notifications, export, production ads/consent, and production signing are not yet implemented. No real advertising IDs, credentials, or signing keys are committed.
