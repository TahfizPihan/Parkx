# ParkX - smart parking for Bangladesh

Flutter Android app + Firebase backend, built and shipped through GitHub.

| Role | What they can do |
|---|---|
| **Driver** | Find parking on a list/map, see price and free slots, book (simulated bKash / Nagad / Cash), cancel, report a problem |
| **Owner** | Add a parking spot (pin on map), set price / free slots / open-closed, see bookings, mark completed, earnings chart |
| **Admin** | Approve or reject listings, suspend users, handle disputes, platform overview |

**Stack:** Flutter 3.27 - Firebase Auth - Cloud Firestore - OpenStreetMap (flutter_map) - GitHub Actions.
Payments are **simulated** (no money moves). Maps use OpenStreetMap, so no Google Maps key or billing is needed.

---

## Setup in 6 steps (about 30 minutes, no coding)

### 1. Put the code on GitHub
Create an empty repository on github.com, then in this folder:
```bash
git init
git add .
git commit -m "ParkX"
git branch -M main
git remote add origin https://github.com/YOUR-NAME/YOUR-REPO.git
git push -u origin main
```
The build will fail on this first push because the Firebase secrets are not set yet. That is expected; step 5 re-runs it.

### 2. Create the Firebase project
1. Go to <https://console.firebase.google.com> > **Add project** (Analytics not needed).
2. **Build > Authentication > Get started > Email/Password > Enable.**
3. **Build > Firestore Database > Create database** > production mode > pick a nearby region (for example `asia-south1`).
4. **Project settings (gear) > Your apps > Android icon.** Package name must be exactly **`com.parkx.parkx`**. Register the app, then **download `google-services.json`** (you only read values from it; it is not committed).

### 3. Publish the security rules
Either paste by hand: Firestore Database > **Rules** tab > replace everything with the contents of `firestore.rules` > **Publish**.
Or let GitHub do it (step 6, optional).

### 4. Add the GitHub secrets
Repository > **Settings > Secrets and variables > Actions > New repository secret**. Open `google-services.json` and copy:

| Secret name | Value in google-services.json |
|---|---|
| `FIREBASE_API_KEY` | `client[0].api_key[0].current_key` |
| `FIREBASE_APP_ID` | `client[0].client_info.mobilesdk_app_id` |
| `FIREBASE_PROJECT_ID` | `project_info.project_id` |
| `FIREBASE_MESSAGING_SENDER_ID` | `project_info.project_number` |
| `FIREBASE_STORAGE_BUCKET` | `project_info.storage_bucket` (optional) |

### 5. Build the APK
Repository > **Actions > Build Android APK > Run workflow** (or push any commit).
When it is green (about 8-12 minutes) open **Releases** on the repo page. Download **`ParkX.apk`** to your phone, open it, and allow "install from unknown sources". That file is your installable setup file.

### 6. Make yourself admin
1. Open the app and **register** (choose Driver or Owner).
2. Firebase console > Firestore > `users` > your document > change `role` from `user` to **`admin`**.
3. Close and reopen the app. You now see the admin screens.

Test the full flow: register a second account as **Owner**, add a spot > as admin approve it > as a **Driver** book it > as the owner mark it completed.

#### Optional: auto-publish rules from GitHub
Firebase console > Project settings > **Service accounts > Generate new private key**. Add its full JSON as secret `FIREBASE_SERVICE_ACCOUNT`. After that, every change to `firestore.rules` on `main` is tested and deployed by the "Firebase rules" workflow.

---

## Run on your own computer (optional)
```bash
flutter pub get
dart run tool/bootstrap_android.dart     # creates and patches android/
cp env.example.json env.json             # fill in the same 5 values (env.json is git-ignored)
flutter run --dart-define-from-file=env.json
flutter build apk --release --dart-define-from-file=env.json
```
Without the Firebase values the app opens a "Setup required" screen instead of crashing.

## Project layout
```
lib/core        constants, theme, formatting, stats
lib/models      typed Firestore documents
lib/services    Repository (all Firestore access), AppState (auth), config
lib/screens     auth, driver, owner, admin, shared
firestore.rules role-based security rules
firebase-tests  security-rule tests (Firestore emulator)
tool/           android bootstrap script
.github         build-apk.yml, firebase-rules.yml
```

## Be aware of (honest limits)
- **The APK is signed with the debug key.** It installs and works, but it cannot go on the Play Store. For Play Store, add a release keystore later.
- **Payments are mock.** Real bKash/Nagad needs merchant APIs and a server.
- **Booking logic runs in the app** (Firestore transactions, constrained by the rules). That is fine for a demo and pilot; before real money, move booking and payment to Cloud Functions.
- **OpenStreetMap's public tile server** is for light use. For heavy traffic, switch to a paid tile provider (one URL in `lib/widgets/map_widgets.dart`).
- No push notifications, no booking time-slot calendar (a booking starts now for N hours), no automatic expiry of old bookings.
- Android only. Admin analytics read the latest 1,000 bookings.
