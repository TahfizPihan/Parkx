# ParkX: next steps and Firebase checklist

## What is in this repo

- Separate Android and iOS setup guides: `SETUP_ANDROID.md` and `SETUP_IOS.md`.
- `tool/bootstrap_android.dart` and `tool/bootstrap_ios.dart` generate and configure the native Flutter projects. iOS bootstrap requires macOS + Xcode.
- Registration now asks drivers and owners for NID and driving-license numbers. Owners are also asked to describe their ownership/authorization evidence. These records are submitted for manual review in Firestore.
- The map uses CARTO Positron light tiles with OpenStreetMap/CARTO attribution and a calm teal/green palette.

## Your step-by-step actions

1. Pull the latest `main` branch, then configure Firebase Authentication (Email/Password) and Firestore.
2. In Firebase Console → Firestore → Rules, replace the current rules with the repository's complete `firestore.rules` and click **Publish**. This updated ruleset allows account holders to create/read their own pending identity record and allows admins to review it. Rules for existing app collections remain included; do not paste only the identity snippet.
3. For Android, follow `SETUP_ANDROID.md`. For iOS, use a Mac and follow `SETUP_IOS.md`. Register both app IDs in Firebase if you plan to use both platforms.
4. Test with non-real/sample identity details first. The identity collection is `identity_verifications`, and its document ID is the Firebase Auth UID. You can manually inspect the `reviewStatus` and `accountRole` fields in Firebase Console.
5. After reviewing a submitted record, an administrator can set `reviewStatus` to `approved` or `rejected` and optionally add `reviewNote`. The current app does not yet include a dedicated admin identity-review screen or automated official ID validation.

## Important privacy and verification limitations

NID and licence numbers are sensitive personal information. Firestore security rules restrict records to the account owner and admin accounts, but they do **not** encrypt data at rest beyond Firebase's standard service protections, mask fields, or perform official verification. The current feature stores the numbers as text and stores an owner's proof as a description only; it does not upload proof images. Do not enter real identity details until you have a suitable privacy policy, access controls, retention/deletion process, and explicit consent. For a production launch, prefer a vetted verification provider or implement restricted Firebase Storage uploads and stronger administrative controls.

## App icon and releases

The SVG in `assets/parkx_mark.svg` is a design asset; it is not automatically installed as the native launcher icon yet. Native launcher icon generation and an app-store signing key are separate release steps. Android APK installs can update in place only when package ID and signing key match. iOS updates require the same bundle identifier and signing identity.
