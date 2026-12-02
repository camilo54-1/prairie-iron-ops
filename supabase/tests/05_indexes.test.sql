-- Indexes that queries rely on. If one is dropped or changed by accident,
-- the app still works but gets slow, so check they exist.
begin;

select plan(1);

select has_index(
  'public', 'orders', 'orders_customer_id_placed_at_idx',
  array['customer_id', 'placed_at'],
  'orders has an index on (customer_id, placed_at) for a customer''s orders by date'
);

select * from finish();
rollback;
