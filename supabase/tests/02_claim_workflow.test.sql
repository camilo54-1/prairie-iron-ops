-- Claim status transitions, role rules, the audit trail and replacement orders.
begin;
\ir fixtures/setup.psql

select plan(35);

-- ---------------------------------------------------------------------------
-- Agent: pick up and triage
-- ---------------------------------------------------------------------------

select tests.as_user('agent_a');

update public.warranty_claims set assigned_to = tests.uid('agent_a')
where id = tests.claim('new unassigned');

select is(
  (select status::text from public.transition_claim(tests.claim('new unassigned'), 'triage')),
  'triage',
  'an agent can move their claim from new to triage'
);

select results_eq(
  format($$ select from_status::text, to_status::text, actor_id from public.claim_events
            where claim_id = %s order by id $$, tests.claim('new unassigned')),
  format($$ values (null::text, 'new'::text, null::uuid), ('new', 'triage', %L::uuid) $$, tests.uid('agent_a')),
  'creation and triage are both logged, triage with the agent as actor'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'approved', 'Looks covered.') $$, tests.claim('triage agent a')),
  '42501', 'only managers and admins can approve, reject or reopen claims',
  'an agent cannot approve a claim'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'rejected', 'Not covered.') $$, tests.claim('triage agent a')),
  '42501', 'only managers and admins can approve, reject or reopen claims',
  'an agent cannot reject a claim'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'approved', 'x') $$, tests.claim('triage agent b')),
  '42501', 'this claim is assigned to someone else',
  'an agent cannot change a claim assigned to another agent'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'triage', 'Customer called back.') $$, tests.claim('closed agent a')),
  '42501', 'only managers and admins can approve, reject or reopen claims',
  'an agent cannot reopen a closed claim'
);

reset role;

-- ---------------------------------------------------------------------------
-- Manager: approve and reject
-- ---------------------------------------------------------------------------

select tests.as_user('manager');

select throws_ok(
  format($$ select public.transition_claim(%s, 'approved') $$, tests.claim('triage agent b')),
  '22023', 'a note is required to approve or reject a claim',
  'approving needs a note'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'closed') $$, tests.claim('triage agent b')),
  '23514', 'invalid claim status transition: triage -> closed',
  'triage cannot go straight to closed'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'new') $$, tests.claim('triage agent b')),
  '23514', 'invalid claim status transition: triage -> new',
  'a claim cannot go back to new'
);

select is(
  (select row(status::text, resolution_note)::text
   from public.transition_claim(tests.claim('triage agent b'), 'approved', 'Covered weld defect.')),
  row('approved', 'Covered weld defect.')::text,
  'a manager can approve a claim; the note becomes the resolution note'
);

select results_eq(
  format($$ select from_status::text, to_status::text, actor_id, note from public.claim_events
            where claim_id = %s order by id desc limit 1 $$, tests.claim('triage agent b')),
  format($$ values ('triage'::text, 'approved'::text, %L::uuid, 'Covered weld defect.'::text) $$, tests.uid('manager')),
  'the approval is logged with the manager and the note'
);

select is(
  (select status::text from public.transition_claim(tests.claim('triage agent a'), 'rejected', 'Damage from misuse.')),
  'rejected',
  'a manager can reject a claim'
);

reset role;

-- ---------------------------------------------------------------------------
-- Closing an approved claim without a replacement
-- ---------------------------------------------------------------------------

select tests.as_user('agent_a');

select throws_ok(
  format($$ select public.transition_claim(%s, 'replacement_shipped') $$, tests.claim('approved agent a')),
  '22023', 'create a replacement order first',
  'replacement_shipped needs a replacement order'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'closed') $$, tests.claim('approved agent a')),
  '23514', 'closing an approved claim without a replacement needs resolution_type refund or repair',
  'closing an approved claim needs a resolution type'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'closed', null, 'replacement') $$, tests.claim('approved agent a')),
  '23514', 'closing an approved claim without a replacement needs resolution_type refund or repair',
  'closing without a replacement cannot claim resolution replacement'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'closed', null, 'refund') $$, tests.claim('triage agent b')),
  '42501', 'this claim is assigned to someone else',
  'agent A cannot close agent B''s claim'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'closed', null, 'refund') $$, tests.claim('triage agent a')),
  '22023', 'resolution_type is only given when closing an approved claim',
  'a rejected claim cannot be closed with a resolution type'
);

select is(
  (select row(status::text, resolution_type, closed_at is not null)::text
   from public.transition_claim(tests.claim('approved agent a'), 'closed', null, 'refund')),
  row('closed', 'refund', true)::text,
  'an approved claim can be closed as a refund; closed_at is set'
);

