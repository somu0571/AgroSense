import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { MongoMemoryServer } from "mongodb-memory-server-core";
import mongoose from "mongoose";
import request from "supertest";
import { createApp } from "../src/app.js";
import { Session } from "../src/db.js";

test("multipart validation, rollback, seller-scoped retries and persistence", async (t) => {
  const server = await MongoMemoryServer.create({
    binary: { version: "7.0.24" },
  });
  t.after(async () => {
    await mongoose.disconnect();
    await server.stop();
  });
  process.env.JWT_SECRET = "temporary-database-session-secret";
  await mongoose.connect(server.getUri());
  const products = mongoose.model("Product");
  await products.init();
  const png = await readFile("../mobile/web/icons/Icon-512.png");
  const listing = {
    name: "Tomatoes",
    category: "Vegetables",
    price: 42.5,
    quantity: 25,
    unit: "kg",
    available: true,
    description: "Local harvest",
    seller: "Grower",
    contact: "1234567890",
    condition: "New",
    location: "Kolkata",
    clientId: "submission_12345",
  };
  const assets = new Set();
  let uploads = 0,
    failOn = 0;
  const api = request(
    createApp({
      async upload(file, folder) {
        assert.equal(folder, "products");
        assert.deepEqual(file.buffer, png);
        if (++uploads === failOn) throw Error("Private provider message");
        const photo = "products/" + uploads;
        assets.add(photo);
        return { photo, photoUrl: "https://example.org/" + photo };
      },
      async remove(photo) {
        assets.delete(photo);
      },
    }),
  );
  const signup = async (name) => {
    const result = await api
      .post("/auth/signup")
      .send({ email: name + "@example.org", password: "test-only-password" })
      .expect(201);
    return "Bearer " + result.body.token;
  };
  const seller = await signup("seller"),
    buyer = await signup("buyer");
  const post = (fields = {}, token = seller) =>
    api
      .post("/products")
      .set("Authorization", token)
      .field("listing", JSON.stringify({ ...listing, ...fields }));
  const send = (fields = {}, token = seller) =>
    post(fields, token).attach("image", png, "photo.png");
  await api.post("/products").expect(401);
  await send({ name: "" }).expect(400);
  await send({ quantity: undefined }).expect(400);
  await send({ price: -1 }).expect(400);
  await send({ price: 0.123 }).expect(400);
  await send({ owner: new mongoose.Types.ObjectId() }).expect(400);
  await post().expect(422);
  await post().attach("image", png, "wrong.jpg").expect(422);
  await post()
    .attach("image", Buffer.alloc(6 * 1024 * 1024 + 1), "big.png")
    .expect(413);
  assert.equal(uploads, 0);
  failOn = 2;
  const failed = await send().attach("image", png, "second.png").expect(503);
  assert.doesNotMatch(failed.body.error, /Private/);
  assert.equal(assets.size, 0);
  assert.equal(await products.countDocuments(), 0);

  const publish = () => send().attach("image", png, "second.png");
  const results = await Promise.all([publish(), publish()]);
  assert.deepEqual(results.map((r) => r.status).sort(), [200, 201]);
  const item = results[0].body;
  assert.equal(item._id, results[1].body._id);
  assert.equal(item.images, 2);
  assert.equal(item.mine, true);
  assert.equal(item.photoUrls, undefined);
  assert.equal(item.requestHash, undefined);
  assert.equal(assets.size, 2);
  await send({ price: 35 }).expect(409);

  await mongoose.disconnect();
  await mongoose.connect(server.getUri());
  const stored = await products.findById(item._id).lean();
  assert.equal(stored.quantity, 25);
  assert.equal(stored.photoUrls.length, 2);
  assert.equal(await products.countDocuments(), 1);
  const path = "/products/" + item._id;
  const get = async (path, token) =>
    (await api.get(path).set("Authorization", token).expect(200)).body;
  assert.equal((await get(path, buyer)).mine, false);
  for (const query of [
    "section=new",
    "section=mine",
    "category=Vegetables&q=tomato",
    "sellerId=" + item.sellerId,
  ])
    assert.equal(
      (await get("/products?" + query, seller)).items[0]._id,
      item._id,
    );
  assert.deepEqual((await get("/products?section=mine", buyer)).items, []);
  await api.delete(path).set("Authorization", buyer).expect(404);
  await api
    .post(path + "/images")
    .set("Authorization", buyer)
    .attach("image", png, "photo.png")
    .expect(404);
  await api.delete(path).set("Authorization", seller).expect(204);
  assert.equal(assets.size, 0);
  await Session.updateMany({}, { expires: new Date(0) });
  await send().expect(401);
});
