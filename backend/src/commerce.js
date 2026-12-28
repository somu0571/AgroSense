import { createHash } from "node:crypto";
import mongoose from "mongoose";
import multer from "multer";
import { z } from "zod";
import { Farm, User } from "./db.js";
import { fail, id, limit, str } from "./common.js";
import { matches } from "./records.js";

const categories = z.enum([
  "Vegetables",
  "Fruits",
  "Grains and cereals",
  "Seeds",
  "Fertilizers",
  "Pesticides",
  "Farming equipment",
  "Irrigation systems",
  "Organic products",
  "Tools and machinery",
  "Plant protection",
  "Other agricultural products",
]);
const money = z.number().positive().max(1e9).multipleOf(0.01);
const listing = z
  .object({
    name: str(120),
    category: categories,
    description: str(1800),
    price: money,
    quantity: z.number().positive().max(1e9),
    unit: z
      .enum(["kg", "g", "tonne", "litre", "piece", "pack", "bag"])
      .default("piece"),
    original: money.nullable().default(null),
    brand: z.string().trim().max(80).default(""),
    condition: z.enum(["New", "Used"]),
    seller: str(100),
    contact: z
      .string()
      .trim()
      .regex(/^\+?[0-9]{7,15}$/),
    location: str(180),
    available: z.boolean(),
    crops: z.array(str()).max(30).default([]),
    specifications: z.string().trim().max(800).default(""),
    delivery: z.string().trim().max(300).default(""),
    point: z
      .tuple([z.number().min(-180).max(180), z.number().min(-90).max(90)])
      .nullable()
      .optional(),
  })
  .strict()
  .refine((v) => !v.original || v.original > v.price, { path: ["original"] });
const ref = mongoose.Schema.Types.ObjectId;
const productSchema = new mongoose.Schema(
  {
    owner: { type: ref, required: true },
    clientId: String,
    requestHash: String,
    name: String,
    category: String,
    description: String,
    price: Number,
    quantity: { type: Number, required: true, default: 1 },
    unit: { type: String, default: "piece" },
    original: Number,
    brand: String,
    condition: String,
    seller: String,
    contact: String,
    location: String,
    available: Boolean,
    crops: [String],
    specifications: String,
    delivery: String,
    point: { type: [Number], default: undefined },
    photos: [String],
    photoUrls: [String],
    discount: Number,
    rating: Number,
    reviews: { type: Number, default: 0 },
    featured: { type: Boolean, default: false },
    views: { type: Number, default: 0 },
  },
  { timestamps: true },
);
for (const field of [
  "owner",
  "category",
  "price",
  "rating",
  "views",
  "discount",
  "featured",
])
  productSchema.index({ [field]: -1, _id: -1 });
productSchema.index({ point: "2dsphere" });
productSchema.index(
  { owner: 1, clientId: 1 },
  { unique: true, partialFilterExpression: { clientId: { $type: "string" } } },
);
const Product = mongoose.model("Product", productSchema);
const Review = mongoose.model(
  "Review",
  new mongoose.Schema(
    {
      owner: ref,
      product: ref,
      rating: Number,
      comment: String,
    },
    { timestamps: true },
  )
    .index({ product: 1, owner: 1 }, { unique: true })
    .index({ owner: 1 }),
);
const uploadLimit = Number(process.env.MAX_UPLOAD_SIZE_MB || 6);
const multipart = (files) =>
  multer({
    storage: multer.memoryStorage(),
    limits: {
      files,
      fields: 1,
      fieldSize: 24000,
      fileSize: uploadLimit * 1024 * 1024,
    },
  });
