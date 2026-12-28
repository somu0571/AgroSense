import { root } from "./config.js";
import { randomBytes } from "node:crypto";
import { mkdir } from "node:fs/promises";
import { resolve } from "node:path";
import { MongoMemoryServer } from "mongodb-memory-server-core";

const directory = resolve(root, "artifacts");
process.env.HOST ??= "127.0.0.1";
if (process.env.NODE_ENV === "production")
  throw Error("Use npm start in production.");
await mkdir(directory, { recursive: true });
if (!process.env.JWT_SECRET) {
  process.env.JWT_SECRET = randomBytes(48).toString("hex");
  console.warn("Missing JWT_SECRET. Local sessions will expire on restart.");
}
if (!process.env.MONGODB_URI) {
  const dbPath = resolve(directory, "data");
  await mkdir(dbPath, { recursive: true });
  const db = await MongoMemoryServer.create({
    binary: { version: "7.0.24", downloadDir: resolve(directory, "mongodb") },
    instance: { dbPath, storageEngine: "wiredTiger", ip: "127.0.0.1" },
  });
  process.env.MONGODB_URI = db.getUri("agrosense");
  for (const signal of ["SIGINT", "SIGTERM"])
    process.once(signal, async () => {
      await db.stop({ doCleanup: false });
      process.exit(0);
    });
  console.log("Using local MongoDB with persistent storage in artifacts/data");
}
await import("./server.js");
