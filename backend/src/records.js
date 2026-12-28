import { z } from "zod";
import multer from "multer";
import { Activity, Farm, Scan } from "./db.js";
import { fail, id, str, limit } from "./common.js";
import { notify } from "./services.js";

const taskInput = z.object({
  clientId: str(100),
  text: str(500),
  date: z.iso.datetime(),
  remindAt: z.iso.datetime().nullable().default(null),
  kind: z
    .enum([
      "planting",
      "harvest",
      "irrigation",
      "fertilizer",
      "inspection",
      "treatment",
      "note",
      "custom",
    ])
    .default("note"),
  completed: z.boolean().default(false),
  cropId: id.nullable().default(null),
  kg: z.number().nonnegative().max(1e10).nullable().default(null),
  area: z.number().positive().max(1e7).nullable().default(null),
});
function checkCrop(farm, cropId) {
  if (cropId && !farm?.crops.id(cropId)) fail(409, "Crop no longer available.");
}
function taskFor(farm, body) {
  const input = taskInput.parse(body);
  checkCrop(farm, input.cropId);
  if (
    (input.kg != null || input.area != null) &&
    (!input.cropId ||
      input.kind !== "harvest" ||
      !input.completed ||
      !input.area ||
      input.kg == null ||
      (farm.acres && farm.acres < input.area))
  )
    fail(400, "Check your input and try again.");
  if (input.completed && Date.parse(input.date) > Date.now() + 60000)
    fail(400, "Check your input and try again.");
  if (input.completed) input.remindAt = null;
  return input;
}
const observation = z.object({
  notes: z.string().trim().max(500).optional(),
  treatment: z.string().trim().max(500).optional(),
  treated: z.iso.date().optional(),
  observation: z.enum(["better", "same", "worse", "unknown"]).optional(),
});
const scanInput = observation.extend({
  farm: id.optional(),
  cropId: id.optional(),
  parent: id.optional(),
  crop: str().optional(),
});
export function matches(file) {
  if (!file) return false;
  const bytes = file.buffer;
  switch (file.mimetype) {
    case "image/jpeg":
      return bytes.subarray(0, 3).toString("hex") === "ffd8ff";
    case "image/png":
      return bytes.subarray(0, 8).toString("hex") === "89504e470d0a1a0a";
    case "image/webp":
      return (
        bytes.toString("ascii", 0, 4) === "RIFF" &&
        bytes.toString("ascii", 8, 12) === "WEBP"
      );
    default:
      return false;
  }
}
export async function deleteScans(filter, integrations) {
  for await (const row of Scan.find(filter).cursor())
    if (row.photo) await integrations.remove(row.photo);
  await Scan.deleteMany(filter);
}
export function records(app, integrations, farmFor) {
  app.post("/farms/:id/activities", limit(80), async (req, res) => {
    const farm = await farmFor(req);
    const input = taskFor(farm, req.body);
    const task = await Activity.findOneAndUpdate(
      { owner: req.user.id, clientId: input.clientId },
      {
        $setOnInsert: {
          ...input,
          farm: farm.id,
          createdAt: new Date(),
          updatedAt: new Date(),
        },
      },
      { returnDocument: "after", upsert: true, timestamps: false },
    );
    if (String(task.farm) !== farm.id)
      fail(409, "Activity changed. Refresh and retry.");
    res.status(201).json(task);
  });
  for (const method of ["patch", "delete"]) {
    app[method]("/farms/:id/activities/:task", async (req, res) => {
      const farm = await farmFor(req);
      const filter = {
        farm: farm.id,
        owner: req.user.id,
        _id: id.parse(req.params.task),
      };
      const record = await Activity.findOne(filter);
      if (!record) fail(404, "Activity not found.");
      filter.updatedAt = z.iso.datetime().parse(req.body?.updatedAt);
      const updated =
        method === "delete"
          ? await Activity.findOneAndDelete(filter)
          : await Activity.findOneAndUpdate(
              filter,
              {
                $set: {
                  ...taskFor(farm, {
                    ...record.toObject(),
                    cropId: record.cropId?.toString(),
                    date: record.date.toISOString(),
                    remindAt: record.remindAt?.toISOString(),
                    ...req.body,
                    clientId: record.clientId,
                  }),
                  reminded: false,
                },
              },
              { returnDocument: "after" },
            );
      if (!updated) fail(409, "Activity changed. Refresh and retry.");
      if (method === "delete") res.sendStatus(204);
      else res.json(updated);
    });
  }
  app.get("/farms/:id/analytics", async (req, res) => {
    const farm = await farmFor(req);
    const filter = { owner: farm.owner, farm: farm._id };
    const [diagnoses, activities] = await Promise.all([
      Scan.aggregate([
        { $match: { ...filter, status: "supported" } },
        {
          $group: {
            _id: {
              cropId: "$cropId",
              day: {
                $dateToString: { date: "$createdAt", format: "%Y-%m-%d" },
              },
              label: "$label",
            },
            count: { $sum: 1 },
          },
        },
        { $sort: { "_id.day": 1 } },
      ]),
      Activity.aggregate([
        { $match: filter },
        {
          $group: {
            _id: { cropId: "$cropId", kind: "$kind", completed: "$completed" },
            count: { $sum: 1 },
            kg: { $sum: "$kg" },
            area: { $sum: "$area" },
          },
        },
      ]),
    ]);
    res.json({ diagnoses, activities });
  });
  const upload = multer({
    storage: multer.memoryStorage(),
    limits: {
      files: 1,
      fileSize: Number(process.env.MAX_UPLOAD_SIZE_MB || 6) * 1024 * 1024,
      fields: 10,
      fieldSize: 2048,
    },
  });
  app.post("/scans", limit(15), upload.single("image"), async (req, res) => {
    const file = req.file;
    if (!matches(file)) fail(422, "Choose a JPEG, PNG or WebP image.");
    const owner = req.user.id;
    const data = scanInput.parse(req.body);
    if (data.parent) {
      const original = await Scan.findOne({
        _id: data.parent,
        owner,
        parent: null,
      });
      if (!original) fail(404, "Scan not found.");
      if (
        !original.label ||
        (original.status && original.status !== "supported")
      )
        fail(409, "A confirmed match is needed for comparisons.");
      data.farm = original.farm?.toString();
      data.cropId = original.cropId?.toString();
      if (original.declared) data.crop = original.declared;
    }
    const farm = data.farm
      ? await Farm.findOne({ _id: data.farm, owner })
      : null;
    if (data.farm && !farm) fail(404, "Farm not found.");
    checkCrop(farm, data.cropId);
    const declared = data.cropId ? farm.crops.id(data.cropId).name : data.crop;
    const { candidates, ...result } = await integrations.predict(
      file,
      declared,
    );
    const asset = await integrations.upload(
      file,
      data.parent ? "crop-progress" : "disease-diagnosis",
    );
    let scan;
    try {
      scan = await Scan.create({
        ...data,
        crop: undefined,
        declared,
        ...result,
        candidates:
          result.status === "uncertain_disease"
            ? candidates?.filter((c) => c.crop === result.crop)
            : undefined,
        ...asset,
        owner,
      });
    } catch (e) {
      if (asset?.photo) await integrations.remove(asset.photo);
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
  const ownedScan = async (req) => {
    const row = await Scan.findOne({
      _id: id.parse(req.params.scan),
      owner: req.user.id,
    });
    if (!row) fail(404, "Scan not found.");
    return row;
  };
  app.patch("/scans/:scan", async (req, res) => {
    const row = await ownedScan(req);
    row.set(
      observation.extend({ saved: z.boolean().optional() }).parse(req.body),
    );
    res.json(await row.save());
  });
  app.get("/scans/:scan/image", limit(90), async (req, res) => {
    const row = await ownedScan(req);
    if (!row.photo) fail(404, "Image unavailable.");
    const image = await integrations.image(
      row.photo,
      req.query.thumbnail === "1",
    );
    res.set("Cache-Control", "private, no-store").type("jpeg").send(image);
  });
  app.delete("/scans/:scan", async (req, res) => {
    const row = await ownedScan(req);
    await deleteScans(
      { owner: req.user.id, $or: [{ _id: row.id }, { parent: row.id }] },
      integrations,
    );
    res.sendStatus(204);
  });
}
