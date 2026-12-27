# AgroSense AI

AgroSense helps growers keep a farm journal, screen leaf photos and decide what to check in the field. The Android client talks to an Express API. Only the API contacts the Python model service, Gemini and storage providers.

## Features

- Email sign-up, password recovery by email, verified Google sign-in, revocable sessions and account deletion.
- Optional farm setup, multiple farms, crop details, planting dates, activity notes and scheduled reminders.
- Camera and gallery screening for tomato, potato and bell pepper. Each result includes a class score, a warning, history and links to a locally bundled disease guide.
- Farm-specific five-day forecasts from [Open-Meteo](https://open-meteo.com/en/docs). Tap the forecast to see humidity, wind, temperature and rain probability. The first geocoding match is displayed with its region. Change the town if it resolves incorrectly.
- Gemini conversations use the last six exchanges, farm locations, acreage, crop names and planting dates. The language setting controls replies. The interface is in English.
- In-app inbox, optional Firebase push, light and dark themes, and account-specific SQLite caching. Journal entries queue offline and retry on resume, refresh or a 40-second timer while the app runs. Each entry has an idempotency key. Scans, Gemini, changes to farms and new forecasts require a connection. Signing out clears local data.

## Project layout

| Path | Purpose |
| --- | --- |
| `mobile/lib/` | Flutter, Dart, Material 3, Provider, secure token storage, SQLite and Android integrations |
| `mobile/assets/guide.json` | Disease symptoms, likely causes, prevention, care and extension links |
| `backend/src/` | Node.js, Express, Mongoose, JWT sessions, bcrypt, validation, reminders and integration clients |
| `ml/model.py`, `ml/api.py` | Shared image preprocessing, EfficientNet-B0 and FastAPI inference |
| `ml/training/` | PlantVillage inspection, splitting, training and held-out evaluation |
| `artifacts/` | Ignored local checkpoints, metrics, downloaded weights and development database |
| `.github/workflows/checks.yml` | API, ML, Flutter and debug APK checks |

## Run locally

Use Python 3.13, Node.js 24, Flutter 3.50.4 with Dart 3.14, a compatible JDK and the Android SDK. Run `flutter doctor` and resolve Android toolchain issues. Commands below use PowerShell from the repository root. Activate the virtual environment in each Python terminal. On macOS or Linux use `source .venv/bin/activate`.

### PlantVillage and Python

Download the [emmarex PlantVillage export](https://www.kaggle.com/datasets/emmarex/plantdisease) and extract the class folders into `PlantVillage/`. Keep the original folder names. Use only this dataset. Neither raw images nor trained weights are in version control.

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r ml/requirements-dev.txt
python -m ml.training.prepare
python -m ml.training.run --epochs 1 --size 192 --batch 48
```

For a supported NVIDIA GPU, install the matching torch and torchvision wheels from [PyTorch](https://pytorch.org/get-started/locally/) in the environment before the requirements. The script detects CUDA. Reduce `--batch` if needed. A local checkpoint already at `artifacts/model.pt` can be served without retraining.

The inspector accepts the 15 original class names, normalizes orientation and hashes RGB dimensions and pixels. It collapses exact duplicates, excludes conflicting labels and unreadable files, then makes a seed-42 stratified split of approximately 70/15/15. It does not detect different views of the same plant or every near-duplicate. The supplied extraction contained 41,276 files, including 20,652 duplicates. The manifest retained 14,434 training, 3,095 validation and 3,095 test images.

Training uses torchvision ImageNet initialization by default. Only PlantVillage images are used for agriculture training and evaluation. Use `--scratch` to initialize randomly. Transfer learning freezes the first five feature blocks. Training uses random crops, flips, color jitter, class weighting and AdamW. Validation and inference use a deterministic resize and ImageNet normalization. The best validation accuracy selects the checkpoint. The final test generates `artifacts/metrics.json` with accuracy, macro and per-class precision, recall and F1, plus a confusion matrix with true labels in rows and predicted labels in columns. Class order is saved in `classes.json` and the checkpoint. Re-evaluate the same checkpoint and unchanged manifest with `python -m ml.training.run --evaluate`.

**Field use** — This is a closed-set classifier trained on controlled leaf images. It always picks a class, including for unsupported crops or unrelated images. Its softmax score is uncalibrated. A healthy match cannot rule out disease. Verify important decisions with a local extension professional. The offline guide draws on [University of Minnesota Extension](https://extension.umn.edu/agriculture/specialty-crops/vegetable-farming/disease-management/early-blight-in-tomato-and-potato), [UC IPM](https://ipm.ucanr.edu/home-and-landscape/spider-mites/) and [UF/IFAS Extension](https://ask.ifas.ufl.edu/publication/PP351). Individual entries link to their sources.

### Measured results

The local EfficientNet-B0 checkpoint was saved after one full transfer-learning epoch at 192 × 192 pixels, batch size 48, on an RTX 3050. Validation accuracy was 97.67%. I stopped the longer run after this checkpoint, then evaluated the saved weights on the held-out split. The confusion matrix contains 3,031 correct classifications and 64 errors.

| PlantVillage test images | Accuracy | Macro precision | Macro recall | Macro F1 |
| ---: | ---: | ---: | ---: | ---: |
| 3,095 | 97.93% | 97.17% | 98.18% | 97.62% |

The most common error was predicting spider mite damage for tomato target spot, affecting 13 of the 211 target spot images. Healthy potato had just 23 test examples. These scores describe this dataset split only. No field trial was conducted.

### Start inference

```powershell
python -m uvicorn ml.api:app --host 127.0.0.1 --port 8000
```

`GET /health` shows `ready`. If the checkpoint is absent, prediction returns 503. Restart after replacing it. `POST /predict` accepts a single JPEG, PNG or WebP under multipart field `image` up to 6 MiB and 16 megapixels. Keep this service private and configure its shared token before deployment.

### Start the application API

In a second terminal run the following commands.

```powershell
cd backend
npm ci
npm run dev
```

With no `MONGODB_URI`, development mode downloads a local MongoDB executable on first use, binds it to loopback and persists data in `artifacts/data`. A random development session secret is kept in the ignored artifacts directory. No Atlas account is needed for this path. Use a separate test database for tests. For Atlas, copy `backend/.env.example` to `backend/.env`, set the connection string and secret and run `npm start`. The API defaults to `http://127.0.0.1:3000`. Check `GET /health`.

### Run Flutter

In a third terminal start an Android emulator, then run the following.

```powershell
cd mobile
flutter pub get
flutter run --dart-define-from-file=.env.example
```

For device-specific values, copy `mobile/.env.example` to `mobile/.env` and pass that file instead. Android emulators use `10.0.2.2` for host loopback. On a USB device use `adb reverse tcp:3000 tcp:3000` and `--dart-define=API_URL=http://127.0.0.1:3000`. Cleartext is enabled only in debug builds. Use HTTPS for deployment. To try the app, create an account, choose a town and crop, add a journal entry, then scan a supported leaf.

## Configuration

All secrets stay outside source control. Flutter build values are public. Never put provider secrets in the app.

| Where | Variable | Use |
| --- | --- | --- |
| `backend/.env` | `PORT`, `HOST` | HTTP listener, defaults to port 3000 on loopback |
| | `MONGODB_URI`, `JWT_SECRET` | Atlas URI including the DB name and a random secret of at least 32 characters. Generate with `node -e "console.log(require('node:crypto').randomBytes(48).toString('hex'))"` |
| | `SMTP_URL`, `MAIL_FROM` | Authenticated mail transport and verified sender for 15-minute, single-use reset codes |
| | `ML_URL`, `ML_SERVICE_TOKEN` | Inference base URL without trailing slash and shared bearer secret |
| | `GEMINI_API_KEY`, `GEMINI_MODEL` | Server key and an available [Gemini model](https://ai.google.dev/gemini-api/docs/models) supporting generateContent |
| | `CLOUDINARY_URL` | Cloudinary connection URL. Authenticated image uploads are optional. Without storage, only results are retained |
| | `FIREBASE_SERVICE_ACCOUNT_JSON` | Single-line service account JSON for optional Firebase Admin messaging |
| `ml/.env` | `MODEL_PATH`, `ML_SERVICE_TOKEN` | Checkpoint path relative to process root or absolute path, plus the same shared secret as Express |
| `mobile/.env` | `API_URL`, `ENABLE_FCM` | Express base URL without trailing slash and Firebase opt-in |
| Backend and mobile | `GOOGLE_WEB_CLIENT_ID` | Same public OAuth web client ID for Android sign-in and server audience verification |

Add an Android OAuth client with the application's package `com.agrosense.agrosense` and signing certificate SHA-1. Use a web client in the same project. A verified Google address matching an existing password account must use that password account. Google, reset mail and Gemini require their respective settings. Weather uses the public Open-Meteo service subject to its terms.

To enable push, register the Android package in Firebase, put the downloaded `google-services.json` in `mobile/android/app/`, configure Firebase Admin on the API and build with `ENABLE_FCM=true`. The app requests permission and registers device tokens. In-app notices remain available without Firebase. While the API runs it checks reminders each minute and forecasts every six hours. Forecast alerts also run on refresh. Thresholds are rain probability ≥80%, wind ≥40 km/h, low ≤2°C, high ≥38°C or thunderstorm codes. These are app advisories, not official emergency alerts.

## Checks

```powershell
python -m pytest -q ml/tests
cd backend
$env:MONGOMS_DOWNLOAD_DIR=Join-Path (Get-Location) "..\artifacts\mongodb"
npm test
cd ..\mobile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```

The ML suite skips the real-checkpoint check if local training artifacts are absent. Backend tests use temporary MongoDB instances and stub external provider responses. With local inference running and the original dataset present, set `TEST_INFERENCE=1` in the backend terminal to include the real multipart round trip. Add `TEST_FLUTTER=1` and make sure Flutter is on PATH to exercise the mobile HTTP client with that same temporary backend. Set `ML_URL` and `ML_SERVICE_TOKEN` in the test shell when using non-default inference settings. CI uses synthetic test fixtures and requires no credentials or private data.

## Independent deployment

1. Create an Atlas database user restricted to the application database and allow only the API host's outbound addresses. Configure TLS using the Atlas-provided URI.
2. Deploy a native Python web service from the repository root. Install CPU PyTorch and torchvision, then `pip install -r ml/requirements.txt`. Provision `model.pt` from a private artifact store or persistent disk and set `MODEL_PATH`. Set a strong `ML_SERVICE_TOKEN`. Run `uvicorn ml.api:app --host 0.0.0.0 --port $PORT` on the hosting platform's private network. Confirm readiness before connecting the API.
3. Deploy the `backend/` directory as a native Node web service on Render or equivalent. Build with `npm ci --omit=dev` and start with `npm start`. Configure `NODE_ENV=production`, the host-required bind address, `ML_URL`, mandatory secrets and desired integrations in the provider's environment. Use HTTPS. Run one always-on instance for the reminder schedule. Sleeping hosts delay notifications.
4. Create an Android upload key and an ignored `mobile/android/key.properties` with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. Use an absolute path with forward slashes. Use the production API URL in the Flutter build file. From `mobile/` run `flutter build apk --release --dart-define-from-file=.env` and `flutter build appbundle --release --dart-define-from-file=.env`. Outputs are under `build/app/outputs/`. Without your upload key, release builds are unsigned.

The MIT license applies to this project's source code. Dataset, model initialization weights and provider services retain their own terms.
