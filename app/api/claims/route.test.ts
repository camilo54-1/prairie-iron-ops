// @vitest-environment node
import sharp from "sharp";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { fakeAdminClient } from "@/app/api/claims/test-helpers";
import { MAX_PHOTO_BYTES } from "@/lib/claims/schema";

const createAdminClient = vi.fn();
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => createAdminClient() }));

const { POST } = await import("@/app/api/claims/route");

let jpeg: Buffer;
beforeAll(async () => {
  jpeg = await sharp({ create: { width: 16, height: 16, channels: 3, background: "#c33" } })
    .jpeg()
    .withExif({ IFD3: { GPSLatitudeRef: "N", GPSLatitude: "51/1 2/1 4/1" } })
    .toBuffer();
});

type Fields = Record<string, string | File | undefined>;

function claimForm(overrides: Fields = {}) {
  const fields: Fields = {
    orderNumber: "PIO-100234",
    email: "customer@example.com",
    orderLineId: "11",
    quantity: "1",
    issueType: "defect",
    description: "The weld on the J-hook cracked.",
    website: "",
    photo: new File([new Uint8Array(jpeg)], "IMG_0001.jpg", { type: "image/jpeg" }),
    ...overrides,
  };
  const form = new FormData();
  for (const [name, value] of Object.entries(fields)) if (value !== undefined) form.set(name, value);
  return form;
}

const submit = (form: FormData, headers: Record<string, string> = {}) =>
  POST(new Request("http://127.0.0.1:3000/api/claims", { method: "POST", body: form, headers }));

beforeEach(() => {
  createAdminClient.mockReset();
  vi.spyOn(console, "error").mockImplementation(() => {});
});

describe("POST /api/claims: success", () => {
  it("checks the order, stores a cleaned photo, creates the claim and returns its reference", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm({ orderNumber: "pio-100234", email: " Customer@Example.com " }));

    expect(response.status).toBe(201);
    expect(await response.json()).toEqual({ reference: "WC-101501" });

    // 1. Order check first, with normalised values.
    expect(fake.rpc.mock.calls[0]).toEqual([
      "list_claimable_items",
      { p_order_number: "PIO-100234", p_email: "customer@example.com" },
    ]);

    // 2. Photo uploaded under a random name, with no GPS left in it.
    expect(fake.from).toHaveBeenCalledWith("claim-photos");
    const [path, data, options] = fake.upload.mock.calls[0] as unknown as [string, Buffer, { contentType: string }];
    expect(path).toMatch(/^claims\/[0-9a-f-]{36}\.jpg$/);
    expect(options.contentType).toBe("image/jpeg");
    expect((await sharp(data).metadata()).exif).toBeUndefined();

    // 3. Claim created by the existing database function, with that photo.
    expect(fake.rpc.mock.calls[1]).toEqual([
      "submit_warranty_claim",
      {
        p_order_number: "PIO-100234",
        p_email: "customer@example.com",
        p_order_line_id: 11,
        p_quantity: 1,
        p_description: "The weld on the J-hook cracked.",
        p_issue_type: "defect",
        p_photo_path: path,
      },
    ]);
    expect(fake.remove).not.toHaveBeenCalled();
  });

  it("accepts issue type other without a photo", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm({ issueType: "other", photo: undefined }));

    expect(response.status).toBe(201);
    expect(fake.upload).not.toHaveBeenCalled();
    expect(fake.rpc.mock.calls[1][1]).toMatchObject({ p_issue_type: "other", p_photo_path: null });
  });
});

