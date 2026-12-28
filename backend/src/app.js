import { records, deleteScans } from "./records.js";
import { markets } from "./markets.js";
import { commerce, eraseShop } from "./commerce.js";
import express from "express";
import helmet from "helmet";
import multer from "multer";
import { z } from "zod";
import {
  Farm,
  Activity,
  Scan,
  Turn,
  User,
  Notice,
  owned,
  profile,
} from "./db.js";
import { authRouter, authenticate } from "./auth.js";
import { cors } from "./cors.js";
import { fail, id, str, languages, page, limit } from "./common.js";
import { services, checkWeather } from "./services.js";

const crop = z.object({
  name: str(),
  _id: id.optional(),
  area: z.number().positive().max(1e7).nullable().optional(),
  stage: z
    .enum(["seedling", "vegetative", "flowering", "fruiting", "maturity"])
    .nullable()
    .optional(),
  harvest: z.iso.date().nullable().optional(),
  planted: z.iso.date().optional(),
  notes: z.string().trim().max(500).optional(),
});
function checkIds(input, farm) {
  const ids = new Set();
  for (const c of input.crops) {
    if (c._id && (!farm?.crops.id(c._id) || ids.has(c._id)))
      fail(409, "Crop no longer available.");
    if (c._id) ids.add(c._id);
    if (
      (input.acres && c.area > input.acres) ||
      (c.harvest && c.planted && c.harvest < c.planted)
    )
      fail(400, "Check your input and try again.");
  }
}
const farmInput = z.object({
  name: str(),
  soil: z.string().trim().max(80).optional(),
  location: z.string().trim().max(120).default(""),
  acres: z.number().positive().max(1e7).nullable().optional(),
  crops: z.array(crop).max(100).default([]),
});
const farmFor = async (req) => {
  const farm = await Farm.findOne({
    _id: id.parse(req.params.id),
    owner: req.user.id,
  });
  if (!farm) fail(404, "Farm not found.");
  return farm;
};
export function createApp(overrides = {}) {
  const integrations = { ...services, ...overrides };
  const app = express();
  app.use(helmet(), cors(), express.json({ limit: "128kb" }));
  app.get("/health", (_, res) => res.json({ ok: true }));
  app.use("/auth", authRouter(integrations));
  app.use(authenticate);
  commerce(app, integrations);
  app.post("/logout", async (req, res) => {
    await req.session.deleteOne();
    if (req.body?.token)
      await User.updateOne(
        { _id: req.user.id },
        { $pull: { devices: str(4096).parse(req.body.token) } },
      );
    res.sendStatus(204);
  });
  app.get("/me", (req, res) => res.json(profile(req.user)));
  app.patch("/me", async (req, res) => {
    const input = z
      .object({
        name: str(),
        role: z.enum([
          "Farmer",
          "Agricultural student",
          "Agricultural professional",
          "Other",
        ]),
        preferredCrops: z.array(str()).max(100),
        interests: z.array(str()).max(12),
        region: z.string().trim().max(120),
        places: z
          .array(
            z.object({
              name: str(240),
              point: str().refine((v) => {
                const parts = v.split(",");
                return (
                  parts.length === 2 &&
                  parts.every(
                    (n, i) =>
                      n.trim() &&
                      Number.isFinite(+n) &&
                      Math.abs(+n) <= (i ? 180 : 90),
                  )
                );
              }),
            }),
          )
          .max(100),
        language: languages,
        favorites: z.array(str(400)).max(100),
        notifications: z.boolean(),
        onboarded: z.boolean(),
      })
      .partial()
      .strict()
      .parse(req.body);
    req.user.set(input);
    await req.user.save();
    res.json(profile(req.user));
  });
  app.delete("/me", async (req, res) => {
    const owner = req.user.id;
    await eraseShop(req.user, integrations);
    for (const scan of await Scan.find({ owner, photo: { $exists: true } }))
      await integrations.remove(scan.photo);
    for (const model of owned) await model.deleteMany({ owner });
    await User.deleteOne({ _id: owner });
    res.sendStatus(204);
  });
  app.get("/farms", async (req, res) =>
    res.json(await Farm.find({ owner: req.user.id }).sort({ createdAt: 1 })),
  );
  app.post("/farms", async (req, res) => {
    const input = farmInput.parse(req.body);
    checkIds(input);
    res.status(201).json(await Farm.create({ ...input, owner: req.user.id }));
  });
  app.put("/farms/:id", async (req, res) => {
    const farm = await farmFor(req);
    const input = farmInput.parse(req.body);
    checkIds(input, farm);
    farm.set(input);
    res.json(await farm.save());
  });
  app.delete("/farms/:id", async (req, res) => {
    const farm = await farmFor(req);
    await deleteScans({ owner: req.user.id, farm: farm.id }, integrations);
    await Activity.deleteMany({ owner: req.user.id, farm: farm.id });
    await farm.deleteOne();
    res.sendStatus(204);
  });
  app.post("/farms/:id/crops", async (req, res) => {
    const farm = await farmFor(req);
    if (farm.crops.length >= 100) fail(400, "Crop limit reached.");
    const item = crop.parse(req.body);
    checkIds({ crops: [item], acres: farm.acres });
    farm.crops.push(item);
    res.status(201).json(await farm.save());
  });
  app.delete("/farms/:id/crops/:crop", async (req, res) => {
    const farm = await farmFor(req);
    const row = farm.crops.id(id.parse(req.params.crop));
    if (!row) fail(404, "Crop not found.");
    row.deleteOne();
    res.json(await farm.save());
  });
  records(app, integrations, farmFor);
  markets(app, integrations.marketPrices);
  app.get("/farms/:id/weather", limit(60), async (req, res) =>
    res.json(
      await checkWeather(
        req.user,
        await farmFor(req),
        integrations.weather,
        languages.optional().parse(req.query.language),
      ),
    ),
  );
  for (const [path, model] of Object.entries({
    activities: Activity,
    scans: Scan,
    notifications: Notice,
  })) {
    app.get("/" + path, async (req, res) => res.json(await page(model, req)));
  }
  const threadName = z.string().regex(/^(legacy|[a-zA-Z0-9_-]{12,64})$/);
  const filterThread = (name) => ({ thread: name === "legacy" ? null : name });
  app.get("/chat", async (req, res) =>
    res.json(
      await page(
        Turn,
        req,
        req.query.thread
          ? filterThread(threadName.parse(req.query.thread))
          : {},
      ),
    ),
  );
  app.delete("/chat/:thread", async (req, res) => {
    await Turn.deleteMany({
      owner: req.user.id,
      ...filterThread(threadName.parse(req.params.thread)),
    });
    res.sendStatus(204);
  });
  app.post("/chat", limit(12), async (req, res) => {
    const question = str(1600).parse(req.body?.question);
    const language = languages.optional().parse(req.body?.language);
    const thread = threadName.default("legacy").parse(req.body?.thread);
    const answer = await integrations.answer(
      req.user,
      question,
      language,
      thread,
    );
    res
      .status(201)
      .json(
        await Turn.create({
          owner: req.user.id,
          thread: thread === "legacy" ? undefined : thread,
          question,
          answer,
        }),
      );
  });
  app.post("/devices", async (req, res) => {
    const token = str(4096).parse(req.body?.token);
    await User.updateMany(
      { _id: { $ne: req.user.id } },
      { $pull: { devices: token } },
    );
    await User.updateOne(
      { _id: req.user.id },
      { $addToSet: { devices: token } },
    );
    res.sendStatus(204);
  });
  app.patch("/notifications/read", async (req, res) => {
    await Notice.updateMany(
      { owner: req.user.id, read: false },
      { read: true },
    );
    res.sendStatus(204);
  });
  app.use((req, res) => res.status(404).json({ error: "Route not found." }));
  app.use((error, req, res, next) => {
    if (error.public)
      return res.status(error.status).json({ error: error.message });
    if (error instanceof z.ZodError || error.type === "entity.parse.failed")
      return res.status(400).json({ error: "Check your input and try again." });
    if (
      error instanceof multer.MulterError ||
      error.type === "entity.too.large"
    )
      return res
        .status(413)
        .json({ error: "Invalid upload or file too large." });
    if (error.code === 11000)
      return res.status(409).json({ error: "This entry already exists." });
    console.error("Request failed", error.name);
    res.status(500).json({ error: "Something went wrong. Please try again." });
  });
  return app;
}
