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
import { services, checkWeather, notify } from "./services.js";

const crop = z.object({
  name: str(),
  planted: z.iso.date().optional(),
  notes: z.string().trim().max(500).optional(),
});
const farmInput = z.object({
  name: str(),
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
const upload = multer({
  storage: multer.memoryStorage(),
  limits: { files: 1, fileSize: 6 * 1024 * 1024, fields: 0 },
});
export function createApp(overrides = {}) {
  const integrations = { ...services, ...overrides };
  const app = express();
  app.use(helmet(), cors(), express.json({ limit: "128kb" }));
  app.get("/health", (_, res) => res.json({ ok: true }));
  app.use("/auth", authRouter(integrations));
  app.use(authenticate);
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
        language: languages,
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
    res.status(201).json(await Farm.create({ ...input, owner: req.user.id }));
  });
  app.put("/farms/:id", async (req, res) => {
    const farm = await farmFor(req);
    farm.set(farmInput.parse(req.body));
    res.json(await farm.save());
  });
  app.delete("/farms/:id", async (req, res) => {
    const farm = await farmFor(req);
    await Activity.deleteMany({ owner: req.user.id, farm: farm.id });
    await farm.deleteOne();
    res.sendStatus(204);
  });
  app.post("/farms/:id/crops", async (req, res) => {
    const farm = await farmFor(req);
    if (farm.crops.length >= 100) fail(400, "Crop limit reached.");
    farm.crops.push(crop.parse(req.body));
    res.status(201).json(await farm.save());
  });
  app.delete("/farms/:id/crops/:crop", async (req, res) => {
    const farm = await farmFor(req);
    const row = farm.crops.id(id.parse(req.params.crop));
    if (!row) fail(404, "Crop not found.");
    row.deleteOne();
    res.json(await farm.save());
  });
  app.post("/farms/:id/activities", async (req, res) => {
    const farm = await farmFor(req);
    const input = z
      .object({
        clientId: str(100),
        text: str(500),
        date: z.iso.datetime(),
        remindAt: z.iso.datetime().optional(),
      })
      .parse(req.body);
    const task = await Activity.findOneAndUpdate(
      { owner: req.user.id, clientId: input.clientId },
      { $setOnInsert: { ...input, farm: farm.id } },
      { returnDocument: "after", upsert: true },
    );
    res.status(201).json(task);
  });
  app.get("/farms/:id/weather", limit(60), async (req, res) =>
    res.json(
      await checkWeather(req.user, await farmFor(req), integrations.weather),
    ),
  );
  for (const [path, model] of Object.entries({
    activities: Activity,
    scans: Scan,
    chat: Turn,
    notifications: Notice,
  })) {
    app.get("/" + path, async (req, res) => res.json(await page(model, req)));
  }
  app.post("/scans", limit(15), upload.single("image"), async (req, res) => {
    const file = req.file;
    if (
      !file ||
      !["image/jpeg", "image/png", "image/webp"].includes(file.mimetype)
    )
      fail(422, "Choose a JPEG, PNG or WebP image.");
    const result = await integrations.predict(file);
    const photo = await integrations.upload(file);
    let scan;
    try {
      scan = await Scan.create({ ...result, photo, owner: req.user.id });
    } catch (e) {
      if (photo) await integrations.remove(photo);
      throw e;
    }
    await notify(
      req.user,
      "scan",
      "Leaf scan ready",
      "Open the result and check the symptoms before acting.",
      scan.id,
    );
    res.status(201).json(scan);
  });
  app.post("/chat", limit(12), async (req, res) => {
    const question = str(1600).parse(req.body?.question);
    const answer = await integrations.answer(req.user, question);
    res
      .status(201)
      .json(await Turn.create({ owner: req.user.id, question, answer }));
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
        .json({ error: "Invalid upload. Select one photo up to 6 MB." });
    if (error.code === 11000)
      return res.status(409).json({ error: "This entry already exists." });
    console.error("Request failed", error.name);
    res.status(500).json({ error: "Something went wrong. Please try again." });
  });
  return app;
}
