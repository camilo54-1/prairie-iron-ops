-- Index for "this customer's orders, newest first" (customer pages, claim
-- look-ups, top-customer reports).
--
-- Left out of the first migration on purpose, to measure the difference.
-- Before (local seed, 50k orders): a customer's orders took a full scan of
-- every order plus a sort.
--
-- customer_id comes first so the index also serves any look-up by customer
-- alone, including the foreign key check when a customer row is deleted.
-- placed_at second means the matching orders come out already in date order.
--
-- Note: a plain CREATE INDEX blocks writes to orders while it builds. That is
-- fine locally and on a small table. On a large live table, build it with
-- CREATE INDEX CONCURRENTLY in its own migration instead.

create index orders_customer_id_placed_at_idx
  on public.orders (customer_id, placed_at);
