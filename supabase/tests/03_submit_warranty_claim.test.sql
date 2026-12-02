-- public.submit_warranty_claim(): the function behind the server-side claim route.
begin;
\ir fixtures/setup.psql

select plan(14);

select tests.as_service();

-- ---------------------------------------------------------------------------
-- Rejections
-- ---------------------------------------------------------------------------

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'someone-else@example.com', %s, 1, 'The weld cracked.') $$,
         tests.line('TST-000001', 1)),
  'P0001', 'order number and email do not match',
  'a wrong email is rejected'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-999999', 'fixture-customer@example.com', %s, 1, 'The weld cracked.') $$,
         tests.line('TST-000001', 1)),
  'P0001', 'order number and email do not match',
  'an unknown order number gives the same error as a wrong email'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', %s, 1, 'The weld cracked.') $$,
         tests.line('TST-000002', 1)),
  'P0001', 'that item is not on this order',
  'a line from a different order is rejected'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000002', 'fixture-customer@example.com', %s, 1, 'The weld cracked.') $$,
         tests.line('TST-000002', 1)),
  'P0001', 'the order has not been delivered',
  'an order that has not been delivered is rejected'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', %s, 1, 'The coating split.') $$,
         tests.line('TST-000001', 3)),
  'P0001', 'the warranty period for this item has ended',
  'an item past its warranty period is rejected'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', %s, 3, 'The weld cracked.') $$,
         tests.line('TST-000001', 1)),
  'P0001', 'quantity must be between 1 and 2',
  'claiming more units than were bought is rejected'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', %s, 1, 'Short') $$,
         tests.line('TST-000001', 1)),
  '23514', null,
  'a description under 10 characters is rejected'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', %s, 1, 'The weld cracked.') $$,
         tests.line('TST-000001', 5)),
  'P0001', 'an open claim already exists for this item',
  'a second open claim on the same item is rejected'
);

-- ---------------------------------------------------------------------------
-- A valid claim
-- ---------------------------------------------------------------------------

select matches(
  public.submit_warranty_claim(' tst-000001 ', ' Fixture-Customer@Example.com ',
                               tests.line('TST-000001', 1), 2, 'The upright weld cracked during squats.'),
  '^WC-[0-9]+$',
  'a valid claim returns a claim number (order number and email are trimmed and case-insensitive)'
);

select is(
  (select row(status::text, contact_email, quantity_affected, assigned_to)::text
   from public.warranty_claims where order_line_id = tests.line('TST-000001', 1)),
  row('new', 'fixture-customer@example.com', 2, null::uuid)::text,
  'the claim is stored as new and unassigned, with the email lowercased'
);

select results_eq(
  format($$ select from_status::text, to_status::text, actor_id from public.claim_events
            where claim_id = (select id from public.warranty_claims where order_line_id = %s) $$,
         tests.line('TST-000001', 1)),
  $$ values (null::text, 'new'::text, null::uuid) $$,
  'submission is logged as a new event with no staff actor'
);

select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', %s, 1, 'Another problem now.') $$,
         tests.line('TST-000001', 1)),
  'P0001', 'an open claim already exists for this item',
  'submitting again for the same item is rejected while the first claim is open'
);

reset role;

-- ---------------------------------------------------------------------------
-- Only the service role may call it
-- ---------------------------------------------------------------------------

select tests.as_user('admin');
select throws_ok(
  format($$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', %s, 1, 'The weld cracked.') $$,
         tests.line('TST-000001', 2)),
  '42501', 'permission denied for function submit_warranty_claim',
  'even an admin cannot call submit_warranty_claim'
);
reset role;

select tests.as_service();
select throws_ok(
  $$ insert into public.warranty_claims (order_id, order_line_id, quantity_affected, contact_email, description)
     values (1, 1, 1, 'x@example.com', 'Direct insert attempt.') $$,
  '42501', null,
  'service_role cannot insert claims directly, only through the function'
);
reset role;

select * from finish();
rollback;
