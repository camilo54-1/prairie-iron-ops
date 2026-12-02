-- Indexes that queries rely on. If one is dropped or changed by accident,
-- the app still works but gets slow, so check they exist.
begin;

select plan(2);

select has_index(
  'public', 'orders', 'orders_customer_id_placed_at_idx',
  array['customer_id', 'placed_at'],
  'orders has an index on (customer_id, placed_at) for a customer''s orders by date'
);

select has_index(
  'public', 'warranty_claims', 'warranty_claims_order_line_idx',
  array['order_line_id'],
  'warranty_claims has an index on order_line_id for the claims on an item'
);

select * from finish();
rollback;
