import "dotenv/config";
import mongoose from "mongoose";
import { createApp } from "./app.js";
import { forecastJob, reminders } from "./services.js";

if (!process.env.MONGODB_URI || !(process.env.JWT_SECRET?.length >= 32))
  throw Error(
    "Set MONGODB_URI and a random JWT_SECRET of at least 32 characters.",
  );
if (process.env.NODE_ENV === "production" && !process.env.ML_SERVICE_TOKEN)
  throw Error("Set ML_SERVICE_TOKEN on both services.");
await mongoose.connect(process.env.MONGODB_URI);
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
