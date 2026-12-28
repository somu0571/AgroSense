import test, { before, after } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import { OAuth2Client } from "google-auth-library";
import jwt from "jsonwebtoken";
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
        weather: async (place, language) => ({
          place,
          language,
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
test("Google config exposes only the audience and rejects invalid or conflicting identities", async () => {
  const previous = process.env.GOOGLE_WEB_CLIENT_ID;
  try {
    const app = request(createApp());
    delete process.env.GOOGLE_WEB_CLIENT_ID;
    await app.get("/auth/config").expect(200, { googleWebClientId: null });
    await app.post("/auth/google").send({ idToken: "bad" }).expect(503);
    const audience = "test.apps.googleusercontent.com";
    process.env.GOOGLE_WEB_CLIENT_ID = audience;
    await app.get("/auth/config").expect(200, { googleWebClientId: audience });
    const attempt = (claims) =>
      request(createApp({ google: async () => claims }))
        .post("/auth/google")
        .send({ idToken: "stub" });
    const claims = {
      sub: "another",
      email: account.email,
      email_verified: true,
    };
    await attempt({ ...claims, email_verified: "false" }).expect(401);
    await attempt({ ...claims, sub: "" }).expect(401);
    await attempt(claims).expect(409);
    const again = await api
      .post("/auth/google")
      .send({ idToken: "stub" })
      .expect(200);
    const me = await bearer(api.get("/me"), other).expect(200);
    assert.equal(again.body.user._id, me.body._id);
    await bearer(api.post("/logout"), again.body.token).expect(204);
    await bearer(api.get("/me"), again.body.token).expect(401);
    assert.equal(await User.countDocuments(), 2);
  } finally {
    if (previous === undefined) delete process.env.GOOGLE_WEB_CLIENT_ID;
    else process.env.GOOGLE_WEB_CLIENT_ID = previous;
  }
});
test("Google verifier checks signature, audience, issuer and expiry with local test certificates", async (t) => {
  const previous = process.env.GOOGLE_WEB_CLIENT_ID;
  const audience = "test.apps.googleusercontent.com";
  const { privateKey, publicKey } = generateKeyPairSync("rsa", {
    modulusLength: 2048,
  });
  // Replace only the certificate download. The library still verifies the complete ID token.
  t.mock.method(
    OAuth2Client.prototype,
    "getFederatedSignonCertsAsync",
    async () => ({
      certs: { local: publicKey.export({ type: "spki", format: "pem" }) },
    }),
  );
  const app = request(createApp());
  const login = (options = {}) => {
    const idToken = jwt.sign(
      { sub: "second", email: "two@example.com", email_verified: true },
      privateKey,
      {
        algorithm: "RS256",
        keyid: "local",
        issuer: "accounts.google.com",
        audience,
        expiresIn: 600,
        ...options,
      },
    );
    return app.post("/auth/google").send({ idToken });
  };
  try {
    process.env.GOOGLE_WEB_CLIENT_ID = audience;
    await login().expect(200);
    await login({ audience: "other.apps.googleusercontent.com" }).expect(401);
    await login({ issuer: "example.org" }).expect(401);
    await login({ keyid: "unknown" }).expect(401);
    await login({ expiresIn: -900 }).expect(401);
    await app.post("/auth/google").send({ idToken: "malformed" }).expect(401);
  } finally {
    if (previous === undefined) delete process.env.GOOGLE_WEB_CLIENT_ID;
    else process.env.GOOGLE_WEB_CLIENT_ID = previous;
  }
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
  const local = await bearer(api.get(path + "/weather?language=Hindi")).expect(
    200,
  );
  assert.equal(local.body.place, "Delhi");
  assert.equal(local.body.language, "Hindi");
  await bearer(api.get(path + "/weather?language=invalid")).expect(400);
  await bearer(api.get(path + "/weather")).expect(200);
  assert.equal(await Notice.countDocuments({ kind: "weather" }), 1);
  assert.deepEqual((await bearer(api.get("/farms"), other)).body, []);
});
test("scans, assistant, preferences and pagination", async () => {
  await bearer(api.post("/scans")).expect(422);
  await bearer(api.post("/scans"))
    .attach("image", Buffer.from([255, 216, 255, 217]), "test.jpg")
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
test("calendar checks crop ownership and avoids lost updates", async () => {
  const f = (await bearer(api.get("/farms"))).body[0];
  const path = "/farms/" + farm;
  const cropId = f.crops[0]._id;
  const edited = (
    await bearer(api.put(path))
      .send({
        ...f,
        soil: "loam",
        acres: 3,
        crops: [
          { ...f.crops[0], area: 2, stage: "seedling", harvest: "2026-05-05" },
        ],
      })
      .expect(200)
  ).body;
  assert.equal(edited.crops[0]._id, cropId);
  const data = {
    text: "Weigh harvest",
    clientId: "harvest 1",
    kind: "harvest",
    cropId,
    date: "2026-05-05T04:30:00.000Z",
  };
  const route = path + "/activities";
  await bearer(api.post(route))
    .send({ ...data, cropId: "000000000000000000000000" })
    .expect(409);
  await bearer(api.post(route))
    .send({ ...data, kg: 10, area: 4, completed: true })
    .expect(400);
  const task = (await bearer(api.post(route)).send(data).expect(201)).body;
  const end = route + "/" + task._id;
  await bearer(api.patch(end), other).send(task).expect(404);
  const saved = (
    await bearer(api.patch(end))
      .send({ updatedAt: task.updatedAt, completed: true, kg: 35, area: 2 })
      .expect(200)
  ).body;
  assert.equal(saved.remindAt, null);
  await bearer(api.patch(end)).send(task).expect(409);
  await bearer(api.get(path + "/analytics"), other).expect(404);
  const summary = await bearer(api.get(path + "/analytics")).expect(200);
  assert.ok(summary.body.activities.some((a) => a.kg === 35 && a.area === 2));
  await bearer(api.delete(end))
    .send({ updatedAt: saved.updatedAt })
    .expect(204);
  await bearer(api.post(route))
    .send({
      ...data,
      kind: "irrigation",
      clientId: "water 1",
      completed: true,
      remindAt: data.date,
    })
    .expect(201);
  await reminders();
  assert.equal(await Notice.countDocuments({ kind: "reminder" }), 1);
});
test("authenticated media, linked follow-ups, notes and cascading delete", async () => {
  const uploaded = [],
    removed = [];
  const client = request(
    createApp({
      predict: async (_, crop) => ({
        label: "Potato___healthy",
        status: "supported",
        crop,
        confidence: 0.98,
        modelVersion: "test",
        policyVersion: 1,
      }),
      upload: async (file, folder) => {
        uploaded.push(folder);
        return { photo: folder, photoUrl: "https://example.org/" + folder };
      },
      image: async (photo, thumb) => Buffer.from(thumb ? "small" : "original"),
      remove: async (photo) => removed.push(photo),
    }),
  );
  const f = (await bearer(api.get("/farms"))).body[0];
  const photo = Buffer.from([255, 216, 255, 217]);
  const post = () => bearer(client.post("/scans"));
  await post()
    .attach("image", Buffer.from("not a jpeg"), "leaf.jpg")
    .expect(422);
  const first = (
    await post()
      .field("farm", farm)
      .field("cropId", f.crops[0]._id)
      .attach("image", photo, "leaf.jpg")
      .expect(201)
  ).body;
  assert.equal(first.crop, "Potato");
  assert.equal(first.modelVersion, "test");
  const route = "/scans/" + first._id;
  await bearer(client.get(route + "/image"), other).expect(404);
  await bearer(client.delete(route), other).expect(404);
  await bearer(client.patch(route), other)
    .send({ notes: "private" })
    .expect(404);
  await bearer(client.post("/scans"), other)
    .field("parent", first._id)
    .attach("image", photo, "after.jpg")
    .expect(404);
  const thumb = await bearer(client.get(route + "/image?thumbnail=1")).expect(
    200,
  );
  assert.equal(thumb.body.toString(), "small");
  const next = (
    await post()
      .field("parent", first._id)
      .attach("image", photo, "after.jpg")
      .expect(201)
  ).body;
  assert.equal(next.cropId, first.cropId);
  await bearer(client.patch("/scans/" + next._id))
    .send({
      observation: "same",
      notes: "checked",
      treatment: "record",
      treated: "2026-06-12",
    })
    .expect(200);
  assert.deepEqual(uploaded, ["disease-diagnosis", "crop-progress"]);
  const stats = await bearer(
    client.get("/farms/" + farm + "/analytics"),
  ).expect(200);
  assert.equal(stats.body.diagnoses[0].count, 2);
  await bearer(client.delete(route)).expect(204);
  assert.deepEqual(removed.sort(), uploaded.sort());
  assert.equal(await Scan.countDocuments({ parent: first._id }), 0);
});
test("official market data parsing, dates, stale fallback and favorites", async () => {
  let count = 0;
  const client = request(
    createApp({
      marketPrices: async () => {
        if (++count > 2) throw Error();
        return [
          {
            commodity: "Tomato",
            state: "West Bengal",
            district: "Hooghly",
            market: "Test",
            arrival_date: "0" + count + "/05/2026",
            min_price: "10",
            max_price: "20",
            modal_price: "15",
          },
          { commodity: "Tomato", arrival_date: "30/02/2026" },
        ];
      },
    }),
  );
  const path = "/markets?commodity=Tomato";
  await client.get(path).expect(401);
  await bearer(client.get("/markets")).expect(400);
  const result = await bearer(client.get(path)).expect(200);
  assert.equal(result.body.prices[0].modal, 15);
  assert.equal(result.body.prices.length, 1);
  const second = await bearer(client.get(path)).expect(200);
  assert.equal(second.body.prices[0].trend.length, 2);
  const cache = await bearer(client.get(path)).expect(200);
  assert.equal(cache.body.cached, true);
  assert.equal(cache.body.prices[0].day, "2026-05-02");
  await bearer(client.get("/markets?commodity=Rice")).expect(503);
  await bearer(client.patch("/me"))
    .send({ favorites: ["Test"] })
    .expect(200);
  assert.deepEqual((await bearer(client.get("/me"))).body.favorites, ["Test"]);
  assert.deepEqual((await bearer(client.get("/me"), other)).body.favorites, []);
});
test("map setup fails closed and only publishes a platform-specific client key", async () => {
  const env = process.env;
  const previous = { ...env };
  try {
    env.MAPTILER_API_KEY = "test-android";
    env.MAPTILER_WEB_KEY = "test-web";
    env.MAPTILER_KEY_RESTRICTED = "false";
    await bearer(api.get("/map-config")).expect(503);
    env.MAPTILER_KEY_RESTRICTED = "true";
    const web = await bearer(api.get("/map-config?platform=web")).expect(200);
    assert.equal(web.body.key, "test-web");
    assert.deepEqual(Object.keys(web.body).sort(), [
      "geocoding",
      "key",
      "style",
    ]);
    assert.equal(
      (await bearer(api.get("/map-config?platform=android"))).body.key,
      "test-android",
    );
  } finally {
    for (const k of [
      "MAPTILER_KEY_RESTRICTED",
      "MAPTILER_API_KEY",
      "MAPTILER_WEB_KEY",
    ])
      if (previous[k] == null) delete env[k];
      else env[k] = previous[k];
  }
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
