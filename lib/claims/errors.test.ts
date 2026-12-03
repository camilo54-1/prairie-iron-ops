import { describe, expect, it } from "vitest";
import { claimErrorForReason, claimErrorFromDb, GENERIC_ERROR, NOT_FOUND } from "@/lib/claims/errors";

describe("claimErrorFromDb", () => {
  it("gives an order mismatch exactly the same response as an unknown order", () => {
    expect(claimErrorFromDb({ code: "P0001", hint: "order_mismatch", message: "x" })).toBe(NOT_FOUND);
  });

  it.each([
    ["line_mismatch", 400],
    ["not_delivered", 409],
    ["warranty_expired", 409],
    ["bad_quantity", 400],
    ["claim_open", 409],
    ["bad_issue_type", 400],
    ["photo_required", 400],
  ])("maps the hint %s to status %i with a friendly message", (hint, status) => {
    const result = claimErrorFromDb({ code: "P0001", hint, message: "raw database text" });
    expect(result.status).toBe(status);
    expect(result.error).not.toContain("raw database text");
  });

  it("treats a duplicate open claim (two submissions at once) as claim_open", () => {
    expect(
      claimErrorFromDb({
        code: "23505",
        message: 'duplicate key value violates unique constraint "warranty_claims_one_open_per_line_key"',
      }),
    ).toBe(claimErrorForReason("claim_open"));
  });

  it("gives a generic message for anything unexpected, never the database's text", () => {
    expect(claimErrorFromDb({ code: "XX000", message: "secret internals" })).toBe(GENERIC_ERROR);
    expect(claimErrorFromDb({ code: "P0001", hint: "something_new" })).toBe(GENERIC_ERROR);
    expect(claimErrorFromDb({ code: "23505", message: "another unique constraint" })).toBe(GENERIC_ERROR);
    expect(claimErrorFromDb(null)).toBe(GENERIC_ERROR);
  });
});
