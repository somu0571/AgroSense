import test from "node:test";
import assert from "node:assert/strict";
import request from "supertest";
import { createApp } from "../src/app.js";

function preflight(api, path, method, origin) {
  return api
    .options(path)
    .set("Origin", origin)
    .set("Access-Control-Request-Method", method)
    .set("Access-Control-Request-Headers", "authorization,content-type");
}

test("preflight runs before auth, throttling, and routes for all browser APIs", async () => {
  const api = request(createApp());
  const origins = [
    "http://localhost:56136",
    "http://127.0.0.1:43210",
    "http://localhost",
    "http://127.0.0.1",
  ];
  for (const [path, method] of [
    ["/auth/signup", "POST"],
    ["/auth/login", "POST"],
    ["/me", "GET"],
    ["/me", "PATCH"],
    ["/me", "DELETE"],
    ["/farms", "POST"],
    ["/farms/123", "PUT"],
    ["/farms/123/crops", "POST"],
    ["/farms/123/crops/456", "DELETE"],
    ["/scans", "POST"],
    ["/scans", "GET"],
    ["/farms/123/weather", "GET"],
    ["/chat", "POST"],
    ["/chat", "GET"],
  ]) {
    const origin = origins[0];
    origins.push(origins.shift());
    const response = await preflight(api, path, method, origin)
      .expect(204)
      .expect("Access-Control-Allow-Origin", origin)
      .expect("Vary", /Origin/);
    assert.equal(response.text, "");
    assert.equal(response.headers.ratelimit, undefined);
    assert.equal(
      response.headers["access-control-allow-credentials"],
      undefined,
    );
    const methods =
      response.headers["access-control-allow-methods"].split(/,\s*/);
    assert.ok(methods.includes(method) && methods.includes("OPTIONS"));
    assert.deepEqual(
      response.headers["access-control-allow-headers"]
        .toLowerCase()
        .split(/,\s*/)
        .sort(),
      ["authorization", "content-type"],
    );
  }
});

test("untrusted origins never receive permission and native clients still work", async () => {
  const api = request(createApp());
  for (const origin of [
    "null",
    "http://localhost.evil.example:3000",
    "http://localhost@other.example",
    "http://127.0.0.1:70000",
    "https://unlisted.example",
  ]) {
    const response = await preflight(
      api,
      "/auth/signup",
      "POST",
      origin,
    ).expect(403);
    assert.equal(response.headers["access-control-allow-origin"], undefined);
  }
  await api.get("/health").expect(200);
  await api.get("/me").expect(401);
});

test("production denies unconfigured origins and matches configured frontend origins exactly", async (t) => {
  const oldEnv = process.env;
  t.after(() => {
    process.env = oldEnv;
  });
  process.env = { ...oldEnv, NODE_ENV: "production", CORS_ORIGINS: "" };
  const allowed = "https://app.example.com";
  await request(createApp()).get("/health").set("Origin", allowed).expect(403);
  process.env.CORS_ORIGINS = allowed + ", https://admin.example.com/";
  const api = request(createApp());
  await preflight(api, "/me", "PATCH", allowed)
    .expect(204)
    .expect("Access-Control-Allow-Origin", allowed);
  await api
    .get("/me")
    .set("Origin", "https://admin.example.com")
    .expect(401)
    .expect("Access-Control-Allow-Origin", "https://admin.example.com");
  for (const origin of [
    "http://localhost:56136",
    "http://127.0.0.1",
    "https://app.example.com.evil.example",
    "https://app.example.com:444",
  ]) {
    await preflight(api, "/me", "GET", origin).expect(403);
  }
});
