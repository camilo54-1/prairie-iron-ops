// Turns database errors from the claim functions into messages for the customer.
//
// Important: "order not found" and "order number and email don't match" must
// look exactly the same, so nobody can learn which order numbers are real.
// Both use NOT_FOUND below, with the same status and the same body.

export type ClaimError = { status: number; error: string };

export const NOT_FOUND: ClaimError = {
  status: 404,
  error: "We couldn't find an order with that order number and email. Please check both and try again.",
};

export const GENERIC_ERROR: ClaimError = {
  status: 500,
  error: "Something went wrong on our side. Please try again in a few minutes.",
};

export const REJECTED: ClaimError = {
  status: 400,
  error: "We couldn't accept this claim. Please check the form and try again.",
};

/** Messages for the reasons list_claimable_items gives and the hints submit_warranty_claim raises. */
const BY_REASON: Record<string, ClaimError> = {
  order_mismatch: NOT_FOUND,
  line_mismatch: { status: 400, error: "That product isn't on this order. Please choose one from the list." },
  not_delivered: {
    status: 409,
    error: "This order hasn't been delivered yet. You can make a claim once it arrives.",
  },
  warranty_expired: { status: 409, error: "The warranty for this product has ended." },
  bad_quantity: { status: 400, error: "The number affected can't be more than you ordered." },
  claim_open: {
    status: 409,
    error: "There's already an open claim for this product. We'll be in touch about it.",
  },
  bad_issue_type: { status: 400, error: "Please choose the type of issue." },
  photo_required: { status: 400, error: "Please attach a photo of the problem." },
  photo_missing: GENERIC_ERROR,
};

export function claimErrorForReason(reason: string | null | undefined): ClaimError {
  return (reason && BY_REASON[reason]) || GENERIC_ERROR;
}

type DbError = { code?: string; hint?: string | null; message?: string } | null | undefined;

/** Maps an error from supabase.rpc(...) to a customer message. Unknown errors get a generic one. */
export function claimErrorFromDb(error: DbError): ClaimError {
  if (!error) return GENERIC_ERROR;
  if (error.code === "P0001" && error.hint) return claimErrorForReason(error.hint);
  // Two submissions for the same product at the same moment: the database's
  // one-open-claim-per-item index stops the second one.
  if (error.code === "23505" && error.message?.includes("warranty_claims_one_open_per_line_key")) {
    return claimErrorForReason("claim_open");
  }
  return GENERIC_ERROR;
}
