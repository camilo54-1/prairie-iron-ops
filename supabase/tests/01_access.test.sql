-- Who can see and change what: RLS, grants, anon, non-staff and agents.
begin;
\ir fixtures/setup.psql

select plan(36);

-- ---------------------------------------------------------------------------
-- Structure
-- ---------------------------------------------------------------------------

select is(
  array(select relname::text from pg_class
        where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity
        order by 1),
  '{}'::text[],
  'RLS is enabled on every table in public'
);

select is(
  (select count(*)::int from information_schema.role_table_grants
   where grantee = 'anon' and table_schema = 'public'),
  0,
  'anon has no privileges on any table'
);

select is(
  array(select n.nspname || '.' || p.proname from pg_proc p
        join pg_namespace n on n.oid = p.pronamespace
        where n.nspname in ('public', 'private')
          and has_function_privilege('anon', p.oid, 'execute')
        order by 1),
  '{}'::text[],
  'anon cannot execute any function in public or private'
);

select ok(
  not has_function_privilege('authenticated',
    'public.submit_warranty_claim(text, text, bigint, integer, text, text, text)', 'execute'),
  'authenticated cannot execute submit_warranty_claim'
);

select ok(
  has_function_privilege('service_role',
    'public.submit_warranty_claim(text, text, bigint, integer, text, text, text)', 'execute'),
  'service_role can execute submit_warranty_claim'
);

select ok(
  not has_function_privilege('service_role',
    'public.transition_claim(bigint, public.claim_status, text, text)', 'execute'),
  'service_role cannot execute transition_claim'
);

-- ---------------------------------------------------------------------------
-- anon: denied everywhere
-- ---------------------------------------------------------------------------

select tests.as_anon();

select throws_ok($$ select 1 from public.warehouses $$,      '42501', null, 'anon cannot read warehouses');
select throws_ok($$ select 1 from public.products $$,        '42501', null, 'anon cannot read products');
select throws_ok($$ select 1 from public.inventory $$,       '42501', null, 'anon cannot read inventory');
select throws_ok($$ select 1 from public.customers $$,       '42501', null, 'anon cannot read customers');
select throws_ok($$ select 1 from public.staff_profiles $$,  '42501', null, 'anon cannot read staff_profiles');
select throws_ok($$ select 1 from public.orders $$,          '42501', null, 'anon cannot read orders');
select throws_ok($$ select 1 from public.order_lines $$,     '42501', null, 'anon cannot read order_lines');
select throws_ok($$ select 1 from public.warranty_claims $$, '42501', null, 'anon cannot read warranty_claims');
select throws_ok($$ select 1 from public.claim_events $$,    '42501', null, 'anon cannot read claim_events');
select throws_ok(
  $$ select public.submit_warranty_claim('TST-000001', 'fixture-customer@example.com', 1, 1, 'Anonymous attempt.', 'other', null) $$,
  '42501', null, 'anon cannot call submit_warranty_claim'
);

reset role;

-- ---------------------------------------------------------------------------
-- Logged in without an active staff profile: sees nothing
-- ---------------------------------------------------------------------------

select tests.as_user('non_staff');
select is((select count(*)::int from public.warranty_claims), 0, 'a user with no staff profile sees no claims');
select is((select count(*)::int from public.orders),          0, 'a user with no staff profile sees no orders');
select is((select count(*)::int from public.customers),       0, 'a user with no staff profile sees no customers');
select is((select count(*)::int from public.staff_profiles),  0, 'a user with no staff profile sees no staff');
reset role;

select tests.as_user('inactive');
select is((select count(*)::int from public.warranty_claims), 0, 'an inactive staff member sees no claims');
select throws_ok(
  format($$ select public.transition_claim(%s, 'triage') $$, tests.claim('new unassigned')),
  '42501', 'not an active staff member', 'an inactive staff member cannot change claims'
);
reset role;

-- ---------------------------------------------------------------------------
-- Agents: read everything, change little
-- ---------------------------------------------------------------------------

select tests.as_user('agent_a');

select is((select count(*) from public.warranty_claims), tests.total_rows('warranty_claims'),
  'an agent sees every claim');
select is((select count(*) from public.claim_events), tests.total_rows('claim_events'),
  'an agent sees every claim event');

select throws_ok(
  format($$ update public.warranty_claims set status = 'triage' where id = %s $$, tests.claim('new unassigned')),
  '42501', null, 'an agent cannot update status directly (column not granted)'
);
select throws_ok(
  format($$ insert into public.claim_events (claim_id, to_status) values (%s, 'closed') $$, tests.claim('new unassigned')),
  '42501', null, 'an agent cannot insert claim events'
);
select throws_ok(
  $$ update public.orders set status = 'cancelled' where order_number = 'TST-000001' $$,
  '42501', null, 'an agent cannot edit orders'
);
-- RLS filters out rows the user may not update, so these change 0 rows
-- instead of raising an error.
with u as (
  update public.products set unit_price_cents = 1 where sku = 'TST-RACK' returning 1
)
select is(count(*)::int, 0, 'an agent cannot edit products') from u;

with u as (
  update public.staff_profiles set role = 'admin' where id = tests.uid('agent_a') returning 1
)
select is(count(*)::int, 0, 'an agent cannot promote themselves') from u;

with u as (
  update public.warranty_claims set resolution_note = 'Not mine.'
  where id = tests.claim('triage agent b') returning 1
)
select is(count(*)::int, 0, 'an agent cannot update a claim assigned to another agent') from u;

select throws_ok(
  format($$ update public.warranty_claims set assigned_to = %L where id = %s $$,
         tests.uid('agent_b'), tests.claim('new unassigned')),
  '42501', 'new row violates row-level security policy for table "warranty_claims"',
  'an agent cannot assign an unassigned claim to someone else'
);

with u as (
  update public.warranty_claims set assigned_to = tests.uid('agent_a')
  where id = tests.claim('new unassigned') returning 1
)
select is(count(*)::int, 1, 'an agent can take an unassigned claim') from u;

reset role;

-- ---------------------------------------------------------------------------
-- Managers and admins
-- ---------------------------------------------------------------------------

select tests.as_user('manager');
with u as (
  update public.products set unit_price_cents = 99900 where sku = 'TST-RACK' returning 1
)
select is(count(*)::int, 1, 'a manager can edit products') from u;
with u as (
  update public.staff_profiles set full_name = 'Renamed' where id = tests.uid('agent_a') returning 1
)
select is(count(*)::int, 0, 'a manager cannot edit staff profiles') from u;
reset role;

select tests.as_user('admin');
with u as (
  update public.staff_profiles set full_name = 'Fixture Agent A (renamed)'
  where id = tests.uid('agent_a') returning 1
)
select is(count(*)::int, 1, 'an admin can edit staff profiles') from u;
reset role;

-- The last active admin cannot be demoted. Deactivate any other admins first
-- (for example the ones from seed.sql), leaving only the fixture admin.
update public.staff_profiles set active = false where role = 'admin' and id <> tests.uid('admin');

select tests.as_user('admin');
select throws_ok(
  $$ update public.staff_profiles set role = 'manager' where id = tests.uid('admin') $$,
  '23514', 'cannot demote or deactivate the last active admin',
  'the last active admin cannot be demoted'
);
reset role;

select * from finish();
rollback;
