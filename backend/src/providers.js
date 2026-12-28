import { setTimeout as delay } from "node:timers/promises";
import { z } from "zod";
import { fail } from "./common.js";

// Never forward provider response bodies or request URLs to the client or logs.
export async function providerJson(provider, url, options = {}) {
  const weather = provider === "OpenWeather";
  for (let attempt = 0; attempt < 2; attempt++) {
    if (attempt) await delay(300 + Math.random() * 200);
    const signal = AbortSignal.timeout(weather ? 7000 : 23000);
    try {
      const response = await fetch(url, {
        ...options,
        redirect: "error",
        signal,
      });
      const data = await response.json().catch(() => null);
      signal.throwIfAborted();
      const status =
        response.ok && weather && data?.cod != null
          ? Number(data.cod)
          : response.status;
      if (status === 429)
        fail(429, provider + " request limit reached. Try again later.");
      if (
        [401, 403].includes(status) ||
        (status === 400 && /api.?key/i.test(JSON.stringify(data)))
      )
        fail(
          503,
          provider +
            " rejected the server key. Check credentials and API access.",
        );
      if (weather && [400, 404].includes(status))
        fail(404, "Location not found. Check the city or coordinates.");
      if (!weather && status === 404)
        fail(503, "Gemini model unavailable. Check GEMINI_MODEL.");
      if ([500, 502, 503, 504].includes(status) && !attempt) continue;
      if (status !== 200)
        fail(503, provider + " is unavailable. Try again later.");
      if (!data || typeof data !== "object")
        fail(502, provider + " returned incomplete data.");
      return data;
    } catch (e) {
      if (e.public) throw e;
      if (attempt) {
        if (signal.aborted || e.name === "TimeoutError")
          fail(504, provider + " timed out. Please retry.");
        fail(503, provider + " is unavailable. Try again later.");
      }
    }
  }
}

const timestamp = z.number().int().positive().max(253402214399);
const offset = z.number().int().min(-43200).max(50400);
const conditions = z
  .array(
    z.object({
      id: z.number().int(),
      description: z.string().trim().min(1),
      icon: z.string().regex(/^\d{2}[dn]$/),
    }),
  )
  .nonempty();
const observation = z.object({
  dt: timestamp,
  weather: conditions,
  wind: z.object({ speed: z.number().nonnegative().optional() }).optional(),
  main: z.object({
    temp: z.number(),
    feels_like: z.number().optional(),
    humidity: z.number().min(0).max(100).optional(),
    temp_min: z.number().optional(),
    temp_max: z.number().optional(),
  }),
});
const current = observation.extend({
  name: z.string().optional(),
  timezone: offset,
  sys: z
    .object({
      country: z.string().optional(),
      sunrise: timestamp.optional(),
      sunset: timestamp.optional(),
    })
    .optional(),
});
const forecast = z.object({
  list: z
    .array(observation.extend({ pop: z.number().min(0).max(1).optional() }))
    .nonempty(),
});

function query(location) {
  if (!location) fail(400, "Add a city or coordinates to your farm.");
  if (/^[+\d.\s,-]+$/.test(location)) {
    const pair = location.split(",").map((v) => v.trim());
    const [lat, lon] = pair.map(Number);
    if (
      pair.length !== 2 ||
      pair.some((v) => !v) ||
      !(Math.abs(lat) <= 90 && Math.abs(lon) <= 180)
    )
      fail(400, "Use latitude, longitude within valid ranges.");
    return { lat, lon };
  }
  return { q: location };
}
const speed = (value) => (value == null ? null : Math.round(value * 36) / 10);
const condition = (row) => ({
  code: row.weather[0].id,
  icon: row.weather[0].icon,
  description: row.weather[0].description,
});
const maxAvailable = (values) => {
  const valid = values.filter(Number.isFinite);
  return valid.length ? Math.max(...valid) : null;
};

export function summarize(now, outlook, location) {
  const c = current.safeParse(now),
    f = forecast.safeParse(outlook);
  if (!c.success || !f.success)
    fail(502, "OpenWeather returned incomplete data.");
  const w = c.data;
  const local = (dt) =>
    dt == null
      ? null
      : new Date((dt + w.timezone) * 1000).toISOString().slice(0, 16);
  const groups = Map.groupBy(
    f.data.list.toSorted((a, b) => a.dt - b.dt),
    (row) => local(row.dt).slice(0, 10),
  );
  const days = Array.from(groups, ([date, slots]) => {
    const noon = Date.parse(date + "T12:00:00Z") / 1000 - w.timezone;
    const nearest = slots.reduce((a, b) =>
      Math.abs(a.dt - noon) <= Math.abs(b.dt - noon) ? a : b,
    );
    const pop = maxAvailable(slots.map((s) => s.pop));
    return {
      date,
      ...condition(nearest),
      low: Math.min(...slots.map((s) => s.main.temp_min ?? s.main.temp)),
      high: Math.max(...slots.map((s) => s.main.temp_max ?? s.main.temp)),
      rain: pop == null ? null : Math.round(pop * 100),
      wind: speed(maxAvailable(slots.map((s) => s.wind?.speed))),
      storm: slots.some((s) => s.weather[0].id >= 200 && s.weather[0].id < 300),
    };
  }).slice(0, 5);
  const alerts = [];
  const first = days[0];
  if (first.rain >= 80) alerts.push("High chance of rain");
  if (first.wind >= 40) alerts.push("Strong winds forecast");
  if (first.low <= 2) alerts.push("Possible frost");
  if (first.high >= 38) alerts.push("High temperatures forecast");
  if (first.storm) alerts.push("Thunderstorm forecast");
  return {
    provider: "OpenWeather",
    place: [w.name, w.sys?.country].filter(Boolean).join(", ") || location,
    time: local(w.dt),
    updatedAt: new Date().toISOString(),
    ...condition(w),
    temperature: w.main.temp,
    feelsLike: w.main.feels_like ?? null,
    humidity: w.main.humidity ?? null,
    wind: speed(w.wind?.speed),
    sunrise: local(w.sys?.sunrise),
    sunset: local(w.sys?.sunset),
    days,
    alerts,
  };
}

const cache = new Map();
export async function weather(location, language) {
  const params = query(location?.trim());
  const appid = process.env.OPENWEATHER_API_KEY?.trim();
  if (!appid) fail(503, "Weather needs OPENWEATHER_API_KEY on the server.");
  const lang = language === "Hindi" ? "hi" : "en";
  const key = JSON.stringify({ params, lang });
  const cached = cache.get(key);
  if (cached?.expires > Date.now()) return cached.value;
  const base = (
    process.env.OPENWEATHER_BASE_URL ||
    "https://api.openweathermap.org/data/2.5"
  ).replace(/\/+$/, "");
  const queryString = new URLSearchParams({
    ...params,
    units: "metric",
    lang,
    appid,
  });
  const value = Promise.all(
    ["weather", "forecast"].map((endpoint) =>
      providerJson("OpenWeather", base + "/" + endpoint + "?" + queryString),
    ),
  ).then(([now, outlook]) => summarize(now, outlook, location));
  if (cache.size >= 256) cache.delete(cache.keys().next().value);
  cache.set(key, { value, expires: Date.now() + 600000 });
  try {
    return await value;
  } catch (err) {
    cache.delete(key);
    throw err;
  }
}
