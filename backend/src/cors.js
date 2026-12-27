const methods = "GET, POST, PUT, PATCH, DELETE, OPTIONS";
const headers = "Content-Type, Authorization";

export function cors() {
  const local = ["development", "test"].includes(
    process.env.NODE_ENV ?? "development",
  );
  const allowed = new Set(
    (process.env.CORS_ORIGINS ?? "")
      .split(",")
      .map((value) => value.trim().replace(/\/$/, ""))
      .filter(Boolean),
  );

  return (req, res, next) => {
    res.vary("Origin");
    const origin = req.get("Origin");
    if (!origin) return next(); // Native clients do not send a browser Origin.

    const url = URL.parse(origin);
    const loopback =
      local &&
      url?.protocol === "http:" &&
      (url.hostname === "localhost" || url.hostname === "127.0.0.1");
    if (
      url?.origin !== origin ||
      !["http:", "https:"].includes(url.protocol) ||
      !(loopback || allowed.has(origin))
    ) {
      return res.status(403).json({ error: "Origin not allowed." });
    }

    res.set("Access-Control-Allow-Origin", origin);
    if (req.method !== "OPTIONS") return next();

    // The app sends bearer tokens explicitly. No cross-origin cookies are used.
    res.set("Access-Control-Allow-Methods", methods);
    res.set("Access-Control-Allow-Headers", headers);
    return res.status(204).end();
  };
}
