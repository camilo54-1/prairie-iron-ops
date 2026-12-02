-- transition_claim and create_replacement_order are SECURITY DEFINER and
-- executable by every signed-in (authenticated) user. The Supabase security
-- advisor warns about this; docs/SECURITY_NOTES.md records it as an accepted
-- risk. These tests are the evidence: being signed in is not enough. Only
-- active staff get past the first check, and nothing changes when someone
-- else tries.
begin;
\ir fixtures/setup.psql

select plan(16);

-- ---------------------------------------------------------------------------
-- How the functions are defined
-- ---------------------------------------------------------------------------

select ok(
  (select prosecdef from pg_proc
   where oid = 'public.transition_claim(bigint, public.claim_status, text, text)'::regprocedure),
  'transition_claim is security definer (so this file matters)'
);

select ok(
  (select prosecdef from pg_proc
   where oid = 'public.create_replacement_order(bigint, bigint)'::regprocedure),
  'create_replacement_order is security definer (so this file matters)'
);

select ok(
  (select 'search_path=""' = any(proconfig) from pg_proc
   where oid = 'public.transition_claim(bigint, public.claim_status, text, text)'::regprocedure),
  'transition_claim has a fixed, empty search_path'
);

select ok(
  (select 'search_path=""' = any(proconfig) from pg_proc
   where oid = 'public.create_replacement_order(bigint, bigint)'::regprocedure),
  'create_replacement_order has a fixed, empty search_path'
);

select ok(
  not has_function_privilege('public',
    'public.transition_claim(bigint, public.claim_status, text, text)', 'execute')
  and not has_function_privilege('anon',
    'public.transition_claim(bigint, public.claim_status, text, text)', 'execute'),
  'transition_claim is not executable by public or anon'
);

select ok(
  not has_function_privilege('public', 'public.create_replacement_order(bigint, bigint)', 'execute')
  and not has_function_privilege('anon', 'public.create_replacement_order(bigint, bigint)', 'execute'),
  'create_replacement_order is not executable by public or anon'
);

-- Remember the state of the two target claims, to prove nothing changed.
create temporary table before_attempts as
select (select count(*) from public.claim_events
        where claim_id in (tests.claim('new unassigned'), tests.claim('approved agent a'))) as events,
       (select count(*) from public.orders where source = 'replacement') as replacement_orders;

-- ---------------------------------------------------------------------------
-- Signed in, but no staff profile at all
-- ---------------------------------------------------------------------------

select tests.as_user('non_staff');
select throws_ok(
  format($$ select public.transition_claim(%s, 'triage') $$, tests.claim('new unassigned')),
  '42501', 'not an active staff member',
  'a user with no staff profile cannot call transition_claim'
);
select throws_ok(
  format($$ select public.create_replacement_order(%s) $$, tests.claim('approved agent a')),
  '42501', 'not an active staff member',
  'a user with no staff profile cannot call create_replacement_order'
);
reset role;

-- ---------------------------------------------------------------------------
-- A staff member who has been deactivated (the fixture's inactive agent)
-- ---------------------------------------------------------------------------

select tests.as_user('inactive');
select throws_ok(
  format($$ select public.create_replacement_order(%s) $$, tests.claim('approved agent a')),
  '42501', 'not an active staff member',
  'an inactive staff member cannot call create_replacement_order'
);
reset role;

-- Deactivate agent A, who owns 'approved agent a' and could otherwise work
-- both claims, then try exactly what they were allowed to do yesterday.
update public.staff_profiles set active = false where id = tests.uid('agent_a');

select tests.as_user('agent_a');
select throws_ok(
  format($$ select public.transition_claim(%s, 'triage') $$, tests.claim('new unassigned')),
  '42501', 'not an active staff member',
  'a deactivated agent cannot call transition_claim, even on an unassigned claim'
);
select throws_ok(
  format($$ select public.create_replacement_order(%s) $$, tests.claim('approved agent a')),
  '42501', 'not an active staff member',
  'a deactivated agent cannot call create_replacement_order, even on their own claim'
);
reset role;

-- ---------------------------------------------------------------------------
-- Nothing changed
-- ---------------------------------------------------------------------------

select is(
  (select status::text from public.warranty_claims where id = tests.claim('new unassigned')),
  'new',
  'the unassigned claim is still new'
);
select is(
  (select replacement_order_id from public.warranty_claims where id = tests.claim('approved agent a')),
  null,
  'the approved claim still has no replacement order'
);
select is(
  (select count(*) from public.claim_events
   where claim_id in (tests.claim('new unassigned'), tests.claim('approved agent a'))),
  (select events from before_attempts),
  'no claim events were written'
);
select is(
  (select count(*) from public.orders where source = 'replacement'),
  (select replacement_orders from before_attempts),
  'no replacement orders were created'
);

-- ---------------------------------------------------------------------------
-- Control: the refusal was because of the deactivation, nothing else
-- ---------------------------------------------------------------------------

update public.staff_profiles set active = true where id = tests.uid('agent_a');

select tests.as_user('agent_a');
select lives_ok(
  format($$ select public.transition_claim(%s, 'triage') $$, tests.claim('new unassigned')),
  'once reactivated, the same agent can triage the unassigned claim'
);
reset role;

select * from finish();
rollback;
