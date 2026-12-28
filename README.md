# AgroSense AI

AgroSense helps growers keep a farm journal, screen leaf photos and decide what to check in the field. Android and web clients use an Express API. MapLibre and location search use a restricted public MapTiler key obtained after login. Only the API contacts the Python model service, Gemini, OpenWeather, AGMARKNET and Cloudinary.

## Features

- Email sign-up, password recovery by email, verified Google sign-in, revocable sessions and account deletion.
- Optional farm setup, multiple farms, crop details, planting dates, activity notes and scheduled reminders.
- The navigation bar keeps Home, Detect, AI Chat and Shop ready. More opens Maps, History, Insights, Profile and Mandi prices. Android links under `agrosense://app/` accept `home`, `detect`, `history`, `insights`, `profile`, `chat`, `marketplace` and `maps`. The profile avatar also opens settings.
- Optional role, interests, region, preferred crops, profile photo, saved scan bookmarks, saved places, recent searches and a per-device sign-in preference. Uncheck Remember me to avoid persisting a sign-in token. A user who is signed in can still access the account cache.
- The signed-in marketplace uses server listings and authenticated Cloudinary images. In Shop, choose **Sell product**, enter the description, price, quantity and unit, choose a category, and add one to five JPEG, PNG or WebP photos. The app limits each selected photo to 6 MiB after resizing. You can replace or remove selections before publishing. Add an address or choose a map pin. Members can see the seller name, phone and location. Publication opens Recently added or My listings. Edit listing can add photos up to the five-photo limit. Search, price and location filters, ratings, related products, wishlist and cart use the Express API. Popularity uses detail views. Recommendations filter by preferred crops or region. Sellers and buyers confirm payment and delivery directly. There is no payment integration. Empty catalogs show an invitation to list a product. Mandi prices remain separate.
- Camera and gallery screening for tomato, potato and bell pepper. Pinch and drag to crop a photo before uploading. Search History by crop, disease or notes and filter by outcome. Choose a registered crop for farm analytics or a standalone crop for an unlinked check. Only accepted photos have a primary label. Uncertain results can show up to three crop-matched alternatives with model scores. Unsupported and inconclusive photos have no diagnosis. Rejections give a reason and next step. Saved records and the disease guide work offline. Private images load from the API.
- English and हिन्दी throughout sign-in, farm setup, the dashboard, disease screening and guide, reminders, weather, errors and the assistant. Change the app language in onboarding or Profile. The app remembers it locally and syncs the preference with your account.
- [OpenWeather current conditions](https://openweathermap.org/api/current) and a [five-day outlook](https://openweathermap.org/api/forecast5) use the selected farm’s city (for example `Pune,IN`) or decimal coordinates (`18.52, 73.85`). Tap the dashboard forecast for feels-like temperature, humidity, wind, sunrise and sunset. The server groups three-hour periods by farm-local date and returns up to five dates. Ranges reflect available intervals, which can cover only part of a day. Rain values are the largest reported three-hour probabilities per date. A dash marks missing data. The server caches successful lookups for ten minutes. Saved forecasts keep their original update time.
- AgroSense AI Assistant sends your question, the last six exchanges from the current conversation, optional profile preferences and farm context (locations, acreage, crops and planting dates) to Google through Express. It answers in your chosen language. Review the draft before sending a question from a result. The assistant is instructed to state uncertainty and avoid prescribing pesticides or dosages. Verify recommendations with a local expert.
- In-app inbox, optional Firebase push, light and dark themes, and account-specific SQLite caching. Journal entries queue offline and retry on resume, refresh or a 40-second timer while the app runs. Each entry has an idempotency key. Scans, assistant replies, marketplace requests, changes to farms and new forecasts require a connection. Signing out clears local data.

## Farm tools

- **Health** shows the percentage of healthy matches among the most recent five accepted, crop-linked scans in the last 30 days. At least three scans across two local dates are required. The farm view pools its crops. The crop filter isolates one planting. The gauge compares with the preceding sample and the trend reconstructs each day’s last score from scan history. Removing scans recomputes history. Inspections, irrigation, crop stage and weather appear as context. There are no validated weights for adding those records to a disease score. Repeated scans, selective sampling and model errors can bias this indicator.
- **Farm map** uses [MapLibre for Flutter](https://pub.dev/packages/maplibre_gl) with MapTiler streets, search and [reverse geocoding](https://docs.maptiler.com/cloud/api/geocoding/). Switch between the configured style, streets, outdoors and satellite. Tap a point to bookmark it or create a farm. The map combines saved locations, farms, seller pins, selected farm weather and [MapTiler place search](https://docs.maptiler.com/cloud/api/geocoding/). Nearby place matches use search terms and a 100 km limit. Results depend on provider coverage. Confirm services and hours before visiting. Use the refresh button after moving the search point. The location button starts foreground tracking until the map closes. Use Edit farm → Farm map to relocate one. Saving a pin replaces the weather location with decimal latitude and longitude. Farms with city names can be selected from the farm list. Pin them to show a marker. Location access is optional. Manual coordinates remain available when maps or permissions fail. Web needs HTTPS or localhost for geolocation and network access to the MapLibre JS loader on unpkg.
- **Calendar** includes planting and projected harvest dates from crop details. Add inspections, fertilizer, treatment, irrigation, harvest, custom tasks and notes. Explicit reminder times create inbox notices and optional push. Check off work or edit its date, crop and status. Creation queues offline. Open the calendar to reassign or discard a conflicted draft. Changes to saved tasks require connectivity and a matching update timestamp. Calendar, farm and crop data, scans, weather by farm and analytics are cached per account. The browser uses its secure storage plugin. Device storage limits apply.
- **Disease progress** opens from a scan result. Add related scans, record observations, treatment and date, and compare earliest and latest available images. Observations are user assessments. Different lighting, scale or framing can mimic changes. Photos cannot establish recovery. [Cloudinary authenticated assets](https://cloudinary.com/documentation/control_access_to_media) are uploaded on the server. The database stores public IDs and HTTPS URLs. Owner checks precede delivery of signed, resized JPEGs. Originals use `agrosense/disease-diagnosis` and follow-ups use `agrosense/crop-progress`. The shared folder list reserves `profiles`, `farms`, `crop-images` and `reports` under the same root. Deleting a parent scan removes follow-ups. Scan, farm and account deletion also remove linked assets. If storage is disabled only the records persist.
- **Irrigation** uses the selected location’s first forecast date and completed irrigation logs. Rain probability ≥70% or thunderstorm flags prompt a rain check. A high ≥35 °C prompts a check for drying. A logged watering in the previous 24 hours can move the review to tomorrow on cooler days, subject to soil, crop and growth stage. Rain amounts, soil moisture and water volumes are unknown. The dashboard ignores stale forecasts after three hours and on connection failure. Schedule a dated irrigation activity with a reminder.
- **Analytics** filters the cached timeline by crop, farm and date. The current gauge always uses a rolling month. Bars show recent recorded dates, disease frequency, task counts and completed harvest weights. To estimate production, enter current crop acres plus weight and harvested acres on at least two distinct dates for that crop in the selected range. Each record should represent a full comparable harvest. The estimate multiplies current acres by the arithmetic mean of each entry’s kg/acre. The low and high use observed extremes. Partial harvests, changed area and growing conditions can invalidate this descriptive range.
- **Mandi prices** uses the [government AGMARKNET feed](https://data.gov.in/apis/9ef84268-d588-465a-a308-a864a43d0070). Enter the exact English commodity and optionally state, district and market. Compare rows and save markets to your profile. Reports show arrival date, retrieval time and minimum, maximum and modal ₹/quintal. Compare like grades and dates. All results are reported or historical prices and may be delayed. The server stores fetched daily observations for up to a year, with trends of up to 30 matching dates per commodity, location, grade and variety. It returns marked cached records on failure. The device retains the last retrieved page. Without credentials or cached data the feature reports unavailability.

## Design and accessibility

The field-row A and leaf are drawn in `mobile/lib/motion.dart`. The same geometry supplies the animated launch screen, sign-in, onboarding, dashboard, adaptive Android icon, five legacy densities and web icons. Regenerate the PNGs from `mobile/` with `flutter test --dart-define=RENDER_ICONS=true test/icons_test.dart`. The forest, fresh green and lime palette adapts to dark mode. Scanning overlays the submitted photo with an indeterminate animation. Dashboard placeholders, weather, chat and sync indicators respect reduced motion.

Flutter generates localization code from `mobile/lib/l10n/app_en.arb` and `app_hi.arb` during `flutter pub get`. Run `flutter gen-l10n` after editing the catalogs. [Noto Sans Devanagari](https://github.com/google/fonts/tree/main/ofl/notosansdevanagari) is bundled for offline reading. The guide includes Hindi and English text with the original scientific names and reference links. Notes, previous conversations and other user-written text remain in their original language.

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

### One private configuration file

From the repository root, initialize the local file once. Keep an existing file intact.

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
```

Fill the values in the configuration table below. Node resolves the root file using the source module URL and Python uses `python-dotenv` relative to `ml/api.py`. Environment variables supplied by the host take precedence. Restart both services after changing credentials. Keep the root file out of Git, app assets, client builds and logs.

### PlantVillage and Python

If you already have `artifacts/model.pt`, install dependencies and skip data preparation and training. To train separately, download the [emmarex PlantVillage export](https://www.kaggle.com/datasets/emmarex/plantdisease) and extract the class folders into `PlantVillage/`. Keep the original folder names. Use only this dataset. Neither raw images nor trained weights are in version control.

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r ml/requirements-dev.txt
```

Only for a new training run with the dataset present, run the following commands. They write new artifacts.

```powershell
python -m ml.training.prepare
python -m ml.training.run --epochs 1 --size 192 --batch 48
python -m ml.training.audit
```

For a supported NVIDIA GPU, install the matching torch and torchvision wheels from [PyTorch](https://pytorch.org/get-started/locally/) in the environment before the requirements. The script detects CUDA. Reduce `--batch` if needed. Serve an existing checkpoint with its matching `ml/calibration.json`. The audit uses the standard paths, checks label alignment, fits validation cutoffs and writes the policy and `ml/evaluation.json`. Rerun after changing the checkpoint or split. Production refuses a missing or incompatible policy.

The inspector accepts the 15 original class names, normalizes orientation and hashes RGB dimensions and pixels. It collapses exact duplicates, excludes conflicting labels and unreadable files, then makes a seed-42 stratified split of approximately 70/15/15. It does not detect different views of the same plant or every near-duplicate. The supplied extraction contained 41,276 files, including 20,652 duplicates. The manifest retained 14,434 training, 3,095 validation and 3,095 test images.

Training uses torchvision ImageNet initialization by default. Only PlantVillage images contribute to EfficientNet training and the original calibration and split metrics. Revision 2 adds a separate field-photo check described below. Use `--scratch` to initialize randomly. Transfer learning freezes the first five feature blocks. Future training uses random crops, flips, color jitter, mild rotation, occasional blur and perspective changes, inverse square-root class weights, AdamW, cosine scheduling and early stopping after three stagnant validations by default. Validation and inference use a deterministic resize and ImageNet normalization. The best validation accuracy selects the checkpoint. The final test generates `artifacts/metrics.json` with accuracy, macro and per-class precision, recall and F1, plus a confusion matrix with true labels in rows and predicted labels in columns. Class order is saved in `classes.json` and the checkpoint. Re-evaluate the same checkpoint and unchanged manifest with `python -m ml.training.run --evaluate`.

### How screening works

EfficientNet-B0 has 15 outputs and no rice class. The old pipeline always reported the largest softmax value. The audit found matching folder, manifest, class list and checkpoint order, a 1,280-to-15 classification layer and consistent orientation, RGB conversion, resize and normalization. There were zero unreadable images or conflicting pixel-identical groups. Healthy potato has 152 unique photos, compared with 3,208 tomato yellow leaf curl images. Background bias, near-duplicates and annotation quality remain uncertain.

| Crop | Supported patterns including healthy |
| --- | --- |
| Bell pepper | Bacterial spot, healthy |
| Potato | Early blight, late blight, healthy |
| Tomato | Bacterial spot, early blight, late blight, leaf mold, Septoria leaf spot, two-spotted spider mite damage, target spot, yellow leaf curl virus, mosaic virus, healthy |

**Rice is unsupported.** The service requires a declared supported crop to release a label. An unknown crop yields no diagnosis. Darkness, overexposure, blur, undersized images and absence of visible green foliage are screened heuristically. The model’s top class must match the declaration. Each class must pass two cutoffs fitted on correct validation examples, the second percentile of cosine similarity to its training feature centroid and the fifth percentile of calibrated probability. These checks can reject real leaves or accept misleading images. They cannot identify arbitrary species. A false declaration can defeat the crop check. A healthy match cannot rule out disease. Verify important decisions with a local extension professional. The offline guide draws on [University of Minnesota Extension](https://extension.umn.edu/agriculture/specialty-crops/vegetable-farming/disease-management/early-blight-in-tomato-and-potato), [UC IPM](https://ipm.ucanr.edu/home-and-landscape/spider-mites/) and [UF/IFAS Extension](https://ask.ifas.ufl.edu/publication/PP351). Individual entries link to their sources.

### Measured results

The local EfficientNet-B0 checkpoint was saved after one full transfer-learning epoch at 192 × 192 pixels, batch size 48, on an RTX 3050. Validation accuracy was 97.67%. This audit kept those weights unchanged and evaluated the held-out split. The confusion matrix contains 3,031 correct classifications and 64 errors.

| PlantVillage test images | Accuracy | Macro precision | Macro recall | Macro F1 |
| ---: | ---: | ---: | ---: | ---: |
| 3,095 | 97.93% | 97.17% | 98.18% | 97.62% |

The most common error was predicting spider mite damage for tomato target spot, affecting 13 of the 211 target spot images. Healthy potato had just 23 test examples. These scores describe this dataset split only. No field trial was conducted.

[The evaluation report](ml/evaluation.json) contains the class inventory, split counts, class indices, per-class precision, recall and F1, confusion matrix, largest error pairs and model digest. The evaluated version is `efficientnet-b0-473a2a3725f40d9f` with screening policy 1. Validation negative log likelihood selected temperature 0.94. Test negative log likelihood changed from 0.072676 to 0.072648, while ten-bin expected calibration error worsened slightly from 0.00655 to 0.00704. No raw accuracy improvement is claimed.

Under the original policy with correct crop declarations, 2,844 of 3,095 test photos passed all checks (91.89% coverage). Among those, 2,834 classifications were correct and 10 incorrect (99.65% conditional accuracy). Of 251 withheld results, 218 failed probability or similarity checks, 7 had a crop mismatch and 26 failed photographic checks. These numbers depend on the known crop and controlled dataset.

For optional independent regression checks, place the Wikimedia Commons samples in ignored `artifacts/independent/` as [tomato.jpg](https://commons.wikimedia.org/wiki/File:Tomato_leaf.jpg), [potato.jpg](https://commons.wikimedia.org/wiki/File:Potato_leaves.jpg), [rice.jpg](https://commons.wikimedia.org/wiki/File:Rice_plant_(Oryza_sativa).jpg), [corn.jpg](https://commons.wikimedia.org/wiki/File:Corn_leaves.jpg) and [object.jpg](https://commons.wikimedia.org/wiki/File:Blue_Bicycle.JPG). The check used 500 px thumbnails for tomato and potato and 960 px for the others. The two field leaves were inconclusive, declared rice and corn were unsupported, and the bicycle received no label. The rice sample also had no label when declared tomato. These five examples check specific failures only. They were excluded from training and calibration.

### Screening policy 2

Keep `ml/domain.json` beside the original `ml/calibration.json`. The additional check activates for the matching checkpoint only. The service corrects EXIF orientation, centers a square around green pixels without stretching the original photo and flags possible screen borders or background interference. An atypical result means feature similarity fell below the predicted class’s validation cutoff, even if its softmax score was high. The new rule can move otherwise accepted results to uncertain. It keeps the original class cutoffs and temperature.

The additional check compares a photo’s normalized features with its predicted class centroid along a direction estimated from 120 separate [PlantDoc](https://github.com/pratikkayal/PlantDoc-Dataset) training images. The limit is the 99th percentile on correctly classified PlantVillage validation images. Weights stayed unchanged. With correct crop declarations, the new policy accepted 2,822/3,095 validation images (2,810 correct) and 2,825/3,095 test images (2,815 correct). On 124 test photos at 0.5×, 1× and 1.5× brightness it accepted 98, 116 and 110 respectively, with one error in the darker sample.

**Field performance remains inadequate for standalone diagnosis.** Of 77 PlantDoc test pictures in nine comparable class folders, the original policy accepted 29 with 9 matching the folder label. Framing alone accepted 24 with 8 matches. Revision 2 accepted only 2 and both disagreed with their labels. It returned 25 uncertain results, 21 crop mismatches and 29 atypical results. This was an exploratory regression check on web photos with potentially noisy labels. These results prompted the change and cannot substitute for a new independent field trial.

To reproduce, put PlantDoc tomato, potato and bell pepper test files in `artifacts/plantdoc/<original class>/<blob SHA>.jpg` and the first 120 matching training files in ascending Git blob SHA order under `artifacts/field-style/` with the same layout. The check used files under 6,000,000 bytes. `python -m ml.training.domain` regenerates the field reference. `python -m ml.training.field_check` checks both splits, brightness variants and field photos. The original evaluation JSON describes revision 1.

### Start inference

```powershell
python -m uvicorn ml.api:app --host 127.0.0.1 --port 8000
```

`GET /health` shows `ready`. If the checkpoint is absent, prediction returns 503. Restart after replacing it. `POST /predict` accepts a single JPEG, PNG or WebP under multipart field `image` up to 6 MiB by default and 16 megapixels. Send multipart `crop` with `image`. Express accepts `farm` and `cropId` for registered crops and `parent` for follow-ups. Check `status` before reading nullable `label` and `confidence`. Only `supported` releases a label. Other outcomes are `uncertain_disease`, `unsupported_crop`, `non_plant`, `unusable` and `inconclusive`. Only uncertain results store up to three same-crop candidates in scan history. Development logs include preprocessing, logits, the top five scores, thresholds and decision reasons for evaluated images. Keep this service private and configure its shared token before deployment.

### Start the application API

In a second terminal run the following commands.

```powershell
Set-Location backend
npm ci
npm run dev
```

With no `MONGODB_URI`, development mode downloads a local MongoDB executable on first use, binds it to loopback and persists data in `artifacts/data`. Supply `JWT_SECRET` for persistent sessions. If absent, `npm run dev` creates a temporary secret that changes on restart. No Atlas account is needed for this path. Use a separate test database for tests. For Atlas, set the connection string and secret and run `npm start`. The API defaults to `http://127.0.0.1:3000`. Check `GET /health`.

### Run Flutter

In a third terminal start an Android emulator, then run the following.

```powershell
Set-Location mobile
flutter pub get
flutter run
```

Debug Android builds use the emulator host `10.0.2.2:3000`. For a USB device, run `adb reverse tcp:3000 tcp:3000`. On first use of an Android release without a compiled `API_URL`, open Server settings on the sign-in screen, test and save the prefilled USB address `http://127.0.0.1:3000` or enter your HTTPS server. A compiled `API_URL` locks server selection. Web and desktop debug builds use `localhost:3000`. Release web builds without an override use the HTTPS page origin. Supply an HTTPS `API_URL` for separate deployments and desktop releases.

For public overrides set `API_URL`, `GOOGLE_WEB_CLIENT_ID` or `ENABLE_FCM` in the root file. From `mobile/` use this PowerShell allowlist. It passes only those public options to the app. Never pass the full `.env` to Flutter.

```powershell
$public = @(node --env-file=../.env -e "for(const k of ['API_URL','GOOGLE_WEB_CLIENT_ID','ENABLE_FCM']) if(process.env[k]) console.log('--dart-define='+k+'='+process.env[k])")
flutter run @public
# With signing configured, build the Android release with the same public options.
flutter build apk --release @public
```

## Configuration

| Consumer | Root variables | Purpose |
| --- | --- | --- |
| Express | `NODE_ENV`, `PORT`, `HOST`, `CORS_ORIGINS` | Listener defaults to `127.0.0.1:3000`. Use comma-separated exact frontend origins. Development also permits HTTP loopback origins. Native requests can omit Origin. |
| Express | `MONGODB_URI`, `JWT_SECRET` | Atlas URI with DB name and a random session secret of at least 32 characters. Required by `npm start`. The existing seven-day JWT is backed by a revocable MongoDB session. |
| Express | `SMTP_URL`, `MAIL_FROM` | Optional authenticated mail transport and verified sender for 15-minute single-use codes. Configure both together. |
| Express | `ML_SERVICE_URL` | FastAPI base address, default `http://127.0.0.1:8000`. |
| Express and FastAPI | `ML_SERVICE_TOKEN` | Same private bearer token on both services. Required in production. |
| FastAPI | `MODEL_PATH` | Path relative to the repository root or an absolute path. A valid checkpoint is required in production. |
| Express | `GEMINI_API_KEY`, `GEMINI_MODEL` | A [Gemini model](https://ai.google.dev/gemini-api/docs/models) with generateContent support. The default is `gemini-3.5-flash-lite`. |
| Express | `OPENWEATHER_API_KEY`, `OPENWEATHER_BASE_URL` | [OpenWeather](https://openweathermap.org/api) access to `/weather` and `/forecast` under `https://api.openweathermap.org/data/2.5`. |
| Express and FastAPI | `MAX_UPLOAD_SIZE_MB` | Integer from 1 to 16, default 6 MiB. |
| Express | `MAPTILER_API_KEY`, `MAPTILER_WEB_KEY`, `MAPTILER_KEY_RESTRICTED` | Dedicated public Android and browser keys. Configure [provider restrictions](https://docs.maptiler.com/guides/developer/credentials/api-key/) first, including allowed web origins and Android client identifiers. Set the flag to `true` only after confirming restrictions. The flag cannot set or verify provider controls. Never use a master key. Missing platform keys disable tiles on that platform. |
| Express | `MAPTILER_MAP_STYLE`, `MAPTILER_GEOCODING_ENABLED` | Default `streets-v2` and `true`. The authenticated map configuration returns only the public platform key, style and search option. |
| Express | `DATA_GOV_IN_API_KEY` | Server-only data.gov.in API key for daily mandi reports. |
| Express | `CLOUDINARY_URL` or `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, `CLOUDINARY_API_SECRET` | Optional authenticated image storage. Without it, only results are retained. |
| Express | `FIREBASE_SERVICE_ACCOUNT_JSON` | Optional single-line Firebase Admin JSON. Wrap in single quotes to preserve JSON escapes. |
| Flutter | `API_URL`, `ENABLE_FCM` | Public Express base URL and optional Firebase push flag. |
| Express and Flutter | `GOOGLE_WEB_CLIENT_ID` | Same public OAuth client ID for Android sign-in and audience verification. |

Generate independent random values for the JWT and ML secrets with `node -e "console.log(require('node:crypto').randomBytes(48).toString('hex'))"`. Express warns about missing provider keys in development and returns an actionable error for that feature. In production both provider keys are required. Requests have bounded timeouts, retry a transient failure once, and report quota errors without retrying them automatically.

Add an Android OAuth client with the application's package `com.agrosense.agrosense` and signing certificate SHA-1. Use a Web OAuth client in the same project. Set its public client ID in the server’s root `GOOGLE_WEB_CLIENT_ID` and restart Express. Android retrieves that value from `GET /auth/config` when no client ID was compiled. Register a separate Android client for each signing certificate. This flow uses native sign-in and server ID token verification. Firebase is optional for push. A verified Google address matching an existing password account must use that password account.

To enable push, register the Android package in Firebase, put the downloaded `google-services.json` in `mobile/android/app/`, configure Firebase Admin on the API and build with `ENABLE_FCM=true`. The app requests permission and registers device tokens. In-app notices remain available without Firebase. While the API runs it checks reminders each minute and forecasts every six hours. Forecast alerts also run on refresh. Thresholds are rain probability ≥80%, wind ≥40 km/h, low ≤2°C, high ≥38°C or thunderstorm codes. Consult local authorities for official warnings.

## Checks

```powershell
python -m pytest -q ml/tests
Set-Location backend
$env:MONGOMS_DOWNLOAD_DIR=Join-Path (Get-Location) "..\artifacts\mongodb"
npm test
Set-Location ..\mobile
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build web --no-web-resources-cdn
flutter build apk --debug
```

For opt-in integration testing, run FastAPI and use a separate PowerShell terminal at the repository root. This uses temporary MongoDB instances, real PlantVillage images and provider quota. Enable only the flags for which credentials or local artifacts are available.

```powershell
$env:MONGOMS_DOWNLOAD_DIR = Join-Path (Get-Location) 'artifacts/mongodb'
$env:TEST_INFERENCE = '1'
$env:TEST_FLUTTER = '1'
$env:TEST_GEMINI = '1'
$env:TEST_WEATHER = '1'
# Optional authenticated icon upload, thumbnail and deletion
$env:TEST_CLOUDINARY = '1'
Set-Location backend
node --test --env-file=../.env --test-concurrency=1
```

The standard tests use synthetic provider fixtures and run without cloud credentials. The ML suite skips its real-checkpoint test if the checkpoint, manifest or dataset is absent. The Flutter HTTP integration runs inside the inference test when both `TEST_INFERENCE` and `TEST_FLUTTER` are enabled.

To verify MapTiler and product publishing, start a local Express instance backed by an isolated test database with the Android map key and Cloudinary configured. From `mobile/`, run `flutter test test/live_test.dart --dart-define=TEST_POSTING=true --dart-define=API_URL=http://127.0.0.1:3000`. This uses provider quota, creates a temporary seller, uploads project icons, checks listings and removes the test data.

## Independent deployment

1. Create an Atlas database user restricted to the application database and allow only the API host's outbound addresses. Configure TLS using the Atlas-provided URI.
2. Deploy a native Python web service from the repository root. Install CPU PyTorch and torchvision, then `pip install -r ml/requirements.txt`. Provision `model.pt` from a private artifact store or persistent disk and set `MODEL_PATH`. Set `NODE_ENV=production` and a strong `ML_SERVICE_TOKEN` in the Python host’s environment. Run `uvicorn ml.api:app --host 0.0.0.0 --port $PORT` on the hosting platform's private network. Confirm readiness before connecting the API.
3. Deploy the `backend/` directory as a native Node web service on Render or equivalent. Build with `npm ci --omit=dev` and start with `npm start`. Configure `NODE_ENV=production`, the host-required bind address, `CORS_ORIGINS`, `ML_SERVICE_URL`, `ML_SERVICE_TOKEN`, `JWT_SECRET`, `MONGODB_URI`, `GEMINI_API_KEY`, `GEMINI_MODEL`, `OPENWEATHER_API_KEY` and optional integration variables in the Node host’s environment. Keep secrets out of deployment artifacts. Use HTTPS. Run one always-on instance for the reminder schedule. Sleeping hosts delay notifications.
4. Create an Android upload key and an ignored `mobile/android/key.properties` with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. Use an absolute path with forward slashes or a path relative to `mobile/android/app/`. Pass only public build values from the mobile build environment. From `mobile/` run `flutter build apk --release --dart-define=API_URL=https://api.example.com` and `flutter build appbundle --release --dart-define=API_URL=https://api.example.com`. Outputs are under `build/app/outputs/`. Release builds require signing. Back up the private keystore and its ignored properties file securely. Verify the universal APK with `apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk`.

5. For Flutter Web run `flutter build web --no-web-resources-cdn --dart-define=API_URL=https://api.example.com`. Serve `build/web` over HTTPS. Add that origin to both Express CORS and the dedicated MapTiler browser key.

The MIT license applies to this project's source code. Dataset, model initialization weights and provider services retain their own terms.
