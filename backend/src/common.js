import { rateLimit } from "express-rate-limit";
import { z } from "zod";
export const id = z.string().regex(/^[0-9a-f]{24}$/i);
export const str = (max = 80) => z.string().trim().min(1).max(max);
export const languages = z.enum([
  "English",
  "Hindi",
  "Bengali",
  "Spanish",
  "Tamil",
  "Marathi",
]);
export function fail(status, message) {
  throw Object.assign(new Error(message), { status, public: true });
}
export const limit = (n, minutes = 1) =>
  rateLimit({
    windowMs: minutes * 60000,
    limit: n,
    standardHeaders: "draft-7",
    legacyHeaders: false,
    message: { error: "Too many requests. Try again later." },
  });
export async function page(model, req, filter = {}) {
  const { page, size } = z
    .object({
      page: z.coerce.number().int().min(1).max(10000).default(1),
      size: z.coerce.number().int().min(1).max(50).default(25),
    })
    .parse(req.query);
  return model
    .find({ owner: req.user._id, ...filter })
    .sort({ createdAt: -1, _id: -1 })
    .skip((page - 1) * size)
    .limit(size)
    .select("-owner -__v")
    .lean();
}
