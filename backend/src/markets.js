import mongoose from "mongoose";
import { z } from "zod";
import { fail, limit, str } from "./common.js";

const Price = mongoose.model(
  "Price",
  new mongoose.Schema({
    commodity: String,
    state: String,
    district: String,
    market: String,
    variety: String,
    grade: String,
    day: String,
    min: Number,
    max: Number,
    modal: Number,
    checked: Date,
  })
    .index(
      {
        commodity: 1,
        state: 1,
        district: 1,
        market: 1,
        variety: 1,
        grade: 1,
        day: 1,
      },
      { unique: true },
    )
    .index({ commodity: 1, day: -1 })
    .index({ checked: 1 }, { expireAfterSeconds: 31536000 }),
);
const input = z.object({
  commodity: str(),
  state: str().optional(),
  district: str().optional(),
  market: str().optional(),
  page: z.coerce.number().int().min(1).max(500).default(1),
});
const fields = ["commodity", "state", "district", "market", "variety", "grade"];
const key = (r) => JSON.stringify(fields.map((f) => r[f]));
export function parsePrice(row) {
  const parts = /^(\d{2})\/(\d{2})\/(\d{4})$/.exec(row.arrival_date);
  if (!parts) return;
  const day = parts[3] + "-" + parts[2] + "-" + parts[1];
  if (!z.iso.date().safeParse(day).success) return;
  const item = { day };
  for (const f of fields) {
    item[f] = typeof row[f] === "string" ? row[f].trim() : "";
    if (!item[f] && f !== "grade" && f !== "variety") return;
  }
  for (const field of ["min", "max", "modal"]) {
    const value = String(row[field + "_price"]).trim();
    if (!/^\d+(\.\d+)?$/.test(value) || !Number.isFinite(+value)) return;
    item[field] = +value;
  }
  if (item.min > item.modal || item.modal > item.max) return;
  return item;
}
export async function marketPrices(query) {
  if (!process.env.DATA_GOV_IN_API_KEY)
    throw Error("Missing market credentials");
  const url = new URL(
    "https://api.data.gov.in/resource/9ef84268-d588-465a-a308-a864a43d0070",
  );
  url.searchParams.set("api-key", process.env.DATA_GOV_IN_API_KEY);
  url.searchParams.set("format", "json");
  url.searchParams.set("limit", "50");
  url.searchParams.set("offset", String((query.page - 1) * 50));
  for (const k of ["commodity", "state", "district", "market"])
    if (query[k]) url.searchParams.set("filters[" + k + "]", query[k]);
  const response = await fetch(url, {
    signal: AbortSignal.timeout(12000),
    redirect: "error",
  });
  if (!response.ok) throw Error("Market feed failed");
  const doc = await response.json();
  if (!Array.isArray(doc.records) || doc.status === "error")
    throw Error("Invalid feed");
  return doc.records;
}
export function markets(app, fetchPrices = marketPrices) {
  app.get("/markets", limit(20), async (req, res) => {
    const query = input.parse(req.query);
    const { page, ...filters } = query;
    const match = Object.entries(filters).map(([f, v]) => ({
      [f]: new RegExp(
        "^" + v.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "$",
        "i",
      ),
    }));
    let prices,
      cached = false;
    try {
      const raw = await fetchPrices(query);
      prices = raw
        .map(parsePrice)
        .filter(
          (r) =>
            r &&
            Object.entries(filters).every(
              ([f, v]) => r[f].toLowerCase() === v.toLowerCase(),
            ),
        );
      prices = [...new Map(prices.map((r) => [key(r) + r.day, r])).values()];
      if (raw.length && !prices.length) throw Error("No valid prices");
    } catch {
      cached = true;
      prices = await Price.find({ $and: match })
        .sort({ day: -1, _id: 1 })
        .skip((page - 1) * 50)
        .limit(50)
        .select("-_id -__v")
        .lean();
      if (!prices.length) fail(503, "Market prices unavailable.");
    }
    const now = new Date();
    if (!cached && prices.length) {
      await Price.bulkWrite(
        prices.map((r) => ({
          updateOne: {
            filter: {
              ...Object.fromEntries(fields.map((f) => [f, r[f]])),
              day: r.day,
            },
            update: { $set: { ...r, checked: now } },
            upsert: true,
          },
        })),
      );
    }
    const history = prices.length
      ? await Price.find({
          $or: prices.map((r) =>
            Object.fromEntries(fields.map((f) => [f, r[f]])),
          ),
        })
          .sort({ day: -1 })
          .limit(3000)
          .lean()
      : [];
    for (const row of prices) {
      row.checked ??= now;
      row.trend = history
        .filter((r) => key(r) === key(row) && r.day <= row.day)
        .slice(0, 30)
        .reverse()
        .map(({ day, modal }) => ({ day, modal }));
    }
    res.json({
      source: "AGMARKNET · data.gov.in",
      cached,
      prices,
      page,
      more: prices.length === 50,
    });
  });
  app.get("/map-config", limit(60), (req, res) => {
    const env = process.env;
    const key =
      req.query.platform === "web"
        ? env.MAPTILER_WEB_KEY
        : env.MAPTILER_API_KEY;
    if (!key || env.MAPTILER_KEY_RESTRICTED !== "true")
      fail(503, "Maps unavailable.");
    res.set("Cache-Control", "private, no-store").json({
      key,
      style: env.MAPTILER_MAP_STYLE || "streets-v2",
      geocoding: env.MAPTILER_GEOCODING_ENABLED !== "false",
    });
  });
}
