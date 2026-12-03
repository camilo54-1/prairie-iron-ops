// Shared fakes for the claim route tests. Not a route file (no route.ts name).

import { vi } from "vitest";
import type { ClaimableItemRow } from "@/lib/claims/items";

export const ITEMS: ClaimableItemRow[] = [
  {
    order_line_id: 11,
    line_no: 1,
    product_name: "Power Rack",
    quantity: 1,
    warranty_ends_at: "2030-01-01T00:00:00Z",
    claimable: true,
    reason: null,
  },
  {
    order_line_id: 12,
    line_no: 2,
    product_name: "Bumper Plate",
    quantity: 4,
    warranty_ends_at: "2020-01-01T00:00:00Z",
    claimable: false,
    reason: "warranty_expired",
  },
];

type RpcResult = { data: unknown; error: { code?: string; hint?: string; message?: string } | null };

/**
 * A fake admin Supabase client. `lookup` is what list_claimable_items returns
 * and `submit` what submit_warranty_claim returns. Records every call.
 */
export function fakeAdminClient({
  lookup = { data: ITEMS, error: null } as RpcResult,
  submit = { data: "WC-101501", error: null } as RpcResult,
  upload = { error: null as { name: string } | null },
} = {}) {
  const rpc = vi.fn<(name: string, args?: Record<string, unknown>) => Promise<RpcResult>>(async (name) =>
    name === "list_claimable_items" ? lookup : submit,
  );
  const uploadFn = vi.fn(async () => upload);
  const remove = vi.fn(async () => ({ error: null }));
  const from = vi.fn(() => ({ upload: uploadFn, remove }));
  return { client: { rpc, storage: { from } }, rpc, upload: uploadFn, remove, from };
}
