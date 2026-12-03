// @vitest-environment node
import { beforeEach, describe, expect, it, vi } from "vitest";
import { fakeAdminClient, ITEMS } from "@/app/api/claims/test-helpers";

const createAdminClient = vi.fn();
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => createAdminClient() }));

const { POST } = await import("@/app/api/claims/lookup/route");

const lookup = (body: unknown) =>
  POST(
    new Request("http://127.0.0.1:3000/api/claims/lookup", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: typeof body === "string" ? body : JSON.stringify(body),
    }),
  );

beforeEach(() => createAdminClient.mockReset());

describe("POST /api/claims/lookup", () => {
  it("returns the order's items when the order number and email match", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await lookup({ orderNumber: " pio-100234 ", email: " Customer@Example.com " });

    expect(response.status).toBe(200);
    expect(fake.rpc).toHaveBeenCalledWith("list_claimable_items", {
      p_order_number: "PIO-100234",
      p_email: "customer@example.com",
    });
    const body = await response.json();
    expect(body.items).toHaveLength(ITEMS.length);
    expect(body.items[0]).toEqual({
      orderLineId: 11,
      productName: "Power Rack",
      quantity: 1,
      warrantyEndsAt: "2030-01-01T00:00:00Z",
      claimable: true,
      reason: null,
    });
  });

  it("answers an unknown order and a wrong email identically", async () => {
    // The database returns zero rows in both cases, so the route can't tell them apart.
    createAdminClient.mockReturnValue(fakeAdminClient({ lookup: { data: [], error: null } }).client);
    const unknownOrder = await lookup({ orderNumber: "PIO-999999", email: "customer@example.com" });

    createAdminClient.mockReturnValue(fakeAdminClient({ lookup: { data: [], error: null } }).client);
    const wrongEmail = await lookup({ orderNumber: "PIO-100234", email: "someone-else@example.com" });

    expect(unknownOrder.status).toBe(404);
    expect(wrongEmail.status).toBe(unknownOrder.status);
    expect(await wrongEmail.text()).toBe(await unknownOrder.text());
  });

  it("never reaches the database with invalid input", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await lookup({ orderNumber: "x", email: "not-an-email" });

    expect(response.status).toBe(400);
    expect((await response.json()).fields).toHaveProperty("email");
    expect(fake.rpc).not.toHaveBeenCalled();
  });

  it("rejects a body that isn't JSON", async () => {
    const response = await lookup("not json");
    expect(response.status).toBe(400);
    expect(createAdminClient).not.toHaveBeenCalled();
  });

  it("gives a generic error, without database details, if the database fails", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    createAdminClient.mockReturnValue(
      fakeAdminClient({ lookup: { data: null, error: { code: "XX000", message: "internal detail" } } }).client,
    );

    const response = await lookup({ orderNumber: "PIO-100234", email: "customer@example.com" });

    expect(response.status).toBe(500);
    expect(await response.text()).not.toContain("internal detail");
  });
});
