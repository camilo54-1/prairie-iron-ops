-- public.list_claimable_items(): the items on an order, for the public claim form.
-- It must return rows ONLY when the order number AND the email both match.
begin;
\ir fixtures/setup.psql

select plan(19);

-- A second customer with their own delivered order, to prove orders and emails
-- are never mixed between customers.
insert into public.customers (email, full_name, province)
values ('other-customer@example.com', 'Other Customer', 'AB');

insert into public.orders (order_number, source, shopify_order_id, customer_id, warehouse_id,
                           status, subtotal_cents, placed_at, shipped_at, delivered_at)
select 'TST-000003', 'shopify', 9900000003, c.id, w.id, 'delivered', 0,
       now() - interval '20 days', now() - interval '18 days', now() - interval '15 days'
from public.customers c, public.warehouses w
where c.email = 'other-customer@example.com' and w.code = 'TST';

insert into public.order_lines (order_id, line_no, product_id, quantity, unit_price_cents)
select o.id, 1, p.id, 1, p.unit_price_cents
from public.orders o, public.products p
where o.order_number = 'TST-000003' and p.sku = 'TST-RACK';

-- ---------------------------------------------------------------------------
-- Structure and who may call it
-- ---------------------------------------------------------------------------

select ok(
  (select prosecdef from pg_proc where oid = 'public.list_claimable_items(text, text)'::regprocedure),
  'list_claimable_items is security definer'
);

select ok(
  (select proconfig from pg_proc where oid = 'public.list_claimable_items(text, text)'::regprocedure)
    @> array['search_path=""'],
  'list_claimable_items has a fixed, empty search_path'
);

select is(
  pg_get_function_result('public.list_claimable_items(text, text)'::regprocedure),
  'TABLE(order_line_id bigint, line_no smallint, product_name text, quantity integer, warranty_ends_at timestamp with time zone, claimable boolean, reason text)',
  'it returns item details only: no prices, emails or other customer data'
);

select ok(
  not has_function_privilege('anon', 'public.list_claimable_items(text, text)', 'execute'),
  'anon cannot execute list_claimable_items'
);

select ok(
  not has_function_privilege('authenticated', 'public.list_claimable_items(text, text)', 'execute'),
  'authenticated cannot execute list_claimable_items'
);

select ok(
  has_function_privilege('service_role', 'public.list_claimable_items(text, text)', 'execute'),
  'service_role can execute list_claimable_items'
);

select tests.as_user('admin');
select throws_ok(
  $$ select * from public.list_claimable_items('TST-000001', 'fixture-customer@example.com') $$,
  '42501', null,
  'even an admin cannot call list_claimable_items'
);
reset role;

-- ---------------------------------------------------------------------------
-- Rows only when BOTH match
-- ---------------------------------------------------------------------------

select tests.as_service();

select results_eq(
  $$ select order_line_id from public.list_claimable_items('TST-000001', 'fixture-customer@example.com') $$,
  $$ select tests.line('TST-000001', n) from generate_series(1, 8) as n $$,
  'order number and email match: every line of that order, and only that order, in line order'
);

select is(
  (select count(*)::int from public.list_claimable_items('  tst-000001 ', ' Fixture-Customer@EXAMPLE.com  ')),
  8,
  'matching ignores case and surrounding spaces'
);

select is(
  (select count(*)::int from public.list_claimable_items('TST-000001', 'someone-else@example.com')),
  0,
  'wrong email: no rows'
);

select is(
  (select count(*)::int from public.list_claimable_items('TST-999999', 'fixture-customer@example.com')),
  0,
  'unknown order number: no rows (the same as a wrong email)'
);

select is(
  (select count(*)::int from public.list_claimable_items('TST-000001', 'other-customer@example.com')),
  0,
  'another real customer''s email on this order: no rows'
);

select is(
  (select count(*)::int from public.list_claimable_items('TST-000003', 'fixture-customer@example.com')),
  0,
  'this customer''s email on another customer''s order: no rows'
);

select is(
  (select count(*)::int from public.list_claimable_items('', '')),
  0,
  'blank order number and email: no rows'
);

select is(
  (select count(*)::int from public.list_claimable_items(null, null)),
  0,
  'missing order number and email: no rows'
);

select results_eq(
  $$ select order_line_id from public.list_claimable_items('TST-000003', 'other-customer@example.com') $$,
  $$ values (tests.line('TST-000003', 1)) $$,
  'the other customer, with their own order and email, sees only their own line'
);

-- ---------------------------------------------------------------------------
-- Which items can be claimed (the same rules as submit_warranty_claim)
-- ---------------------------------------------------------------------------

select results_eq(
  $$ select line_no::int, claimable, reason
     from public.list_claimable_items('TST-000001', 'fixture-customer@example.com') $$,
  $$ values (1, true,  null::text),
            (2, true,  null::text),
            (3, false, 'warranty_expired'),
            (4, false, 'claim_open'),
            (5, false, 'claim_open'),
            (6, false, 'claim_open'),
            (7, false, 'claim_open'),
            (8, true,  null::text) $$,
  'expired warranty and open claims are flagged; a closed claim''s item can be claimed again'
);

select results_eq(
  $$ select claimable, reason, warranty_ends_at
     from public.list_claimable_items('TST-000002', 'fixture-customer@example.com') $$,
  $$ values (false, 'not_delivered'::text, null::timestamptz) $$,
  'items on an order that has not been delivered are flagged, with no warranty end date'
);

select ok(
  (select bool_and(warranty_ends_at > now())
   from public.list_claimable_items('TST-000001', 'fixture-customer@example.com')
   where claimable),
  'claimable items have a warranty end date in the future'
);

reset role;

select * from finish();
rollback;
