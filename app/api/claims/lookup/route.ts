// POST /api/claims/lookup
// Body (JSON): { orderNumber, email }
// Returns the items on the order, but ONLY if the order number and email both
// match. Otherwise: 404 with the same message whether the order doesn't exist
// or the email is wrong.

import { NextResponse } from "next/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { lookupSchema } from "@/lib/claims/schema";
import { GENERIC_ERROR, NOT_FOUND, REJECTED } from "@/lib/claims/errors";
import { toClaimableItem, type ClaimableItemRow } from "@/lib/claims/items";
import { errorResponse, logFailure, validationResponse } from "@/lib/claims/respond";

export async function POST(request: Request) {
  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return errorResponse(REJECTED);
  }

  const parsed = lookupSchema.safeParse(body);
  if (!parsed.success) return validationResponse(parsed.error);

  const supabase = createAdminClient();
  const { data, error } = await supabase.rpc("list_claimable_items", {
    p_order_number: parsed.data.orderNumber,
    p_email: parsed.data.email,
  });

  if (error) {
    logFailure("lookup", error);
    return errorResponse(GENERIC_ERROR);
  }

  const rows = (data ?? []) as ClaimableItemRow[];
  if (rows.length === 0) return errorResponse(NOT_FOUND);

  return NextResponse.json({ items: rows.map(toClaimableItem) });
}
