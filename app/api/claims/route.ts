// POST /api/claims
// Body (multipart form): orderNumber, email, orderLineId, quantity, issueType,
// description, photo (file), website (honeypot, must be empty).
// Creates the claim with the existing submit_warranty_claim() function and
// returns 201 { reference: "WC-..." }.
//
// Order of work, chosen so nothing is stored for a request that will fail:
//   1. size and field checks   2. order check (order number AND email)
//   3. photo check and clean   4. upload   5. submit   6. remove the photo if submit fails

import { NextResponse } from "next/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { claimSchema, photoIsRequired, MAX_PHOTO_BYTES } from "@/lib/claims/schema";
import { cleanPhoto, PhotoError, PHOTO_BUCKET, PHOTO_ERROR_MESSAGES } from "@/lib/claims/photo";
import {
  claimErrorForReason,
  claimErrorFromDb,
  GENERIC_ERROR,
  NOT_FOUND,
  REJECTED,
} from "@/lib/claims/errors";
import type { ClaimableItemRow } from "@/lib/claims/items";
import { errorResponse, logFailure, validationResponse } from "@/lib/claims/respond";

// The photo plus the text fields; anything bigger is refused before it is read.
const MAX_REQUEST_BYTES = MAX_PHOTO_BYTES + 1024 * 1024;

const TOO_LARGE = { status: 413, error: PHOTO_ERROR_MESSAGES.too_large };

export async function POST(request: Request) {
  // 1. Size and field checks -------------------------------------------------
  const declaredSize = Number(request.headers.get("content-length") ?? 0);
  if (declaredSize > MAX_REQUEST_BYTES) return errorResponse(TOO_LARGE);

  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    return errorResponse(REJECTED);
  }

  const text = (name: string) => {
    const value = form.get(name);
    return typeof value === "string" ? value : undefined;
  };

  // A filled-in honeypot means a bot: refuse without saying why.
  if (text("website")) return errorResponse(REJECTED);

  const parsed = claimSchema.safeParse({
    orderNumber: text("orderNumber"),
    email: text("email"),
    orderLineId: text("orderLineId"),
    quantity: text("quantity"),
    issueType: text("issueType"),
    description: text("description"),
    website: text("website"),
  });
  if (!parsed.success) return validationResponse(parsed.error);
  const claim = parsed.data;

  const photoEntry = form.get("photo");
  const photo = photoEntry instanceof File && photoEntry.size > 0 ? photoEntry : null;
  if (!photo && photoIsRequired(claim.issueType)) {
    return errorResponse(
      { status: 400, error: "Please fix the highlighted fields." },
      { photo: [PHOTO_ERROR_MESSAGES.empty] },
    );
  }
  if (photo && photo.size > MAX_PHOTO_BYTES) return errorResponse(TOO_LARGE);

  // 2. Order check: the order number and email must both match --------------
  const supabase = createAdminClient();
  const { data: itemData, error: lookupError } = await supabase.rpc("list_claimable_items", {
    p_order_number: claim.orderNumber,
    p_email: claim.email,
  });
  if (lookupError) {
    logFailure("order check", lookupError);
    return errorResponse(GENERIC_ERROR);
  }
  const items = (itemData ?? []) as ClaimableItemRow[];
  if (items.length === 0) return errorResponse(NOT_FOUND);

  const item = items.find((row) => row.order_line_id === claim.orderLineId);
  if (!item) return errorResponse(claimErrorForReason("line_mismatch"));
  if (!item.claimable) return errorResponse(claimErrorForReason(item.reason));

  // 3 and 4. Photo: check its real type, strip metadata, upload --------------
  let photoPath: string | null = null;
  if (photo) {
    let cleaned;
    try {
      cleaned = await cleanPhoto(new Uint8Array(await photo.arrayBuffer()));
    } catch (error) {
      if (error instanceof PhotoError) {
        return errorResponse(
          { status: error.code === "too_large" ? 413 : 400, error: PHOTO_ERROR_MESSAGES[error.code] },
          { photo: [PHOTO_ERROR_MESSAGES[error.code]] },
        );
      }
      throw error;
    }

    // Our own random name: nothing from the customer ends up in the path.
    photoPath = `claims/${crypto.randomUUID()}.${cleaned.ext}`;
    const { error: uploadError } = await supabase.storage
      .from(PHOTO_BUCKET)
      .upload(photoPath, cleaned.data, { contentType: cleaned.contentType, upsert: false });
    if (uploadError) {
      logFailure("photo upload", { code: uploadError.name });
      return errorResponse(GENERIC_ERROR);
    }
  }

  // 5. Create the claim with the existing database function ------------------
  const { data: reference, error: submitError } = await supabase.rpc("submit_warranty_claim", {
    p_order_number: claim.orderNumber,
    p_email: claim.email,
    p_order_line_id: claim.orderLineId,
    p_quantity: claim.quantity,
    p_description: claim.description,
    p_issue_type: claim.issueType,
    p_photo_path: photoPath,
  });

  if (submitError || typeof reference !== "string") {
    // 6. Don't keep a photo that belongs to no claim.
    if (photoPath) {
      const { error: removeError } = await supabase.storage.from(PHOTO_BUCKET).remove([photoPath]);
      if (removeError) logFailure("photo cleanup", { code: removeError.name });
    }
    const mapped = claimErrorFromDb(submitError);
    if (mapped === GENERIC_ERROR) logFailure("submit", submitError);
    return errorResponse(mapped);
  }

  return NextResponse.json({ reference }, { status: 201 });
}
