import "../src/config.js";
import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { services } from "../src/services.js";
test(
  "live Cloudinary private upload, thumbnail and deletion",
  { skip: process.env.TEST_CLOUDINARY !== "1", timeout: 90000 },
  async () => {
    const buffer = await readFile("../mobile/web/icons/Icon-512.png");
    const asset = await services.upload({ buffer }, "crop-progress");
    if (!asset?.photo) throw Error("Cloudinary credentials required");
    try {
      assert.ok(asset.photo.startsWith("agrosense/crop-progress/"));
      assert.ok(asset.photoUrl.startsWith("https://"));
      const result = await services.image(asset.photo, true);
      assert.equal(result.subarray(0, 3).toString("hex"), "ffd8ff");
    } finally {
      await services.remove(asset.photo);
    }
  },
);
