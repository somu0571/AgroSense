import { validate } from "./config.js";
import mongoose from "mongoose";
import { createApp } from "./app.js";
import { forecastJob, reminders } from "./services.js";

validate();
try {
  await mongoose.connect(process.env.MONGODB_URI);
} catch {
  throw Error(
    "MongoDB connection failed. Check MONGODB_URI and network access.",
  );
}
const app = createApp();
app.listen(
  Number(process.env.PORT || 3000),
  process.env.HOST || "127.0.0.1",
  () => console.log("AgroSense API ready"),
);
function periodic(job, delay) {
  const run = async () => {
    try {
      await job();
    } catch (e) {
      console.warn(job.name, e.name);
    } finally {
      setTimeout(run, delay).unref();
    }
  };
  run();
}
periodic(reminders, 60000);
periodic(forecastJob, 6 * 3600000);
