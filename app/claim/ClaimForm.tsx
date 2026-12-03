"use client";

// The public claim form: 1. find the order, 2. fill in the claim, 3. show the reference.
// The browser checks the same rules as the server for quick feedback; the server decides.

import { useState, type FormEvent } from "react";
import {
  claimSchema,
  ISSUE_TYPE_LABELS,
  ISSUE_TYPES,
  lookupSchema,
  MAX_PHOTO_BYTES,
  photoIsRequired,
  type IssueType,
} from "@/lib/claims/schema";
import { REASON_LABELS, type ClaimableItem } from "@/lib/claims/items";
import { z } from "zod";

type FieldErrors = Record<string, string[] | undefined>;
type Step = "lookup" | "details" | "done";

const inputClass = "w-full rounded border border-current/30 bg-transparent px-3 py-2";
const buttonClass =
  "rounded bg-foreground px-4 py-2 font-medium text-background disabled:cursor-not-allowed disabled:opacity-50";

function FieldError({ id, messages }: { id: string; messages?: string[] }) {
  if (!messages?.length) return null;
  return (
    <p id={id} className="text-sm text-red-600">
      {messages[0]}
    </p>
  );
}

function formatDate(iso: string | null) {
  return iso ? new Date(iso).toLocaleDateString("en-CA", { dateStyle: "medium" }) : null;
}