const upload = multipart(1).single("image");
const productImages = multipart(5).array("image", 5);
const publicItem = (
  { photos, photoUrls, clientId, requestHash, owner, __v, ...v },
  user,
) => ({
  ...v,
  sellerId: owner,
  mine: String(owner) === user.id,
  images: photos.length,
});
const literal = (value) =>
  new RegExp(value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
const pagination = {
  page: z.coerce.number().int().min(1).max(10000).default(1),
  size: z.coerce.number().int().min(1).max(40).default(16),
};
const query = z
  .object({
    ...pagination,
    q: str(100).optional(),
    location: str(140).optional(),
    category: categories.optional(),
    min: z.coerce.number().nonnegative().optional(),
    max: z.coerce.number().nonnegative().optional(),
    rating: z.coerce.number().min(0).max(5).optional(),
    available: z.enum(["true", "false"]).optional(),
    condition: z.enum(["New", "Used"]).optional(),
    sellerId: id.optional(),
    exclude: id.optional(),
    section: z
      .enum([
        "all",
        "featured",
        "popular",
        "recommended",
        "new",
        "deals",
        "near",
        "wishlist",
        "cart",
        "mine",
      ])
      .default("all"),
    sort: z.enum(["new", "low", "high", "popular", "rating"]).optional(),
    lat: z.coerce.number().min(-90).max(90).optional(),
    lon: z.coerce.number().min(-180).max(180).optional(),
  })
  .refine(
    (v) =>
      (v.lat == null) === (v.lon == null) &&
      (v.min ?? 0) <= (v.max ?? Infinity),
  );

async function scores(product) {
  const [values] = await Review.aggregate([
    { $match: { product } },
    {
      $group: { _id: null, rating: { $avg: "$rating" }, reviews: { $sum: 1 } },
    },
  ]);
  await Product.updateOne(
    { _id: product },
    { $set: { reviews: values?.reviews ?? 0, rating: values?.rating ?? null } },
  );
}
async function removeProduct(item, integrations) {
  for (const photo of item.photos) await integrations.remove(photo);
  await Review.deleteMany({ product: item._id });
  await User.updateMany(
    { $or: [{ wishlist: item.id }, { cart: item.id }] },
    { $pull: { wishlist: item.id, cart: item.id } },
  );
  await item.deleteOne();
}
export async function eraseShop(user, integrations) {
  if (user.avatar) await integrations.remove(user.avatar);
  for await (const p of Product.find({ owner: user.id }).cursor())
    await removeProduct(p, integrations);
  const ids = await Review.distinct("product", { owner: user.id });
  await Review.deleteMany({ owner: user.id });
  for (const product of ids) await scores(product);
}
function validateInput(body) {
  const parsed = listing.safeParse(body);
  if (!parsed.success) {
    const field = parsed.error.issues[0].path[0];
    if (field === "original")
      fail(400, "Original price must exceed the sale price.");
    if (field === "price")
      fail(400, "Enter a positive price with up to two decimal places.");
    if (field === "quantity") fail(400, "Enter a positive quantity.");
    fail(
      400,
      field
        ? "Check the listing field " + field + "."
        : "Invalid listing fields.",
    );
  }
  const fields = parsed.data;
  return {
    ...fields,
    discount: fields.original
      ? Math.round((1 - fields.price / fields.original) * 100)
      : 0,
  };
}
export function commerce(app, integrations) {
  async function store(file, folder) {
    if (!matches(file)) fail(422, "Choose a JPEG, PNG or WebP image.");
    let asset;
    try {
      asset = await integrations.upload(file, folder);
    } catch {
      fail(503, "Image upload failed. Please try again.");
    }
    if (!asset?.photo) fail(503, "Image storage unavailable.");
    return asset;
  }
  async function discard(assets) {
    const results = await Promise.allSettled(
      assets.map(async ({ photo }) => integrations.remove(photo)),
    );
    if (results.some((r) => r.status === "rejected"))
      console.warn("Could not remove an unpublished product photo.");
  }
  async function image(res, photo, small) {
    if (!photo) fail(404, "Image unavailable.");
    res
      .set("Cache-Control", "private, no-store")
      .type("jpeg")
      .send(await integrations.image(photo, small));
  }
  app.post("/me/image", limit(10), upload, async (req, res) => {
    const { photo } = await store(req.file, "profiles");
    let prior;
    try {
      prior = await User.findByIdAndUpdate(
        req.user.id,
        { $set: { avatar: photo } },
        { returnDocument: "before" },
      );
    } catch (e) {
      await integrations.remove(photo);
      throw e;
    }
    if (prior?.avatar) await integrations.remove(prior.avatar);
    res.sendStatus(204);
  });
  app.get("/me/image", async (req, res) => image(res, req.user.avatar, true));
  app.get("/products", limit(100), async (req, res) => {
    const v = query.parse(req.query),
      filter = {};
    if (v.q)
      filter.$or = ["name", "brand", "category", "seller", "crops"].map(
        (k) => ({ [k]: literal(v.q) }),
      );
    if (v.category) filter.category = v.category;
    if (v.condition) filter.condition = v.condition;
    if (v.location) filter.location = literal(v.location);
    if (v.min != null || v.max != null)
      filter.price = { $gte: v.min ?? 0, $lte: v.max ?? 1e9 };
    if (v.rating) filter.rating = { $gte: v.rating };
    if (v.available) filter.available = v.available === "true";
    if (v.sellerId) filter.owner = v.sellerId;
    if (v.exclude) filter._id = { $ne: v.exclude };
    const section = v.section;
    if (section === "mine") filter.owner = req.user.id;
    if (["cart", "wishlist"].includes(section))
      filter._id = { $in: req.user[section] };
    if (section === "deals") filter.discount = { $gt: 0 };
    if (section === "recommended") {
      const prefs = req.user.preferredCrops.length
        ? req.user.preferredCrops
        : (await Farm.distinct("crops.name", { owner: req.user.id })).slice(
            0,
            100,
          );
      if (prefs.length) filter.crops = { $in: prefs.map(literal) };
      else if (req.user.region && !filter.location)
        filter.location = literal(req.user.region);
    }
    if (section === "near" && v.lat == null && !v.location) {
      if (!req.user.region) return res.json({ items: [], more: false });
      filter.location = literal(req.user.region);
    }
    const order = {
      low: { price: 1 },
      high: { price: -1 },
      popular: { views: -1 },
      rating: { rating: -1, reviews: -1 },
      new: {},
      deals: { discount: -1 },
      featured: { featured: -1, available: -1, rating: -1 },
    };
    const sort = { ...order[v.sort ?? section], _id: -1 };
    let rows;
    if (v.lat != null) {
      const pipeline = [
        {
          $geoNear: {
            near: { type: "Point", coordinates: [v.lon, v.lat] },
            distanceField: "meters",
            maxDistance: 100000,
            spherical: true,
            query: filter,
          },
        },
      ];
      if (v.sort) pipeline.push({ $sort: sort });
      rows = await Product.aggregate([
        ...pipeline,
        { $skip: (v.page - 1) * v.size },
        { $limit: v.size + 1 },
      ]);
    } else
      rows = await Product.find(filter)
        .sort(sort)
        .skip((v.page - 1) * v.size)
        .limit(v.size + 1)
        .lean();
    res.json({
      items: rows.slice(0, v.size).map((r) => publicItem(r, req.user)),
      more: rows.length > v.size,
    });
  });
  app.post(
    "/products",
    limit(12),
    (req, res, next) => {
      if (!req.is("multipart/form-data"))
        fail(400, "Send a multipart listing with photos.");
      productImages(req, res, (error) => {
        if (!error) return next();
        const large = error.code === "LIMIT_FILE_SIZE";
        res.status(large ? 413 : 400).json({
          error: large
            ? `Each product photo must be at most ${uploadLimit} MB.`
            : "Send one listing and up to five photos in the image field.",
        });
      });
    },
    async (req, res) => {
      let input;
      try {
        input = JSON.parse(req.body.listing);
      } catch {
        fail(400, "Invalid listing.");
      }
      if (!input || typeof input !== "object" || Array.isArray(input))
        fail(400, "Invalid listing.");
      const clientId = z
        .string()
        .regex(/^[a-zA-Z0-9_-]{12,80}$/)
        .optional()
        .parse(input.clientId);
      delete input.clientId;
      const data = validateInput(input);
      if (!req.files.length) fail(422, "Add a product photograph.");
      if (!req.files.every(matches))
        fail(422, "Choose a JPEG, PNG or WebP image.");
      const owner = req.user.id;
      // The same submission can be retried after a lost response. Scope it to
      // the authenticated seller and reject reuse with different content.
      const requestHash =
        clientId &&
        createHash("sha256")
          .update(
            JSON.stringify([
              data,
              req.files.map(({ buffer }) =>
                createHash("sha256").update(buffer).digest("hex"),
              ),
            ]),
          )
          .digest("hex");
      const replay = async () => {
        const prior = await Product.findOne({ owner, clientId }).lean();
        if (!prior) return false;
        if (prior.requestHash !== requestHash)
          fail(
            409,
            "This submission was already published with different details.",
          );
        res.json(publicItem(prior, req.user));
        return true;
      };
      if (clientId && (await replay())) return;
      const assets = [];
      let row;
      try {
        for (const file of req.files)
          assets.push(await store(file, "products"));
        row = await Product.create({
          ...data,
          owner,
          clientId,
          requestHash,
          photos: assets.map((asset) => asset.photo),
          photoUrls: assets.map((asset) => asset.photoUrl),
        });
      } catch (e) {
        await discard(assets);
        if (clientId && e.code === 11000 && (await replay())) return;
        throw e;
      }
      res.status(201).json(publicItem(row.toObject(), req.user));
    },
  );
  const product = async (req, own = false) => {
    const row = await Product.findOne({
      _id: id.parse(req.params.id),
      ...(own ? { owner: req.user.id } : {}),
    });
    if (!row) fail(404, "Listing unavailable.");
    return row;
  };
  app.put("/products/:id", async (req, res) => {
    const row = await product(req, true);
    const input = validateInput({
      quantity: row.quantity,
      unit: row.unit,
      ...req.body,
    });
    row.set({ ...input, point: input.point ?? undefined });
    await row.save();
    res.json(publicItem(row.toObject(), req.user));
  });
  app.delete("/products/:id", async (req, res) => {
    await removeProduct(await product(req, true), integrations);
    res.sendStatus(204);
  });
  app.post("/products/:id/images", limit(20), upload, async (req, res) => {
    const row = await product(req, true);
    if (row.photos.length >= 5) fail(409, "Up to five photos per listing.");
    const asset = await store(req.file, "products");
    try {
      const result = await Product.updateOne(
        { _id: row.id, owner: req.user.id, "photos.4": { $exists: false } },
        { $push: { photos: asset.photo, photoUrls: asset.photoUrl } },
      );
      if (!result.modifiedCount) fail(409, "Up to five photos per listing.");
    } catch (error) {
      await discard([asset]);
      throw error;
    }
    res.sendStatus(204);
  });
  app.get("/products/:id/images/:index", async (req, res) => {
    const row = await product(req);
    await image(
      res,
      row.photos[z.coerce.number().int().min(0).max(4).parse(req.params.index)],
      req.query.thumbnail === "1",
    );
  });
  app.get("/products/:id", limit(90), async (req, res) => {
    const row = await product(req);
    if (String(row.owner) !== req.user.id)
      await Product.updateOne({ _id: row.id }, { $inc: { views: 1 } });
    const [seller] = await Product.aggregate([
      { $match: { owner: row.owner } },
      {
        $group: {
          _id: null,
          total: { $sum: "$reviews" },
          sum: { $sum: { $multiply: ["$reviews", "$rating"] } },
        },
      },
    ]);
    res.json({
      ...publicItem(row.toObject(), req.user),
      sellerRating: seller?.total ? seller.sum / seller.total : null,
    });
  });
  app.get("/products/:id/reviews", async (req, res) => {
    const { page, size } = z.object(pagination).parse(req.query);
    res.json(
      await Review.find({ product: id.parse(req.params.id) })
        .sort({ _id: -1 })
        .skip((page - 1) * size)
        .limit(size)
        .select("rating comment createdAt"),
    );
  });
  app.put("/products/:id/reviews", limit(20), async (req, res) => {
    const row = await product(req);
    if (String(row.owner) === req.user.id)
      fail(403, "You cannot review your listing.");
    const data = z
      .object({ rating: z.number().int().min(1).max(5), comment: str(500) })
      .parse(req.body);
    await Review.updateOne(
      { product: row.id, owner: req.user.id },
      { $set: data },
      { upsert: true },
    );
    await scores(row._id);
    res.sendStatus(204);
  });
  app.put("/products/:id/:list", async (req, res) => {
    const key = z.enum(["wishlist", "cart"]).parse(req.params.list);
    const enabled = z.boolean().parse(req.body?.enabled);
    const row = await product(req);
    if (enabled && key === "cart" && !row.available)
      fail(409, "Currently unavailable.");
    await User.updateOne(
      { _id: req.user.id },
      { [enabled ? "$addToSet" : "$pull"]: { [key]: row.id } },
    );
    res.sendStatus(204);
  });
}
