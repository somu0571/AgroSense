import test, { before, after } from "node:test";
import assert from "node:assert/strict";
import bcrypt from "bcryptjs";
import request from "supertest";
import mongoose from "mongoose";
import { MongoMemoryServer } from "mongodb-memory-server-core";
import { createApp } from "../src/app.js";
import { User, Activity, Notice, Farm, Scan } from "../src/db.js";
import { reminders } from "../src/services.js";

let server, api, token, other, code, farm;
const account = { email: "demo@example.com", password: "green-hills-1974" };
const webOrigin = "http://localhost:56136";
const bearer = (request, t = token) =>
  request.set("Authorization", "Bearer " + t);
before(async () => {
  process.env.JWT_SECRET = "test-only-secret-never-use-this-value";
  server = await MongoMemoryServer.create({
    binary: { version: process.env.MONGOMS_VERSION || "7.0.24" },
  });
  await mongoose.connect(server.getUri());
  await Promise.all(Object.values(mongoose.models).map((m) => m.init()));
  api = request
    .agent(
      createApp({
        mail: async (_, value) => {
          code = value;
        },
        google: async () => ({
          email_verified: true,
          email: "two@example.com",
          sub: "second",
        }),
        weather: async () => ({
          days: [{ date: "2026-01-01" }],
          alerts: ["Test alert"],
        }),
        answer: async (user, q) => user.language + " " + q,
        predict: async () => ({ label: "Tomato_healthy", confidence: 0.5 }),
        upload: async () => undefined,
      }),
    )
    .set("Origin", webOrigin)
    .use((req) => req.expect("Access-Control-Allow-Origin", webOrigin));
});
after(async () => {
  await mongoose.disconnect();
  await server?.stop();
});

test("signup, validation, verified Google identity and login", async () => {
  await api.get("/me").expect(401);
  await api.post("/auth/signup").type("json").send("{").expect(400);
  await api
    .post("/auth/signup")
    .send({ ...account, password: "tiny" })
    .expect(400);
  const result = await api.post("/auth/signup").send(account).expect(201);
  assert.equal(result.body.user.password, undefined);
  const saved = await User.findOne({ email: account.email });
  assert.equal(await bcrypt.compare(account.password, saved.password), true);
  await api
    .post("/auth/signup")
    .send({ ...account, email: account.email.toUpperCase() })
    .expect(409);
  assert.equal(await User.countDocuments(), 1);
  await api
    .post("/auth/login")
    .send({ ...account, password: "wrong-password" })
    .expect(401);
  token = (await api.post("/auth/login").send(account).expect(200)).body.token;
  other = (await api.post("/auth/google").send({ idToken: "stub" }).expect(201))
    .body.token;
  await bearer(api.patch("/me"))
    .send({ language: "Bengali", name: "Ava", onboarded: true })
    .expect(200);
  await bearer(api.patch("/me")).send({ password: "invalid" }).expect(400);
});
test("farm ownership, crops, idempotent journaling and reminders", async () => {
  farm = (
    await bearer(api.post("/farms"))
      .send({ name: "East field", location: "Delhi" })
      .expect(201)
  ).body._id;
  const path = "/farms/" + farm;
  await bearer(api.put(path), other).send({ name: "Invalid" }).expect(404);
  await bearer(api.post(path + "/crops"))
    .send({ name: "Potato", planted: "2026-01-01" })
    .expect(201);
  const iso = new Date(Date.now() - 1000).toISOString();
  for (let i = 0; i < 2; i++)
    await bearer(api.post(path + "/activities"))
      .send({ clientId: "once", text: "Water", date: iso, remindAt: iso })
      .expect(201);
  assert.equal(await Activity.countDocuments(), 1);
  await reminders();
  await reminders();
  assert.equal(await Notice.countDocuments({ kind: "reminder" }), 1);
  await bearer(api.get(path + "/weather")).expect(200);
  await bearer(api.get(path + "/weather")).expect(200);
  assert.equal(await Notice.countDocuments({ kind: "weather" }), 1);
  assert.deepEqual((await bearer(api.get("/farms"), other)).body, []);
});
test("scans, assistant, preferences and pagination", async () => {
  await bearer(api.post("/scans")).expect(422);
  await bearer(api.post("/scans"))
    .attach("image", Buffer.from("jpeg"), "test.jpg")
    .expect(201);
  assert.equal(
    (await bearer(api.get("/scans?size=1")).expect(200)).body[0].label,
    "Tomato_healthy",
  );
  assert.deepEqual((await bearer(api.get("/scans"), other)).body, []);
  await bearer(api.get("/scans?page=0")).expect(400);
  const turn = await bearer(api.post("/chat"))
    .send({ question: "Soil?" })
    .expect(201);
  assert.equal(turn.body.answer, "Bengali Soil?");
  await bearer(api.patch("/notifications/read")).expect(204);
  assert.ok(
    (await bearer(api.get("/notifications"))).body.every((n) => n.read),
  );
  await bearer(api.patch("/me")).send({ notifications: false }).expect(200);
});
test("reset code single use, revoked sessions, logout and cascading deletion", async () => {
  await api.post("/auth/forgot").send({ email: account.email }).expect(200);
  const input = { ...account, code, password: "other-password" };
  await api.post("/auth/reset").send(input).expect(200);
  await api.post("/auth/reset").send(input).expect(400);
  await bearer(api.get("/me")).expect(401);
  token = (await api.post("/auth/login").send(input).expect(200)).body.token;
  await bearer(api.post("/logout"), other).expect(204);
  await bearer(api.get("/me"), other).expect(401);
  await bearer(api.delete("/me")).expect(204);
  assert.equal(await Farm.countDocuments(), 0);
  assert.equal(await Activity.countDocuments(), 0);
  assert.equal(await Scan.countDocuments(), 0);
  assert.equal(await User.countDocuments(), 1);
});
