-- Index for "the claims on this item" (warranty_claims.order_line_id).
--
-- Flagged by the Supabase performance advisor as an unindexed foreign key.
-- Real queries filter on it: the claim-rate definitions in
-- docs/DATA_DICTIONARY.md and sql/queries/03_claim_rate_by_product.sql check
-- `where w.order_line_id = ol.id` for every delivered item, and the app will
-- show the claims for each item on an order. The existing unique index on
-- this column only covers open claims, so it can't answer questions about
-- rejected or closed ones.
--
-- The two other unindexed foreign keys the advisor flagged are left alone on
-- purpose; see docs/PERFORMANCE_NOTES.md.

create index warranty_claims_order_line_idx
  on public.warranty_claims (order_line_id);
