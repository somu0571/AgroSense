import { test } from "node:test";
import assert from "node:assert/strict";
import mongoose from "mongoose";
import request from "supertest";
import { MongoMemoryServer } from "mongodb-memory-server-core";
import { createApp } from "../src/app.js";
import { weather } from "../src/providers.js";

// Explicit opt-in only. Use a temporary database and synthetic questions.
test(
  "live Gemini key, Hindi follow-up, saved history and rejected key",
  { skip: !process.env.TEST_GEMINI },
  async (t) => {
    const server = await MongoMemoryServer.create({
      binary: { version: "7.0.24" },
    });
    t.after(async () => {
      await mongoose.disconnect();
      await server.stop();
    });
    await mongoose.connect(server.getUri());
    process.env.JWT_SECRET = "temporary-session-secret-for-testing";
    const api = request(createApp());
    const signup = await api
      .post("/auth/signup")
      .send({ email: "farm@example.org", password: "test-password" })
      .expect(201);
    const bearer = "Bearer " + signup.body.token;
    const ask = (question) =>
      api.post("/chat").set("Authorization", bearer).send({ question });
    const first = await ask(
      "I grow tomatoes. In one sentence, explain drip irrigation.",
    ).expect(201);
    assert.match(first.body.answer, /[a-z]/i);
    await api
      .patch("/me")
      .set("Authorization", bearer)
      .send({ language: "Hindi" })
      .expect(200);
    const next = await ask("मैंने कौन सी फसल बताई थी? एक वाक्य में बताइए।").expect(
      201,
    );
    assert.match(next.body.answer, /टमाटर/);
    process.env.GEMINI_API_KEY = "deliberately-invalid";
    const invalid = await ask("What crop?").expect(503);
    assert.match(invalid.body.error, /rejected/);
    const results = await api
      .get("/chat")
      .set("Authorization", bearer)
      .expect(200);
    assert.deepEqual(
      results.body.map((t) => t._id),
      [next.body._id, first.body._id],
    );
  },
);
test(
  "live OpenWeather current, forecast and unknown city",
  { skip: !process.env.TEST_WEATHER },
  async () => {
    const data = await weather("Delhi,IN");
    assert.ok(Number.isFinite(data.temperature));
    assert.equal(data.days.length, 5);
    const coords = await weather("28.61,77.21", "Hindi");
    assert.ok(coords.description && coords.days.length === 5);
    await assert.rejects(weather("no-such-city-832717244"), { status: 404 });
    process.env.OPENWEATHER_API_KEY = "deliberately-invalid";
    await assert.rejects(weather("Mumbai,IN"), /rejected/);
  },
);
