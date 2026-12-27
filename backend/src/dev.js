import "dotenv/config";
import { randomBytes } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { MongoMemoryServer } from "mongodb-memory-server-core";

const directory = resolve("../artifacts");
process.env.HOST ??= "127.0.0.1";
if (process.env.NODE_ENV === "production")
  throw Error("Use npm start in production.");
await mkdir(directory, { recursive: true });
if (!process.env.JWT_SECRET) {
  const path = resolve(directory, "dev-secret");
  try {
    await writeFile(path, randomBytes(48).toString("hex"), {
      flag: "wx",
      mode: 0o600,
    });
  } catch (err) {
    if (err.code !== "EEXIST") throw err;
  }
  process.env.JWT_SECRET = await readFile(path, "utf8");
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
