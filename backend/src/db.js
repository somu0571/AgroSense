import mongoose from "mongoose";
const { Schema, model } = mongoose;
const owner = {
  type: Schema.Types.ObjectId,
  ref: "User",
  required: true,
  index: true,
};

const user = new Schema(
  {
    email: { type: String, unique: true, required: true },
    password: String,
    googleId: { type: String, unique: true, sparse: true },
    name: { type: String, default: "" },
    language: { type: String, default: "English" },
    onboarded: { type: Boolean, default: false },
    notifications: { type: Boolean, default: true },
    devices: [String],
    resetDigest: String,
    resetUntil: Date,
  },
  { timestamps: true },
);
export const User = model("User", user);
export const Session = model(
  "Session",
  new Schema({ owner, expires: { type: Date, expires: 0 } }),
);
const crop = new Schema({
  name: { type: String, required: true },
  planted: String,
  notes: String,
});
export const Farm = model(
  "Farm",
  new Schema(
    {
      owner,
      name: { type: String, required: true },
      location: String,
      acres: Number,
      crops: [crop],
    },
    { timestamps: true },
  ),
);
export const Activity = model(
  "Activity",
  new Schema(
    {
      owner,
      farm: { type: Schema.Types.ObjectId, required: true },
      text: String,
      date: Date,
      clientId: String,
      remindAt: Date,
      reminded: { type: Boolean, default: false },
    },
    { timestamps: true },
  ).index({ owner: 1, clientId: 1 }, { unique: true }),
);
export const Scan = model(
  "Scan",
  new Schema(
    {
      owner,
      label: String,
      confidence: Number,
      photo: String,
    },
    { timestamps: true },
  ).index({ owner: 1, createdAt: -1 }),
);
export const Turn = model(
  "Turn",
  new Schema(
    {
      owner,
      question: String,
      answer: String,
    },
    { timestamps: true },
  ).index({ owner: 1, createdAt: -1 }),
);
export const Notice = model(
  "Notice",
  new Schema(
    {
      owner,
      title: String,
      body: String,
      kind: String,
      key: String,
      read: { type: Boolean, default: false },
    },
    { timestamps: true },
  ).index({ owner: 1, key: 1 }, { unique: true }),
);
export const owned = [Farm, Activity, Scan, Turn, Notice, Session];
export const profile = ({
  _id,
  email,
  name,
  language,
  notifications,
  onboarded,
}) => ({ _id, email, name, language, notifications, onboarded });