describe("POST /api/claims: the order check", () => {
  it("answers an unknown order and a wrong email identically, and stores nothing", async () => {
    const unknown = fakeAdminClient({ lookup: { data: [], error: null } });
    createAdminClient.mockReturnValue(unknown.client);
    const unknownOrder = await submit(claimForm({ orderNumber: "PIO-999999" }));

    const wrong = fakeAdminClient({ lookup: { data: [], error: null } });
    createAdminClient.mockReturnValue(wrong.client);
    const wrongEmail = await submit(claimForm({ email: "someone-else@example.com" }));

    expect(unknownOrder.status).toBe(404);
    expect(wrongEmail.status).toBe(404);
    expect(await wrongEmail.text()).toBe(await unknownOrder.text());

    for (const fake of [unknown, wrong]) {
      expect(fake.upload).not.toHaveBeenCalled();
      expect(fake.rpc).toHaveBeenCalledTimes(1); // the lookup only, never submit_warranty_claim
    }
  });

  it("gives the same not-found answer if submit_warranty_claim reports a mismatch", async () => {
    const fake = fakeAdminClient({
      submit: { data: null, error: { code: "P0001", hint: "order_mismatch", message: "x" } },
    });
    createAdminClient.mockReturnValue(fake.client);
    const raced = await submit(claimForm());

    createAdminClient.mockReturnValue(fakeAdminClient({ lookup: { data: [], error: null } }).client);
    const notFound = await submit(claimForm());

    expect(raced.status).toBe(404);
    expect(await raced.text()).toBe(await notFound.text());
  });

  it("refuses a product that isn't on the order, without uploading", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm({ orderLineId: "999" }));

    expect(response.status).toBe(400);
    expect(fake.upload).not.toHaveBeenCalled();
  });

  it("refuses a product that can't be claimed, without uploading", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm({ orderLineId: "12" })); // warranty expired

    expect(response.status).toBe(409);
    expect((await response.json()).error).toMatch(/warranty .* ended/i);
    expect(fake.upload).not.toHaveBeenCalled();
  });
});

describe("POST /api/claims: validation", () => {
  it("never reaches the database with invalid fields", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm({ description: "short", issueType: "broken" }));

    expect(response.status).toBe(400);
    const body = await response.json();
    expect(body.fields).toHaveProperty("description");
    expect(body.fields).toHaveProperty("issueType");
    expect(fake.rpc).not.toHaveBeenCalled();
  });

  it("requires a photo unless the issue type is other", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm({ photo: undefined }));

    expect(response.status).toBe(400);
    expect((await response.json()).fields).toHaveProperty("photo");
    expect(fake.rpc).not.toHaveBeenCalled();
  });

  it("refuses a filled-in honeypot without saying why", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm({ website: "http://spam.example" }));

    expect(response.status).toBe(400);
    expect(JSON.stringify(await response.json())).not.toMatch(/website|honeypot/i);
    expect(fake.rpc).not.toHaveBeenCalled();
  });

  it("refuses a request whose declared size is too large before reading it", async () => {
    const response = await submit(claimForm(), { "content-length": String(MAX_PHOTO_BYTES * 3) });
    expect(response.status).toBe(413);
    expect(createAdminClient).not.toHaveBeenCalled();
  });

  it("refuses a photo over 5 MB", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);
    const big = new File([new Uint8Array(MAX_PHOTO_BYTES + 1)], "big.jpg", { type: "image/jpeg" });

    const response = await submit(claimForm({ photo: big }));

    expect(response.status).toBe(413);
    expect(fake.upload).not.toHaveBeenCalled();
  });

  it("checks the photo's real content, not its name or stated type", async () => {
    const fake = fakeAdminClient();
    createAdminClient.mockReturnValue(fake.client);
    const disguised = new File(["I am a text file"], "holiday.jpg", { type: "image/jpeg" });

    const response = await submit(claimForm({ photo: disguised }));

    expect(response.status).toBe(400);
    expect((await response.json()).fields.photo[0]).toMatch(/JPG or PNG/);
    expect(fake.upload).not.toHaveBeenCalled();
    expect(fake.rpc).toHaveBeenCalledTimes(1); // order check only
  });
});

describe("POST /api/claims: when creating the claim fails", () => {
  it("deletes the uploaded photo and shows the database's reason as a friendly message", async () => {
    const fake = fakeAdminClient({
      submit: { data: null, error: { code: "P0001", hint: "claim_open", message: "raw" } },
    });
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm());

    expect(response.status).toBe(409);
    expect((await response.json()).error).toMatch(/already an open claim/);
    const uploadedPath = (fake.upload.mock.calls[0] as unknown as [string])[0];
    expect(fake.remove).toHaveBeenCalledWith([uploadedPath]);
  });

  it("deletes the photo and gives a generic message for unexpected errors", async () => {
    const fake = fakeAdminClient({ submit: { data: null, error: { code: "XX000", message: "internal" } } });
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm());

    expect(response.status).toBe(500);
    expect(await response.text()).not.toContain("internal");
    expect(fake.remove).toHaveBeenCalledTimes(1);
  });

  it("does not create the claim if the photo upload fails", async () => {
    const fake = fakeAdminClient({ upload: { error: { name: "StorageError" } } });
    createAdminClient.mockReturnValue(fake.client);

    const response = await submit(claimForm());

    expect(response.status).toBe(500);
    expect(fake.rpc).toHaveBeenCalledTimes(1); // order check only
  });
});