export default function ClaimForm() {
  const [step, setStep] = useState<Step>("lookup");
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [errors, setErrors] = useState<FieldErrors>({});

  const [orderNumber, setOrderNumber] = useState("");
  const [email, setEmail] = useState("");
  const [items, setItems] = useState<ClaimableItem[]>([]);

  const [orderLineId, setOrderLineId] = useState<number | null>(null);
  const [quantity, setQuantity] = useState(1);
  const [issueType, setIssueType] = useState<IssueType | "">("");
  const [description, setDescription] = useState("");
  const [photo, setPhoto] = useState<File | null>(null);
  const [website, setWebsite] = useState(""); // honeypot

  const [reference, setReference] = useState<string | null>(null);

  const selected = items.find((item) => item.orderLineId === orderLineId) ?? null;

  function showErrors(error: z.ZodError) {
    setErrors(z.flattenError(error).fieldErrors);
    setMessage("Please fix the highlighted fields.");
  }

  async function findOrder(event: FormEvent) {
    event.preventDefault();
    setMessage(null);
    setErrors({});
    const parsed = lookupSchema.safeParse({ orderNumber, email });
    if (!parsed.success) return showErrors(parsed.error);

    setBusy(true);
    try {
      const response = await fetch("/api/claims/lookup", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(parsed.data),
      });
      const body = await response.json();
      if (!response.ok) {
        setErrors(body.fields ?? {});
        setMessage(body.error);
        return;
      }
      setItems(body.items);
      setOrderLineId(null);
      setStep("details");
    } catch {
      setMessage("We couldn't reach the server. Please check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }

  async function submitClaim(event: FormEvent) {
    event.preventDefault();
    setMessage(null);
    setErrors({});

    const parsed = claimSchema.safeParse({
      orderNumber,
      email,
      orderLineId: orderLineId ?? undefined,
      quantity,
      issueType: issueType || undefined,
      description,
      website,
    });
    if (!parsed.success) return showErrors(parsed.error);

    // Quick checks only; the server checks the real file contents.
    if (!photo && photoIsRequired(parsed.data.issueType)) {
      setErrors({ photo: ["Please attach a photo of the problem."] });
      setMessage("Please fix the highlighted fields.");
      return;
    }
    if (photo && photo.size > MAX_PHOTO_BYTES) {
      setErrors({ photo: ["The photo is larger than 5 MB. Please choose a smaller one."] });
      setMessage("Please fix the highlighted fields.");
      return;
    }
    if (photo && !["image/jpeg", "image/png"].includes(photo.type)) {
      setErrors({ photo: ["The photo must be a JPG or PNG image."] });
      setMessage("Please fix the highlighted fields.");
      return;
    }

    const form = new FormData();
    form.set("orderNumber", parsed.data.orderNumber);
    form.set("email", parsed.data.email);
    form.set("orderLineId", String(parsed.data.orderLineId));
    form.set("quantity", String(parsed.data.quantity));
    form.set("issueType", parsed.data.issueType);
    form.set("description", parsed.data.description);
    form.set("website", website);
    if (photo) form.set("photo", photo);

    setBusy(true);
    try {
      const response = await fetch("/api/claims", { method: "POST", body: form });
      const body = await response.json();
      if (!response.ok) {
        setErrors(body.fields ?? {});
        setMessage(body.error);
        return;
      }
      setReference(body.reference);
      setStep("done");
    } catch {
      setMessage("We couldn't reach the server. Please check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }

  if (step === "done" && reference) {
    return (
      <section aria-live="polite" className="space-y-3 rounded border border-current/20 p-6">
        <h2 className="text-xl font-semibold">Thank you. Your claim has been sent.</h2>
        <p>
          Your claim reference is <strong className="font-mono text-lg">{reference}</strong>. Please
          keep it for your records. Our team will review your claim and contact you by email.
        </p>
      </section>
    );
  }

  return (
    <div className="space-y-6">
      {message && (
        <p role="alert" className="rounded border border-red-600/40 bg-red-600/10 px-4 py-3">
          {message}
        </p>
      )}

      {step === "lookup" && (
        <form onSubmit={findOrder} noValidate className="space-y-4">
          <div className="space-y-1">
            <label htmlFor="orderNumber" className="block font-medium">
              Order number
            </label>
            <input
              id="orderNumber"
              name="orderNumber"
              className={inputClass}
              placeholder="PIO-100234"
              autoComplete="off"
              value={orderNumber}
              onChange={(e) => setOrderNumber(e.target.value)}
              aria-invalid={!!errors.orderNumber}
              aria-describedby="orderNumber-error"
            />
            <FieldError id="orderNumber-error" messages={errors.orderNumber} />
          </div>
          <div className="space-y-1">
            <label htmlFor="email" className="block font-medium">
              Email address
            </label>
            <input
              id="email"
              name="email"
              type="email"
              className={inputClass}
              autoComplete="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              aria-invalid={!!errors.email}
              aria-describedby="email-error"
            />
            <FieldError id="email-error" messages={errors.email} />
          </div>
          <button type="submit" className={buttonClass} disabled={busy}>
            {busy ? "Looking up your order…" : "Find my order"}
          </button>
        </form>
      )}

      {step === "details" && (
        <form onSubmit={submitClaim} noValidate className="space-y-6">
          <p className="text-sm">
            Order <strong>{orderNumber.trim().toUpperCase()}</strong>.{" "}
            <button
              type="button"
              className="underline"
              onClick={() => {
                setStep("lookup");
                setMessage(null);
                setErrors({});
              }}
            >
              Use a different order
            </button>
          </p>

          <fieldset className="space-y-2">
            <legend className="font-medium">Which product has the problem?</legend>
            {items.map((item) => (
              <label
                key={item.orderLineId}
                className={`flex items-start gap-3 rounded border border-current/20 p-3 ${
                  item.claimable ? "cursor-pointer" : "cursor-not-allowed opacity-50"
                }`}
              >
                <input
                  type="radio"
                  name="orderLineId"
                  value={item.orderLineId}
                  disabled={!item.claimable}
                  checked={orderLineId === item.orderLineId}
                  onChange={() => {
                    setOrderLineId(item.orderLineId);
                    setQuantity(1);
                  }}
                  className="mt-1"
                />
                <span>
                  <span className="block">
                    {item.productName}
                    {item.quantity > 1 ? ` (×${item.quantity})` : ""}
                  </span>
                  <span className="block text-sm opacity-70">
                    {item.reason
                      ? REASON_LABELS[item.reason]
                      : `Warranty until ${formatDate(item.warrantyEndsAt)}`}
                  </span>
                </span>
              </label>
            ))}
            <FieldError id="orderLineId-error" messages={errors.orderLineId} />
          </fieldset>

          {selected && selected.quantity > 1 && (
            <div className="space-y-1">
              <label htmlFor="quantity" className="block font-medium">
                How many are affected?
              </label>
              <input
                id="quantity"
                name="quantity"
                type="number"
                min={1}
                max={selected.quantity}
                className={`${inputClass} max-w-32`}
                value={quantity}
                onChange={(e) => setQuantity(Number(e.target.value))}
              />
              <FieldError id="quantity-error" messages={errors.quantity} />
            </div>
          )}

          <fieldset className="space-y-2">
            <legend className="font-medium">What went wrong?</legend>
            {ISSUE_TYPES.map((type) => (
              <label key={type} className="flex items-center gap-2">
                <input
                  type="radio"
                  name="issueType"
                  value={type}
                  checked={issueType === type}
                  onChange={() => setIssueType(type)}
                />
                {ISSUE_TYPE_LABELS[type]}
              </label>
            ))}
            <FieldError id="issueType-error" messages={errors.issueType} />
          </fieldset>

          <div className="space-y-1">
            <label htmlFor="description" className="block font-medium">
              Describe the problem
            </label>
            <textarea
              id="description"
              name="description"
              rows={5}
              maxLength={5000}
              className={inputClass}
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              aria-invalid={!!errors.description}
              aria-describedby="description-error"
            />
            <p className="text-sm opacity-70">{description.trim().length} / 5,000 characters (at least 10)</p>
            <FieldError id="description-error" messages={errors.description} />
          </div>

          <div className="space-y-1">
            <label htmlFor="photo" className="block font-medium">
              Photo {issueType === "other" ? "(optional)" : "(required)"}
            </label>
            <input
              id="photo"
              name="photo"
              type="file"
              accept="image/jpeg,image/png"
              onChange={(e) => setPhoto(e.target.files?.[0] ?? null)}
              aria-invalid={!!errors.photo}
              aria-describedby="photo-help photo-error"
            />
            <p id="photo-help" className="text-sm opacity-70">
              One JPG or PNG, up to 5 MB. We remove location and camera details from it.
            </p>
            <FieldError id="photo-error" messages={errors.photo} />
          </div>

          {/* Honeypot: hidden from people and screen readers; bots fill it in. */}
          <div className="hidden" aria-hidden="true">
            <label htmlFor="website">Website</label>
            <input
              id="website"
              name="website"
              tabIndex={-1}
              autoComplete="off"
              value={website}
              onChange={(e) => setWebsite(e.target.value)}
            />
          </div>

          <button type="submit" className={buttonClass} disabled={busy}>
            {busy ? "Sending your claim…" : "Send claim"}
          </button>
        </form>
      )}
    </div>
  );
}
