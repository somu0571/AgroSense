import { Router } from "express";
import { randomBytes, createHash } from "node:crypto";
import bcrypt from "bcryptjs";
import jwt from "jsonwebtoken";
import { z } from "zod";
import { User, Session, profile } from "./db.js";
import { fail, limit, str } from "./common.js";
import { notify } from "./services.js";

const digest = (code) => createHash("sha256").update(code).digest("hex");
const email = z.string().trim().toLowerCase().email().max(254);
const credentials = z.object({
  email,
  password: z
    .string()
    .min(8)
    .refine((p) => Buffer.byteLength(p) <= 72),
});
async function issue(res, user, fresh = false) {
  const session = await Session.create({
    owner: user.id,
    expires: new Date(Date.now() + 7 * 86400000),
  });
  const token = jwt.sign({ sid: session.id }, process.env.JWT_SECRET, {
    subject: user.id,
    algorithm: "HS256",
    expiresIn: "7d",
    issuer: "agrosense",
  });
  if (fresh)
    await notify(
      user,
      "general",
      "Welcome to AgroSense",
      "Start with a clear photo of one tomato, potato or bell pepper leaf.",
      "welcome",
    );
  res.status(fresh ? 201 : 200).json({ token, user: profile(user) });
}

export async function authenticate(req, res, next) {
  let payload;
  try {
    const token = req.get("Authorization")?.match(/^Bearer (\S+)$/)?.[1];
    payload = jwt.verify(token, process.env.JWT_SECRET, {
      algorithms: ["HS256"],
      issuer: "agrosense",
    });
  } catch {
    fail(401, "Please sign in again.");
  }
  const session = await Session.findOne({
    _id: payload.sid,
    owner: payload.sub,
    expires: { $gt: new Date() },
  });
  if (!session) fail(401, "Session expired. Sign in again.");
  req.user = await User.findById(session.owner);
  if (!req.user) fail(401, "Account unavailable.");
  req.session = session;
  next();
}
export function authRouter(services) {
  const router = Router();
  router.use(limit(40, 15));
  router.get("/config", (_, res) => {
    res.set("Cache-Control", "no-store").json({
      googleWebClientId: process.env.GOOGLE_WEB_CLIENT_ID?.trim() || null,
    });
  });
  router.post("/signup", async (req, res) => {
    const input = credentials
      .extend({ name: str().optional() })
      .parse(req.body);
    const user = await User.create({
      email: input.email,
      name: input.name,
      password: await bcrypt.hash(input.password, 12),
    });
    await issue(res, user, true);
  });
  router.post("/login", async (req, res) => {
    const input = credentials.parse(req.body);
    const user = await User.findOne({ email: input.email });
    if (
      !user?.password ||
      !(await bcrypt.compare(input.password, user.password))
    )
      fail(401, "Incorrect email or password.");
    await issue(res, user);
  });
  router.post("/google", async (req, res) => {
    const {
      sub,
      email: address,
      email_verified,
    } = await services.google(str(8000).parse(req.body?.idToken));
    const verified = email.safeParse(address);
    if (
      email_verified !== true ||
      typeof sub !== "string" ||
      !sub.trim() ||
      !verified.success
    )
      fail(401, "Verify your Google account first.");
    let user = await User.findOne({ googleId: sub });
    if (user) return issue(res, user);
    // Unique indexes arbitrate concurrent first sign-ins. Never link by email alone.
    try {
      user = await User.create({ email: verified.data, googleId: sub });
    } catch (error) {
      if (error.code !== 11000) throw error;
      user = await User.findOne({ googleId: sub });
      if (!user) fail(409, "Please use your existing password to sign in.");
      return issue(res, user);
    }
    return issue(res, user, true);
  });
  router.post("/forgot", limit(6, 15), async (req, res) => {
    const address = email.parse(req.body?.email);
    if (!services.mail) fail(503, "Email recovery is not configured.");
    const code = randomBytes(16).toString("hex");
    const user = await User.findOneAndUpdate(
      { email: address },
      {
        resetDigest: digest(code),
        resetUntil: new Date(Date.now() + 15 * 60000),
      },
    );
    if (user) await services.mail(address, code);
    res.json({ ok: true });
  });
  router.post("/reset", async (req, res) => {
    const { email, password, code } = credentials
      .extend({ code: z.string().trim().length(32) })
      .parse(req.body);
    const user = await User.findOneAndUpdate(
      { email, resetDigest: digest(code), resetUntil: { $gt: new Date() } },
      {
        $set: { password: await bcrypt.hash(password, 12) },
        $unset: { resetDigest: 1, resetUntil: 1 },
      },
    );
    if (!user) fail(400, "Invalid or expired reset code.");
    await Session.deleteMany({ owner: user.id });
    res.json({ ok: true });
  });
  return router;
}
