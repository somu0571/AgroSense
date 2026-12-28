import { test } from "node:test";
import assert from "node:assert/strict";
import { weather, providerJson, summarize } from "../src/providers.js";
import { validate } from "../src/config.js";

const now = {
  dt: 1798740000,
  name: "Pune",
  timezone: 19800,
  main: { temp: 24, feels_like: 25, humidity: 66 },
  weather: [{ id: 800, icon: "01d", description: "clear sky" }],
  wind: { speed: 5 },
  sys: { sunrise: 1798699800, sunset: 1798739400, country: "IN" },
};
const outlook = {
  list: Array.from({ length: 40 }, (_, i) => ({
    ...now,
    dt: now.dt + 10800 * (i + 1),
    pop: i === 2 ? 0.85 : 0.1,
  })),
};
const json = (o, status = 200) => Response.json(o, { status });
test("production validates secrets by name without disclosing values", () => {
  assert.throws(
    () => validate({ NODE_ENV: "production" }),
    /MONGODB_URI.*JWT_SECRET.*ML_SERVICE_TOKEN.*GEMINI_API_KEY.*OPENWEATHER_API_KEY/,
  );
});
test("weather in local time, five days, probability and missing fields", () => {
  const w = summarize(now, outlook);
  assert.equal(w.temperature, 24);
  assert.equal(w.feelsLike, 25);
  assert.equal(w.wind, 18);
  assert.equal(w.days.length, 5);
  assert.equal(w.days[0].rain, 85);
  assert.equal(
    w.time,
    new Date((now.dt + 19800) * 1000).toISOString().slice(0, 16),
  );
  assert.equal(
    w.days[0].date,
    new Date((now.dt + 10800 + 19800) * 1000).toISOString().slice(0, 10),
  );
  assert.ok(w.alerts.includes("High chance of rain"));
  assert.equal(summarize(now, { list: [now] }).days[0].rain, null);
  assert.throws(() => summarize(now, { list: [] }), /incomplete/);
  assert.throws(
    () => summarize(now, { list: [{ ...now, pop: 2 }] }),
    /incomplete/,
  );
});
test("city and coordinates, metric, localized, cached, invalid inputs", async (t) => {
  process.env.OPENWEATHER_API_KEY = "test";
  const calls = [];
  t.mock.method(globalThis, "fetch", async (url) => {
    const u = new URL(url);
    calls.push(u.searchParams);
    return json(u.pathname.endsWith("/forecast") ? outlook : now);
  });
  await Promise.all([weather("Pune", "Hindi"), weather("Pune", "Hindi")]);
  await weather("Pune", "Hindi");
  assert.equal(calls.length, 2);
  assert.equal(calls[0].get("q"), "Pune");
  assert.equal(calls[0].get("lang"), "hi");
  await weather("18.52, 73.85");
  assert.equal(calls[2].get("lat"), "18.52");
  assert.equal(calls[2].get("lon"), "73.85");
  assert.equal(calls[2].get("units"), "metric");
  await assert.rejects(weather("91, 73.85"), { status: 400 });
  await assert.rejects(weather(""), { status: 400 });
});
test("invalid keys, model, city, quota and transient network errors", async (t) => {
  let status = 400;
  let count = 0;
  t.mock.method(globalThis, "fetch", async () => {
    count++;
    if (status === 0) throw new DOMException("test", "TimeoutError");
    return json({ error: { message: "API key not valid" } }, status);
  });
  const go = (provider) => providerJson(provider, "https://example.org");
  await assert.rejects(go("Gemini"), /rejected/);
  status = 401;
  await assert.rejects(go("OpenWeather"), /rejected/);
  status = 404;
  await assert.rejects(go("Gemini"), /model unavailable/);
  await assert.rejects(go("OpenWeather"), /Location not found/);
  status = 429;
  for (const provider of ["Gemini", "OpenWeather"])
    await assert.rejects(go(provider), { status: 429 });
  assert.equal(count, 6);
  status = 0;
  await assert.rejects(go("OpenWeather"), { status: 504 });
  assert.equal(count, 8);
  status = 503;
  await assert.rejects(go("Gemini"), { status: 503 });
  assert.equal(count, 10);
});
test("retry recovers from temporary outage", async (t) => {
  let count = 0;
  t.mock.method(globalThis, "fetch", async () =>
    ++count === 1 ? json({}, 503) : json({ ok: true }),
  );
  assert.deepEqual(await providerJson("Gemini", "https://example.org"), {
    ok: true,
  });
});