select is(
  (select status::text from public.transition_claim(tests.claim('triage agent a'), 'closed')),
  'closed',
  'a rejected claim can be closed'
);

reset role;

-- ---------------------------------------------------------------------------
-- Reopening (managers only, reason required, logged)
-- ---------------------------------------------------------------------------

select tests.as_user('manager');

select throws_ok(
  format($$ select public.transition_claim(%s, 'triage') $$, tests.claim('approved agent a')),
  '22023', 'a reason is required to reopen a claim',
  'reopening needs a reason'
);

select throws_ok(
  format($$ select public.transition_claim(%s, 'approved', 'x') $$, tests.claim('approved agent a')),
  '23514', 'invalid claim status transition: closed -> approved',
  'a closed claim can only be reopened to triage'
);

select is(
  (select row(status::text, closed_at, resolution_type)::text
   from public.transition_claim(tests.claim('approved agent a'), 'triage', 'Customer says the refund never arrived.')),
  row('triage', null::timestamptz, null::text)::text,
  'a manager can reopen; closed_at and resolution_type are cleared'
);

select results_eq(
  format($$ select from_status::text, to_status::text, actor_id, note, resolution_type
            from public.claim_events where claim_id = %s order by id desc limit 1 $$,
         tests.claim('approved agent a')),
  format($$ values ('closed'::text, 'triage'::text, %L::uuid,
                    'Customer says the refund never arrived.'::text, 'refund'::text) $$,
         tests.uid('manager')),
  'the reopen is logged with the manager, the reason and the resolution it undid'
);

reset role;

-- ---------------------------------------------------------------------------
-- Replacement flow: order, reserve stock, ship, close
-- ---------------------------------------------------------------------------

select tests.as_user('agent_b');

select is(
  (select row(source, status, subtotal_cents, order_number like 'PIO-R%')::text
   from public.create_replacement_order(tests.claim('triage agent b'))),
  row('replacement', 'paid', 0, true)::text,
  'the assigned agent can create a free replacement order'
);

select is(
  (select resolution_type from public.warranty_claims where id = tests.claim('triage agent b')),
  'replacement',
  'the claim is marked as resolved by replacement'
);

select is(
  (select row(on_hand, reserved)::text from public.inventory i
   join public.products p on p.id = i.product_id where p.sku = 'TST-RACK'),
  row(10, 1)::text,
  'the replacement reserves stock'
);

select throws_ok(
  format($$ select public.create_replacement_order(%s) $$, tests.claim('triage agent b')),
  '22023', 'this claim already has a replacement order',
  'a claim gets only one replacement order'
);

select is(
  (select status::text from public.transition_claim(tests.claim('triage agent b'), 'replacement_shipped')),
  'replacement_shipped',
  'the replacement can be marked shipped'
);

select is(
  (select row(o.status, o.shipped_at is not null)::text
   from public.warranty_claims w join public.orders o on o.id = w.replacement_order_id
   where w.id = tests.claim('triage agent b')),
  row('shipped', true)::text,
  'shipping the claim marks the replacement order shipped'
);

select is(
  (select row(on_hand, reserved)::text from public.inventory i
   join public.products p on p.id = i.product_id where p.sku = 'TST-RACK'),
  row(9, 0)::text,
  'shipping takes the reserved unit out of on_hand'
);

select is(
  (select status::text from public.transition_claim(tests.claim('triage agent b'), 'closed', 'Arrived fine.')),
  'closed',
  'a shipped replacement claim can be closed'
);

select results_eq(
  format($$ select to_status::text from public.claim_events where claim_id = %s order by id $$,
         tests.claim('triage agent b')),
  $$ values ('new'::text), ('triage'), ('approved'), ('replacement_shipped'), ('closed') $$,
  'every status change of the replacement claim is in claim_events, in order'
);

reset role;

-- ---------------------------------------------------------------------------
-- claim_events is append-only, whoever asks
-- ---------------------------------------------------------------------------

select throws_ok(
  $$ update public.claim_events set note = 'edited' $$,
  '42501', 'claim_events is append-only',
  'postgres cannot update claim_events'
);

select throws_ok(
  $$ delete from public.claim_events $$,
  '42501', 'claim_events is append-only',
  'postgres cannot delete claim_events'
);

select tests.as_service();
select throws_ok(
  $$ update public.claim_events set note = 'edited' $$,
  '42501', null,
  'service_role cannot update claim_events'
);
reset role;

select * from finish();
rollback;
