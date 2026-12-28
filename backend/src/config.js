import { fileURLToPath } from "node:url";
import { config } from "dotenv";

export const root = fileURLToPath(new URL("../../", import.meta.url));
config({
  path: fileURLToPath(new URL("../../.env", import.meta.url)),
  quiet: true,
});

export function validate(env = process.env) {
  const errors = [];
  const production = env.NODE_ENV === "production";
  if (!/^mongodb(\+srv)?:\/\/.+/.test(env.MONGODB_URI || ""))
    errors.push("MONGODB_URI");
  if (!(env.JWT_SECRET?.trim().length >= 32))
    errors.push("JWT_SECRET (at least 32 characters)");
  const port = Number(env.PORT ?? 3000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) errors.push("PORT");
  const ml = URL.parse(
    env.ML_SERVICE_URL || env.ML_URL || "http://127.0.0.1:8000",
  );
  if (!ml || !["http:", "https:"].includes(ml.protocol))
    errors.push("ML_SERVICE_URL");
  if (production && !env.ML_SERVICE_TOKEN?.trim())
    errors.push("ML_SERVICE_TOKEN");
  if (
    env.GOOGLE_WEB_CLIENT_ID &&
    !/^[\w-]+\.apps\.googleusercontent\.com$/.test(
      env.GOOGLE_WEB_CLIENT_ID.trim(),
    )
  )
    errors.push("GOOGLE_WEB_CLIENT_ID");
  if (Boolean(env.SMTP_URL) !== Boolean(env.MAIL_FROM))
    errors.push("SMTP_URL and MAIL_FROM together");
  if (env.FIREBASE_SERVICE_ACCOUNT_JSON) {
    try {
      const json = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
      if (!json.project_id || !json.client_email || !json.private_key)
        throw Error();
    } catch {
      errors.push("FIREBASE_SERVICE_ACCOUNT_JSON");
    }
  }
  if (
    env.OPENWEATHER_BASE_URL &&
    URL.parse(env.OPENWEATHER_BASE_URL)?.origin !==
      "https://api.openweathermap.org"
  )
    errors.push("OPENWEATHER_BASE_URL");
  for (const key of ["GEMINI_API_KEY", "OPENWEATHER_API_KEY"]) {
    if (env[key]?.trim()) continue;
    if (production) errors.push(key);
    else console.warn("Missing " + key + ". This integration is disabled.");
  }
  const mb = Number(env.MAX_UPLOAD_SIZE_MB || "6");
  if (!Number.isInteger(mb) || mb < 1 || mb > 16)
    errors.push("MAX_UPLOAD_SIZE_MB (1-16)");
  if (env.MAPTILER_MAP_STYLE && !/^[a-z0-9_-]+$/i.test(env.MAPTILER_MAP_STYLE))
    errors.push("MAPTILER_MAP_STYLE");
  if (
    (env.MAPTILER_API_KEY || env.MAPTILER_WEB_KEY) &&
    env.MAPTILER_KEY_RESTRICTED !== "true"
  )
    console.warn(
      "Map delivery disabled. Restrict public keys before setting MAPTILER_KEY_RESTRICTED=true.",
    );
  const cloud = [
    env.CLOUDINARY_CLOUD_NAME,
    env.CLOUDINARY_API_KEY,
    env.CLOUDINARY_API_SECRET,
  ];
  if (cloud.some(Boolean) && !cloud.every(Boolean))
    errors.push("complete CLOUDINARY credentials");
  if (errors.length)
    throw Error(
      "Check root .env or hosting configuration: " + errors.join(", "),
    );
}
