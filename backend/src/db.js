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
    favorites: [String],
    devices: [String],
    role: String,
    region: String,
    preferredCrops: [String],
    interests: [String],
    avatar: String,
    places: [{ name: String, point: String }],
    wishlist: [String],
    cart: [String],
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
  stage: String,
  harvest: String,
  area: Number,
  planted: String,
  notes: String,
});
export const Farm = model(
  "Farm",
  new Schema(
    {
      owner,
      name: { type: String, required: true },
      soil: String,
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
      cropId: Schema.Types.ObjectId,
      kind: { type: String, default: "note" },
      completed: { type: Boolean, default: false },
      kg: { type: Number, min: 0 },
      area: { type: Number, min: 0 },
      clientId: String,
      remindAt: Date,
      reminded: { type: Boolean, default: false },
    },
    { timestamps: true },
  )
    .index({ owner: 1, farm: 1, date: -1 })
    .index({ reminded: 1, remindAt: 1 })
    .index({ owner: 1, clientId: 1 }, { unique: true }),
);
export const Scan = model(
  "Scan",
  new Schema(
    {
      owner,
      farm: Schema.Types.ObjectId,
      cropId: Schema.Types.ObjectId,
      parent: Schema.Types.ObjectId,
      crop: String,
      declared: String,
      modelVersion: String,
      policyVersion: Number,
      status: String,
      reason: String,
      treatment: String,
      treated: String,
      notes: String,
      observation: String,
      photoUrl: String,
      label: String,
      confidence: Number,
      photo: String,
      saved: Boolean,
      qualityHints: { type: [String], default: undefined },
      candidates: {
        type: [
          new Schema(
            {
              label: String,
              crop: String,
              disease: String,
              confidence: Number,
            },
            { _id: false },
          ),
        ],
        default: undefined,
      },
    },
    { timestamps: true },
  )
    .index({ owner: 1, farm: 1, cropId: 1, createdAt: -1 })
    .index({ owner: 1, parent: 1 })
    .index({ owner: 1, createdAt: -1 }),
);
export const Turn = model(
  "Turn",
  new Schema(
    {
      owner,
      thread: String,
      question: String,
      answer: String,
    },
    { timestamps: true },
  )
    .index({ owner: 1, createdAt: -1 })
    .index({ owner: 1, thread: 1, createdAt: -1 }),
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
export const profile = (u) => ({
  _id: u._id,
  email: u.email,
  name: u.name,
  language: u.language,
  notifications: u.notifications,
  favorites: u.favorites,
  onboarded: u.onboarded,
  role: u.role,
  region: u.region,
  preferredCrops: u.preferredCrops,
  interests: u.interests,
  places: u.places,
  wishlist: u.wishlist,
  cart: u.cart,
  avatarVersion: u.avatar ? u.updatedAt : null,
});
