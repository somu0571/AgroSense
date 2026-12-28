import test from "node:test";
import assert from "node:assert/strict";
import { v2 as cloudinary } from "cloudinary";
import { services } from "../src/services.js";

test("Cloudinary adapter sends authenticated streams, signs bounded transforms and invalidates deletes", async (t) => {
  process.env.CLOUDINARY_CLOUD_NAME = "test-only";
  process.env.CLOUDINARY_API_KEY = "local";
  process.env.CLOUDINARY_API_SECRET = "unit-test-credential";
  const file = { buffer: Buffer.from([255, 216, 255, 217]) };
  let options, payload;
  t.mock.method(cloudinary.uploader, "upload_stream", (opts, done) => {
    options = opts;
    return {
      end(bytes) {
        payload = bytes;
        done(null, {
          secure_url: "https://example.org/test",
          public_id: "agrosense/crop-progress/abc",
        });
      },
    };
  });
  const result = await services.upload(file, "crop-progress");
  assert.equal(options.type, "authenticated");
  assert.equal(options.folder, "agrosense/crop-progress");
  assert.equal(payload, file.buffer);
  assert.ok(result.photoUrl.startsWith("https://"));
  await assert.rejects(services.upload(file, "../unsafe"));
  let signed;
  t.mock.method(globalThis, "fetch", async (url) => {
    signed = new URL(url);
    return new Response(file.buffer, {
      headers: { "Content-Type": "image/jpeg" },
    });
  });
  assert.deepEqual(await services.image(result.photo, true), file.buffer);
  assert.equal(signed.protocol, "https:");
  assert.equal(signed.hostname, "res.cloudinary.com");
  assert.match(signed.pathname, /authenticated\/s--/);
  assert.match(signed.pathname, /w_256/);
  assert.match(signed.pathname, /f_jpg/);
  let deleted;
  t.mock.method(cloudinary.uploader, "destroy", async (id, opts) => {
    deleted = [id, opts];
    return { result: "ok" };
  });
  await services.remove(result.photo);
  assert.deepEqual(deleted, [
    result.photo,
    { type: "authenticated", invalidate: true },
  ]);
});
