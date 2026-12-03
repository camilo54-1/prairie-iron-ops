import { describe, expect, it } from "vitest";
import { z } from "zod";
import { claimSchema, lookupSchema, photoIsRequired } from "@/lib/claims/schema";

const validClaim = {
  orderNumber: "PIO-100234",
  email: "customer@example.com",
  orderLineId: "42",
  quantity: "1",
  issueType: "defect",
  description: "The weld on the J-hook cracked.",
  website: "",
};

const fieldErrors = (input: unknown) => {
  const result = claimSchema.safeParse(input);
  return result.success ? {} : z.flattenError(result.error).fieldErrors;
};

describe("lookupSchema", () => {
  it("trims and upper-cases the order number, trims and lower-cases the email", () => {
    expect(lookupSchema.parse({ orderNumber: "  pio-100234 ", email: " Customer@Example.COM " })).toEqual({
      orderNumber: "PIO-100234",
      email: "customer@example.com",
    });
  });

  it.each(["", "AB", "PIO 100234", "PIO_100234", "X".repeat(33)])(
    "rejects the order number %j",
    (orderNumber) => {
      expect(lookupSchema.safeParse({ orderNumber, email: "a@example.com" }).success).toBe(false);
    },
  );

  it.each(["", "not-an-email", "a@", `${"a".repeat(250)}@example.com`])("rejects the email %j", (email) => {
    expect(lookupSchema.safeParse({ orderNumber: "PIO-100234", email }).success).toBe(false);
  });

  it("rejects missing fields", () => {
    expect(lookupSchema.safeParse({}).success).toBe(false);
  });
});

describe("claimSchema", () => {
  it("accepts a valid claim and converts numbers", () => {
    expect(claimSchema.parse(validClaim)).toMatchObject({ orderLineId: 42, quantity: 1, issueType: "defect" });
  });

  it.each(["damaged_in_shipping", "missing_parts", "defect", "other"])("accepts the issue type %s", (issueType) => {
    expect(claimSchema.safeParse({ ...validClaim, issueType }).success).toBe(true);
  });

  it("rejects an unknown issue type", () => {
    expect(fieldErrors({ ...validClaim, issueType: "broken" })).toHaveProperty("issueType");
  });

  it.each(["0", "-1", "1.5", "abc", ""])("rejects the product id %j", (orderLineId) => {
    expect(fieldErrors({ ...validClaim, orderLineId })).toHaveProperty("orderLineId");
  });

  it.each(["0", "-2", "1.5"])("rejects the quantity %j", (quantity) => {
    expect(fieldErrors({ ...validClaim, quantity })).toHaveProperty("quantity");
  });

  it("requires 10 to 5,000 characters of description after trimming", () => {
    expect(fieldErrors({ ...validClaim, description: "   short    " })).toHaveProperty("description");
    expect(fieldErrors({ ...validClaim, description: "x".repeat(5001) })).toHaveProperty("description");
    expect(claimSchema.parse({ ...validClaim, description: `  ${"x".repeat(10)}  ` }).description).toBe(
      "x".repeat(10),
    );
  });

  it("rejects a filled-in honeypot", () => {
    expect(fieldErrors({ ...validClaim, website: "http://spam.example" })).toHaveProperty("website");
  });
});

describe("photoIsRequired", () => {
  it("requires a photo for every issue type except other", () => {
    expect(photoIsRequired("damaged_in_shipping")).toBe(true);
    expect(photoIsRequired("missing_parts")).toBe(true);
    expect(photoIsRequired("defect")).toBe(true);
    expect(photoIsRequired("other")).toBe(false);
  });
});
