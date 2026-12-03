import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import ClaimForm from "@/app/claim/ClaimForm";

const ITEMS = [
  {
    orderLineId: 11,
    productName: "Power Rack",
    quantity: 1,
    warrantyEndsAt: "2030-01-01T00:00:00Z",
    claimable: true,
    reason: null,
  },
  {
    orderLineId: 12,
    productName: "Bumper Plate",
    quantity: 4,
    warrantyEndsAt: "2030-01-01T00:00:00Z",
    claimable: true,
    reason: null,
  },
  {
    orderLineId: 13,
    productName: "Flat Bench",
    quantity: 1,
    warrantyEndsAt: "2020-01-01T00:00:00Z",
    claimable: false,
    reason: "warranty_expired",
  },
];

const json = (status: number, body: unknown) =>
  Promise.resolve(new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } }));

const fetchMock = vi.fn();
vi.stubGlobal("fetch", fetchMock);
afterEach(() => fetchMock.mockReset());

function findOrder(orderNumber = "pio-100234", email = "Customer@Example.com") {
  fireEvent.change(screen.getByLabelText("Order number"), { target: { value: orderNumber } });
  fireEvent.change(screen.getByLabelText("Email address"), { target: { value: email } });
  fireEvent.click(screen.getByRole("button", { name: "Find my order" }));
}

describe("ClaimForm", () => {
  it("shows the not-found message and stays on step 1 when the order doesn't match", async () => {
    fetchMock.mockReturnValueOnce(json(404, { error: "We couldn't find an order with that order number and email." }));
    render(<ClaimForm />);

    findOrder();

    expect(await screen.findByRole("alert")).toHaveProperty("textContent", expect.stringMatching(/couldn't find/));
    expect(screen.getByLabelText("Order number")).toBeDefined();
    expect(fetchMock).toHaveBeenCalledWith("/api/claims/lookup", expect.objectContaining({
      body: JSON.stringify({ orderNumber: "PIO-100234", email: "customer@example.com" }),
    }));
  });

  it("checks the email format before asking the server", async () => {
    render(<ClaimForm />);
    findOrder("PIO-100234", "not-an-email");
    expect(await screen.findByText("Enter a valid email address.")).toBeDefined();
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("finds the order, lists its products and greys out ones that can't be claimed", async () => {
    fetchMock.mockReturnValueOnce(json(200, { items: ITEMS }));
    render(<ClaimForm />);

    findOrder();

    expect(await screen.findByText("Power Rack")).toBeDefined();
    expect((screen.getByRole("radio", { name: /Flat Bench/ }) as HTMLInputElement).disabled).toBe(true);
    expect(screen.getByText("Warranty has ended")).toBeDefined();
  });

  it("asks how many are affected only when the product's quantity is more than 1", async () => {
    fetchMock.mockReturnValueOnce(json(200, { items: ITEMS }));
    render(<ClaimForm />);
    findOrder();

    fireEvent.click(await screen.findByRole("radio", { name: /Power Rack/ }));
    expect(screen.queryByLabelText("How many are affected?")).toBeNull();

    fireEvent.click(screen.getByRole("radio", { name: /Bumper Plate/ }));
    expect(screen.getByLabelText("How many are affected?")).toBeDefined();
  });

  it("requires a photo unless the issue type is Other", async () => {
    fetchMock.mockReturnValueOnce(json(200, { items: ITEMS }));
    render(<ClaimForm />);
    findOrder();

    fireEvent.click(await screen.findByRole("radio", { name: /Power Rack/ }));
    fireEvent.click(screen.getByRole("radio", { name: "Defect" }));
    fireEvent.change(screen.getByLabelText("Describe the problem"), {
      target: { value: "The weld on the J-hook cracked." },
    });
    fireEvent.click(screen.getByRole("button", { name: "Send claim" }));

    expect(await screen.findByText("Please attach a photo of the problem.")).toBeDefined();
    expect(fetchMock).toHaveBeenCalledTimes(1); // only the lookup

    fireEvent.click(screen.getByRole("radio", { name: "Other" }));
    expect(screen.getByLabelText("Photo (optional)")).toBeDefined();
  });

  it("sends the claim with its photo and shows the reference", async () => {
    fetchMock
      .mockReturnValueOnce(json(200, { items: ITEMS }))
      .mockReturnValueOnce(json(201, { reference: "WC-101501" }));
    render(<ClaimForm />);
    findOrder();

    fireEvent.click(await screen.findByRole("radio", { name: /Power Rack/ }));
    fireEvent.click(screen.getByRole("radio", { name: "Damaged in shipping" }));
    fireEvent.change(screen.getByLabelText("Describe the problem"), {
      target: { value: "Upright arrived bent in the box." },
    });
    const photo = new File(["fake image bytes"], "rack.jpg", { type: "image/jpeg" });
    fireEvent.change(screen.getByLabelText("Photo (required)"), { target: { files: [photo] } });
    fireEvent.click(screen.getByRole("button", { name: "Send claim" }));

    expect(await screen.findByText("WC-101501")).toBeDefined();

    const [url, init] = fetchMock.mock.calls[1];
    expect(url).toBe("/api/claims");
    const sent = init.body as FormData;
    expect(sent.get("orderNumber")).toBe("PIO-100234");
    expect(sent.get("email")).toBe("customer@example.com");
    expect(sent.get("orderLineId")).toBe("11");
    expect(sent.get("issueType")).toBe("damaged_in_shipping");
    expect((sent.get("photo") as File).name).toBe("rack.jpg");
    expect(sent.get("website")).toBe("");
  });

  it("shows the server's message when the claim is refused", async () => {
    fetchMock
      .mockReturnValueOnce(json(200, { items: ITEMS }))
      .mockReturnValueOnce(json(409, { error: "There's already an open claim for this product." }));
    render(<ClaimForm />);
    findOrder();

    fireEvent.click(await screen.findByRole("radio", { name: /Power Rack/ }));
    fireEvent.click(screen.getByRole("radio", { name: "Other" }));
    fireEvent.change(screen.getByLabelText("Describe the problem"), {
      target: { value: "Something else is wrong with it." },
    });
    fireEvent.click(screen.getByRole("button", { name: "Send claim" }));

    await waitFor(() =>
      expect(screen.getByRole("alert").textContent).toMatch(/already an open claim/),
    );
  });
});
