import { test } from "node:test";
import assert from "node:assert/strict";
import { MongoMemoryServer } from "mongodb-memory-server-core";
import mongoose from "mongoose";
import request from "supertest";
import { createApp } from "../src/app.js";

test("seller, buyer, places, saved uncertain scans and chat boundaries", async (t) => {
  const server = await MongoMemoryServer.create({
    binary: { version: "7.0.24" },
  });
  t.after(async () => {
    await mongoose.disconnect();
    await server.stop();
  });
  await mongoose.connect(server.getUri());
  await Promise.all(Object.values(mongoose.models).map((m) => m.init()));
  process.env.JWT_SECRET = "session-for-temporary-test-database";
  const uploads = new Set();
  const api = request(
    createApp({
      upload: async (_, folder) => {
        const photo = folder + "-" + uploads.size;
        uploads.add(photo);
        return { photo, photoUrl: "https://example.org/" + photo };
      },
      image: async (photo) => Buffer.from(photo),
      remove: async (key) => uploads.delete(key),
      answer: async (_user, question, _language, thread) => thread + question,
      predict: async () => ({
        status: "uncertain_disease",
        label: null,
        confidence: null,
        crop: "Tomato",
        reason: "ambiguous",
        candidates: [
          { label: "Tomato_healthy", crop: "Tomato", confidence: 0.3 },
        ],
        qualityHints: ["background"],
      }),
    }),
  );
  async function auth(name) {
    const response = await api
      .post("/auth/signup")
      .send({ name, email: name + "@example.org", password: "test-password" })
      .expect(201);
    assert.equal(response.body.user.name, name);
    return (req) => req.set("Authorization", "Bearer " + response.body.token);
  }
  const sell = await auth("seller"),
    buy = await auth("buyer");
  const image = Buffer.from([255, 216, 255, 217]);
  await buy(api.patch("/me"))
    .send({
      role: "Farmer",
      preferredCrops: ["Tomato"],
      region: "Test town",
      interests: ["Irrigation"],
      places: [{ point: "20, 80", name: "Test" }],
    })
    .expect(200);
  await buy(api.patch("/me"))
    .send({ places: [{ point: "99, 210", name: "Test" }] })
    .expect(400);
  await buy(api.post("/me/image"))
    .attach("image", image, "photo.jpg")
    .expect(204);
  await buy(api.get("/me/image")).expect(200);
  await sell(api.get("/me/image")).expect(404);
  const data = {
    name: "Test packet",
    category: "Seeds",
    price: 50,
    quantity: 2,
    original: 80,
    condition: "New",
    available: true,
    seller: "Example",
    contact: "1234567890",
    location: "Test town",
    point: [80, 20],
    brand: "TestBrand",
    crops: ["Tomato"],
    description: "Test only",
  };
  const add = (fields) =>
    sell(api.post("/products"))
      .field("listing", JSON.stringify(fields))
      .attach("image", image, "sample.jpg");
  await add({ ...data, price: -3 }).expect(400);
  const p = (await add(data).expect(201)).body;
  const path = "/products/" + p._id;
  await add({ ...data, name: "Second", price: 34, crops: ["Wheat"] }).expect(
    201,
  );
  assert.equal(p.photos, undefined);
  await buy(api.put(path)).send(data).expect(404);
  await buy(api.delete(path)).expect(404);
  await sell(api.post(path + "/images"))
    .attach("image", image, "other.jpg")
    .expect(204);
  await buy(api.get(path + "/images/1")).expect(200);
  const list = async (query) =>
    (await buy(api.get("/products" + query)).expect(200)).body.items;
  assert.equal((await list("")).length, 2);
  assert.equal(
    (await list("?q=testbrand&category=Seeds&condition=New&sort=low&size=1"))[0]
      .price,
    34,
  );
  assert.equal(
    (await list("?min=45&available=true&location=town&section=deals")).length,
    1,
  );
  assert.equal((await list("?section=recommended"))[0]._id, p._id);
  assert.equal((await list("?section=near&lat=20&lon=80")).length, 2);
  assert.equal((await list("?section=near&lat=50&lon=80")).length, 0);
  for (const key of ["cart", "wishlist"]) {
    await buy(api.put(path + "/" + key))
      .send({ enabled: true })
      .expect(204);
    assert.equal((await list("?section=" + key)).length, 1);
    assert.equal(
      (await sell(api.get("/products?section=" + key))).body.items.length,
      0,
    );
  }
  const review = { rating: 4, comment: "Test review" };
  await sell(api.put(path + "/reviews"))
    .send(review)
    .expect(403);
  await buy(api.put(path + "/reviews"))
    .send(review)
    .expect(204);
  assert.equal((await list("?rating=4&sort=rating"))[0].rating, 4);
  assert.equal((await buy(api.get(path))).body.sellerRating, 4);
  await sell(api.put(path))
    .send({ ...data, available: false })
    .expect(200);
  await buy(api.put(path + "/cart"))
    .send({ enabled: true })
    .expect(409);
  await sell(api.delete(path)).expect(204);
  assert.equal((await list("?section=wishlist")).length, 0);
  const row = (
    await buy(api.post("/scans"))
      .field("crop", "Tomato")
      .attach("image", image, "leaf.jpg")
      .expect(201)
  ).body;
  assert.equal(row.candidates.length, 1);
  assert.equal(row.label, null);
  await buy(api.patch("/scans/" + row._id))
    .send({ saved: true })
    .expect(200);
  const saved = (await buy(api.get("/scans"))).body[0];
  assert.equal(saved.saved, true);
  assert.equal(saved.candidates[0].confidence, 0.3);
  await buy(api.post("/scans"))
    .field("parent", row._id)
    .attach("image", image, "leaf.jpg")
    .expect(409);
  const thread = "sample_thread_1";
  await buy(api.post("/chat")).send({ thread, question: "Soil?" }).expect(201);
  await buy(api.post("/chat")).send({ question: "Legacy?" }).expect(201);
  await sell(api.delete("/chat/" + thread)).expect(204);
  assert.equal((await buy(api.get("/chat?thread=" + thread))).body.length, 1);
  await buy(api.delete("/chat/" + thread)).expect(204);
  assert.equal((await buy(api.get("/chat"))).body.length, 1);
  await sell(api.delete("/me")).expect(204);
  await buy(api.delete("/me")).expect(204);
  assert.equal(uploads.size, 0);
});
