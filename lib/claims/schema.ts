// Validation rules for the public warranty claim form.
// Shared by the browser (quick feedback) and the API routes (the real check).
// The limits copy the database's own rules, so a value that passes here is not
// rejected later for its format.

import { z } from "zod";

export const MAX_PHOTO_BYTES = 5 * 1024 * 1024; // 5 MB

export const ISSUE_TYPES = ["damaged_in_shipping", "missing_parts", "defect", "other"] as const;
export type IssueType = (typeof ISSUE_TYPES)[number];

export const ISSUE_TYPE_LABELS: Record<IssueType, string> = {
  damaged_in_shipping: "Damaged in shipping",
  missing_parts: "Missing parts",
  defect: "Defect",
  other: "Other",
};

/** A photo is required for every issue type except "other". */
export function photoIsRequired(issueType: IssueType): boolean {
  return issueType !== "other";
}

// Same rule as orders.order_number in the database.
const orderNumber = z
  .string({ error: "Enter your order number." })
  .trim()
  .toUpperCase()
  .regex(/^[A-Z0-9#-]{3,32}$/, "Enter the order number as it appears on your receipt, e.g. PIO-100234.");

const email = z
  .string({ error: "Enter the email address you ordered with." })
  .trim()
  .toLowerCase()
  .max(254, "That email address is too long.")
  .pipe(z.email("Enter a valid email address."));

/** Step 1: find the order. */
export const lookupSchema = z.object({ orderNumber, email });
export type LookupInput = z.infer<typeof lookupSchema>;

/** Step 2: the claim itself. The photo is checked separately (see lib/claims/photo.ts). */
export const claimSchema = lookupSchema.extend({
  orderLineId: z.coerce
    .number({ error: "Choose the product." })
    .int("Choose the product.")
    .positive("Choose the product."),
  quantity: z.coerce
    .number({ error: "Enter how many are affected." })
    .int("Enter a whole number.")
    .min(1, "At least 1 must be affected.")
    .max(10000, "That quantity is too large."),
  issueType: z.enum(ISSUE_TYPES, { error: "Choose the type of issue." }),
  description: z
    .string({ error: "Describe the problem." })
    .trim()
    .min(10, "Please describe the problem in at least 10 characters.")
    .max(5000, "Please keep the description under 5,000 characters."),
  // Honeypot: hidden from people, so only bots fill it in.
  website: z.string().max(0).optional().default(""),
});
export type ClaimInput = z.infer<typeof claimSchema>;
