import "../src/config.js";
import { test } from "node:test";
import { strict as assert } from "node:assert";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { MongoMemoryServer } from "mongodb-memory-server-core";
import mongoose from "mongoose";
import request from "supertest";
import { createApp } from "../src/app.js";

test(
  "real leaf travels from Express through FastAPI and back into MongoDB",
  { skip: !process.env.TEST_INFERENCE },
  async () => {
    const manifest = JSON.parse(
      await readFile("../artifacts/manifest.json", "utf8"),
    );
    const sample = resolve("../PlantVillage", manifest.test[0][0]);
    const mongo = await MongoMemoryServer.create({
      binary: { version: "7.0.24" },
    });
    try {
      await mongoose.connect(mongo.getUri());
      process.env.JWT_SECRET = "local-check-only-no-production-secrets";
      const app = createApp({ upload: async () => undefined });
      const api = request(app);
      const signup = await api
        .post("/auth/signup")
        .send({ email: "local@example.com", password: "local-check-123" })
        .expect(201);
      const token = "Bearer " + signup.body.token;
      const scan = await api
        .post("/scans")
        .set("Authorization", token)
        .field("crop", "Bell pepper")
        .attach("image", sample)
        .expect(201);
      assert.ok(manifest.labels.includes(scan.body.label));
      assert.ok(scan.body.confidence >= 0 && scan.body.confidence <= 1);
      const history = await api
        .get("/scans")
        .set("Authorization", token)
        .expect(200);
      assert.equal(history.body[0]._id, scan.body._id);
      assert.equal(history.body[0].modelVersion, scan.body.modelVersion);
      assert.equal(history.body[0].label, manifest.labels[manifest.test[0][1]]);
      const rice = await api
        .post("/scans")
        .set("Authorization", token)
        .field("crop", "Rice")
        .attach("image", sample)
        .expect(201);
      assert.equal(rice.body.status, "unsupported_crop");
      assert.equal(rice.body.label, null);
      await api
        .post("/scans")
        .set("Authorization", token)
        .attach("image", Buffer.from("broken"), "bad.jpg")
        .expect(422);
      if (process.env.TEST_FLUTTER) {
        const listener = app.listen(0, "127.0.0.1");
        await once(listener, "listening");
        try {
          const port = listener.address().port;
          const windows = process.platform === "win32";
          const runner = spawn(
            windows ? "cmd.exe" : "flutter",
            [
              ...(windows ? ["/d", "/c", "flutter.bat"] : []),
              "test",
              "--no-pub",
              "--reporter",
              "expanded",
              "--dart-define=TEST_INFERENCE=true",
              "--dart-define=API_URL=http://127.0.0.1:" + port,
              "test/live_test.dart",
            ],
            {
              cwd: resolve("../mobile"),
              windowsHide: true,
              stdio: "inherit",
            },
          );
          const [code] = await once(runner, "exit");
          assert.equal(code, 0);
        } finally {
          listener.close();
        }
      }
    } finally {
      await mongoose.disconnect();
      await mongo.stop();
    }
  },
);
