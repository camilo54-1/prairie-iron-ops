// The items on an order, as returned by public.list_claimable_items().

export type ClaimableReason = "not_delivered" | "warranty_expired" | "claim_open";

/** One row from the database function (snake_case, as PostgREST returns it). */
export type ClaimableItemRow = {
  order_line_id: number;
  line_no: number;
  product_name: string;
  quantity: number;
  warranty_ends_at: string | null;
  claimable: boolean;
  reason: ClaimableReason | null;
};

/** The same item as sent to the browser. */
export type ClaimableItem = {
  orderLineId: number;
  productName: string;
  quantity: number;
  warrantyEndsAt: string | null;
  claimable: boolean;
  reason: ClaimableReason | null;
};

export function toClaimableItem(row: ClaimableItemRow): ClaimableItem {
  return {
    orderLineId: row.order_line_id,
    productName: row.product_name,
    quantity: row.quantity,
    warrantyEndsAt: row.warranty_ends_at,
    claimable: row.claimable,
    reason: row.reason,
  };
}

export const REASON_LABELS: Record<ClaimableReason, string> = {
  not_delivered: "Not delivered yet",
  warranty_expired: "Warranty has ended",
  claim_open: "A claim is already open",
};
