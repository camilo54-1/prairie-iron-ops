-- Prairie Iron Ops: fake local development data.
--
-- LOCAL ONLY. Loaded by `npx supabase db reset` against the local stack.
-- Every name, email and number here is made up. All emails use example.com.
--
-- Volumes: 2 warehouses, 60 products, 5,000 customers, 50,000 orders over the
-- last two years, ~120,000 order lines, 1,500 warranty claims with their
-- claim_events history, 6 staff users.
--
-- The random generator is seeded, so every reset produces the same data
-- (dates are relative to the moment of the reset).

select setseed(0.42);

-- ---------------------------------------------------------------------------
-- Staff users (Supabase Auth + staff_profiles)
-- ---------------------------------------------------------------------------
-- The six local staff accounts have NO password. To sign in locally, request a
-- magic link for one of the emails below (from the app's sign-in page, or
-- Supabase Studio > Authentication > Users > "Send magic link") and open it
-- from the local Mailpit inbox at http://127.0.0.1:54324. No email leaves
-- your machine.
--
--   admin@example.com     admin
--   manager1@example.com  manager   manager2@example.com  manager
--   agent1@example.com    agent     agent2@example.com    agent
--   agent3@example.com    agent

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change
)
select
  '00000000-0000-0000-0000-000000000000',
  s.id, 'authenticated', 'authenticated', s.email,
  null,   -- no password: magic links only
  now(),
  '{"provider":"email","providers":["email"]}'::jsonb,
  jsonb_build_object('full_name', s.full_name),
  now(), now(), '', '', '', ''
from (values
  ('00000000-0000-4000-8000-000000000001'::uuid, 'admin@example.com',    'Morgan Lee'),
  ('00000000-0000-4000-8000-000000000002'::uuid, 'manager1@example.com', 'Priya Shah'),
  ('00000000-0000-4000-8000-000000000003'::uuid, 'manager2@example.com', 'Daniel Okafor'),
  ('00000000-0000-4000-8000-000000000004'::uuid, 'agent1@example.com',   'Sam Tremblay'),
  ('00000000-0000-4000-8000-000000000005'::uuid, 'agent2@example.com',   'Jordan Cardinal'),
  ('00000000-0000-4000-8000-000000000006'::uuid, 'agent3@example.com',   'Riley Chen')
) as s (id, email, full_name);

insert into auth.identities (user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
select u.id, u.id::text, 'email',
       jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true),
       now(), now(), now()
from auth.users u
where u.email like '%@example.com';

-- ---------------------------------------------------------------------------
-- Warehouses
-- ---------------------------------------------------------------------------

insert into public.warehouses (code, name, province, timezone) values
  ('YYC', 'Calgary', 'AB', 'America/Edmonton'),
  ('YTO', 'Toronto', 'ON', 'America/Toronto');

insert into public.staff_profiles (id, full_name, role, home_warehouse_id)
select u.id, u.raw_user_meta_data ->> 'full_name', r.role,
       (select id from public.warehouses where code = r.warehouse)
from auth.users u
join (values
  ('admin@example.com',    'admin',   'YYC'),
  ('manager1@example.com', 'manager', 'YYC'),
  ('manager2@example.com', 'manager', 'YTO'),
  ('agent1@example.com',   'agent',   'YYC'),
  ('agent2@example.com',   'agent',   'YTO'),
  ('agent3@example.com',   'agent',   'YTO')
) as r (email, role, warehouse) on r.email = u.email;

-- ---------------------------------------------------------------------------
-- Products: 15 per category
-- ---------------------------------------------------------------------------

insert into public.products (sku, name, category, description, unit_price_cents, weight_kg, warranty_months)
select
  c.sku_prefix || '-' || lpad(g::text, 3, '0'),
  (array['Classic','Pro','Elite','Compact','Heavy','Garage','Club','Comp','Studio',
         'Titan','Summit','Chinook','Foothills','Badlands','Northern'])[g] || ' ' || c.label,
  c.category,
  'Fake catalogue item for local development.',
  (floor((c.min_cents + random() * (c.max_cents - c.min_cents)) / 100) * 100 - 1)::int,
  round((c.min_kg + random() * (c.max_kg - c.min_kg))::numeric, 2),
  c.warranty_months
from (values
  ('rack',    'RK', 'Power Rack', 60000, 250000,  60.0, 180.0, 120),
  ('barbell', 'BB', 'Barbell',    25000,  70000,  15.0,  20.0,  60),
  ('plate',   'PL', 'Plate Pair',  4000,  40000,   5.0,  50.0,  24),
  ('bench',   'BN', 'Bench',      20000,  90000,  20.0,  60.0,  36)
) as c (category, sku_prefix, label, min_cents, max_cents, min_kg, max_kg, warranty_months)
cross join generate_series(1, 15) as g;

-- Inventory for every product at both warehouses; some rows start below the reorder point.
insert into public.inventory (product_id, warehouse_id, on_hand, reserved, reorder_point)
select p.id, w.id, s.on_hand, least(s.on_hand, floor(random() * 4)::int), 5 + floor(random() * 16)::int
from public.products p
cross join public.warehouses w
cross join lateral (
  -- References p and w so it is evaluated per row, not once.
  select case when random() < 0.15 then floor(random() * 12)::int    -- low stock
              else 60 + floor(random() * 140)::int end + 0 * (p.id + w.id) as on_hand
) s;

-- ---------------------------------------------------------------------------
-- Customers
-- ---------------------------------------------------------------------------

insert into public.customers (shopify_customer_id, email, full_name, phone, province, created_at)
select
  7000000000 + g,
  'customer' || lpad(g::text, 5, '0') || '@example.com',
  (array['Alex','Taylor','Jordan','Casey','Morgan','Riley','Jamie','Avery','Quinn','Rowan',
         'Sasha','Emerson','Harper','Logan','Drew','Kai','Reese','Parker','Skyler','Dakota'])
    [1 + floor(random() * 20)::int]
  || ' ' ||
  (array['Smith','Martin','Roy','Wilson','MacDonald','Gagnon','Thompson','Leblanc','Campbell','Anderson',
         'Lee','Brown','Singh','Nguyen','Patel','Clark','Wong','Bouchard','Kowalski','Fraser'])
    [1 + floor(random() * 20)::int],
  '+1 555 01' || lpad((g % 100)::text, 2, '0'),
  (array['AB','AB','AB','BC','BC','SK','MB','ON','ON','ON','ON','ON','QC','NS','NB'])
    [1 + floor(random() * 15)::int],
  now() - interval '760 days' + random() * interval '30 days'
from generate_series(1, 5000) as g;

-- ---------------------------------------------------------------------------
-- Orders: 50,000 over the last 730 days, numbered in date order
-- ---------------------------------------------------------------------------

insert into public.orders (
  order_number, source, shopify_order_id, customer_id, warehouse_id, status,
  subtotal_cents, placed_at, shipped_at, delivered_at
)
with cust as (
  select array_agg(id order by id) as ids, array_agg(province order by id) as provs
  from public.customers
),
wh as (
  select max(id) filter (where code = 'YYC') as yyc, max(id) filter (where code = 'YTO') as yto
  from public.warehouses
),
base as (
  select g,
         now() - interval '730 days' * (1 - (g - random()) / 50000.0) as placed_at,
         random() as r_customer, random() as r_status,
         interval '1 day' * (1 + random() * 2) as to_ship,
         interval '1 day' * (2 + random() * 5) as to_deliver
  from generate_series(1, 50000) as g
)
select
  'PIO-' || (100000 + b.g),
  'shopify',
  5500000000 + b.g,
  cust.ids[1 + floor(b.r_customer * cardinality(cust.ids))::int],
  case when cust.provs[1 + floor(b.r_customer * cardinality(cust.ids))::int] in ('AB','BC','SK','MB','NT','YT','NU')
       then wh.yyc else wh.yto end,
  s.status,
  0,
  b.placed_at,
  case when s.status in ('shipped','delivered','refunded') then b.placed_at + b.to_ship end,
  case when s.status in ('delivered','refunded') then b.placed_at + b.to_ship + b.to_deliver end
from base b
cross join cust
cross join wh
cross join lateral (
  select case
    when b.placed_at > now() - interval '4 days'  then case when b.r_status < 0.3 then 'pending' else 'paid' end
    when b.placed_at > now() - interval '12 days' then case when b.r_status < 0.05 then 'cancelled' else 'shipped' end
    when b.r_status < 0.04 then 'cancelled'
    when b.r_status < 0.07 then 'refunded'
    else 'delivered'
  end as status
) s;

-- ---------------------------------------------------------------------------
-- Order lines: 1-4 per order (average ~2.4). 15% sold at a 10% discount, so
-- unit_price_cents (price paid) differs from the current list price.
-- ---------------------------------------------------------------------------

insert into public.order_lines (order_id, line_no, product_id, quantity, unit_price_cents)
with prod as (
  select array_agg(id order by id) as ids,
         array_agg(unit_price_cents order by id) as prices,
         array_agg(category order by id) as cats
  from public.products
),
o as (
  select id, random() as r from public.orders where source = 'shopify'
),
lines as (
  select o.id as order_id, n.line_no,
         1 + floor(random() * 60)::int as pi,
         random() as r_qty, random() as r_discount
  from o
  cross join lateral generate_series(
    1, case when o.r < 0.25 then 1 when o.r < 0.55 then 2 when o.r < 0.80 then 3 else 4 end
  ) as n (line_no)
)
select l.order_id, l.line_no, prod.ids[l.pi],
       case when prod.cats[l.pi] = 'plate' then 1 + floor(l.r_qty * 4)::int
            when l.r_qty < 0.1 then 2
            else 1 end,
       case when l.r_discount < 0.15 then round(prod.prices[l.pi] * 0.9)::int
            else prod.prices[l.pi] end
from lines l
cross join prod;

-- Order totals: tax by the customer's province, free shipping from $500.
update public.orders o
set subtotal_cents = t.subtotal,
    tax_cents = round(t.subtotal * case c.province
                  when 'ON' then 0.13 when 'NS' then 0.14 when 'NB' then 0.15
                  when 'QC' then 0.14975 when 'BC' then 0.12 when 'MB' then 0.12
                  when 'SK' then 0.11 else 0.05 end)::int,
    shipping_cents = case when t.subtotal >= 50000 then 0 else 2500 end
from (
  select order_id, sum(quantity * unit_price_cents)::int as subtotal
  from public.order_lines group by order_id
) t,
public.customers c
where o.id = t.order_id and c.id = o.customer_id;

-- ---------------------------------------------------------------------------
-- Warranty claims: 1,500 on delivered orders, submitted within the warranty
-- period. Inserted as 'new' (the trigger logs the first event, actor = customer).
-- ---------------------------------------------------------------------------

insert into public.warranty_claims (order_id, order_line_id, quantity_affected, contact_email, description, submitted_at, issue_type)
with candidates as (
  select ol.id as line_id, ol.order_id, ol.quantity, o.delivered_at, c.email, p.category,
         least(now() - interval '1 hour', o.delivered_at + make_interval(months => p.warranty_months)) as window_end
  from public.order_lines ol
  join public.orders o on o.id = ol.order_id
  join public.customers c on c.id = o.customer_id
  join public.products p on p.id = ol.product_id
  where o.source = 'shopify' and o.status = 'delivered'
),
picked as (
  select * from candidates order by random() limit 1500
)
select order_id, line_id,
       1 + floor(random() * quantity)::int,
       email,
       (case category
          when 'rack' then array[
            'Weld on the J-hook bracket cracked during normal use.',
            'Upright arrived bent and the safety pins will not seat.',
            'Powder coat is flaking off the uprights after a few weeks.']
          when 'barbell' then array[
            'Sleeve stopped spinning freely and makes a grinding noise.',
            'Bar has a visible bend after deadlifts well under the rated load.',
            'Knurling is wearing unevenly and the finish is peeling.']
          when 'plate' then array[
            'Rubber coating split around the steel insert.',
            'Plate weighs noticeably less than its stamped weight.',
            'Centre insert came loose and rattles on the sleeve.']
          else array[
            'Seat pad tore along the seam.',
            'Adjustment pin jammed and the backrest will not lock.',
            'Frame wobbles; a weld at the front foot is cracked.']
        end)[1 + floor(random() * 3)::int],
       delivered_at + random() * (window_end - delivered_at),
       -- Taken from the line id, not random(), so the rest of the seeded data is unchanged.
       -- Seeded claims have no photo.
       (array['defect', 'damaged_in_shipping', 'missing_parts', 'other'])[1 + (line_id % 4)::int]
from picked
order by 6;

-- ---------------------------------------------------------------------------
-- Walk claims through real transitions, acting as seeded staff, using the
-- same functions the app will call. The newest claims stay open.
-- ---------------------------------------------------------------------------

do $$
declare
  c          record;
  agents     uuid[] := array['00000000-0000-4000-8000-000000000004',
                             '00000000-0000-4000-8000-000000000005',
                             '00000000-0000-4000-8000-000000000006']::uuid[];
  managers   uuid[] := array['00000000-0000-4000-8000-000000000002',
                             '00000000-0000-4000-8000-000000000003']::uuid[];
  v_agent    uuid;
  v_manager  uuid;
  v_target   text;
  v_outcome  text;
  r          double precision;
  v_stock_ok boolean;
begin
  for c in
    select w.id, w.order_line_id, w.quantity_affected, o.warehouse_id, ol.product_id,
           row_number() over (order by w.submitted_at desc) as recency
    from public.warranty_claims w
    join public.orders o on o.id = w.order_id
    join public.order_lines ol on ol.id = w.order_line_id
    order by w.id
  loop
    v_agent   := agents[1 + (c.id % 3)::int];
    v_manager := managers[1 + (c.id % 2)::int];
    r := random();

    v_target := case
      when c.recency <= 75  then 'new'
      when c.recency <= 195 then 'triage'
      when c.recency <= 270 then 'approved'
      when c.recency <= 330 then 'replacement_shipped'
      when c.recency <= 375 then 'rejected'
      else 'closed'
    end;

    -- Outcome for claims that get decided.
    v_outcome := case
      when v_target = 'rejected' then 'reject'
      when v_target = 'replacement_shipped' then 'replacement'
      when v_target = 'approved' then case when r < 0.5 then 'replacement' else 'pending_decision' end
      when r < 0.27 then 'reject'
      when r < 0.47 then 'refund'
      when r < 0.60 then 'repair'
      else 'replacement'
    end;

    if v_target = 'new' then
      if r < 0.4 then
        update public.warranty_claims set assigned_to = v_agent where id = c.id;
      end if;
      continue;
    end if;

    -- Agent picks up and triages.
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_agent, 'role', 'authenticated')::text, true);
    update public.warranty_claims set assigned_to = v_agent where id = c.id;
    perform public.transition_claim(c.id, 'triage');
    continue when v_target = 'triage';

    -- Manager decides.
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_manager, 'role', 'authenticated')::text, true);

    if v_outcome = 'reject' then
      perform public.transition_claim(c.id, 'rejected',
        'Damage is consistent with misuse; not covered by the warranty.');
      continue when v_target = 'rejected';
      perform set_config('request.jwt.claims',
        json_build_object('sub', v_agent, 'role', 'authenticated')::text, true);
      perform public.transition_claim(c.id, 'closed', 'Customer notified of the decision.');
      continue;
    end if;

    -- Fall back to a refund if there isn't stock for a replacement.
    if v_outcome = 'replacement' then
      select on_hand - reserved >= c.quantity_affected into v_stock_ok
      from public.inventory
      where product_id = c.product_id and warehouse_id = c.warehouse_id;
      if not coalesce(v_stock_ok, false) then
        v_outcome := case when v_target = 'closed' then 'refund' else 'pending_decision' end;
        if v_target = 'replacement_shipped' then
          v_target := 'approved';
        end if;
      end if;
    end if;

    perform public.transition_claim(c.id, 'approved',
      case v_outcome
        when 'replacement' then 'Covered defect. Ship a replacement.'
        when 'refund' then 'Covered defect. Refund the customer.'
        when 'repair' then 'Covered defect. Send a repair kit.'
        else 'Covered defect. Resolution to be confirmed with the customer.'
      end);

    perform set_config('request.jwt.claims',
      json_build_object('sub', v_agent, 'role', 'authenticated')::text, true);

    if v_outcome = 'replacement' then
      perform public.create_replacement_order(c.id);
      continue when v_target = 'approved';
      perform public.transition_claim(c.id, 'replacement_shipped');
      continue when v_target = 'replacement_shipped';
      perform public.transition_claim(c.id, 'closed', 'Customer confirmed the replacement arrived.');
    elsif v_target = 'approved' then
      continue;
    else
      perform public.transition_claim(c.id, 'closed', null, v_outcome);
    end if;

    -- About 3% of closed claims get reopened by a manager.
    if random() < 0.03 then
      perform set_config('request.jwt.claims',
        json_build_object('sub', v_manager, 'role', 'authenticated')::text, true);
      perform public.transition_claim(c.id, 'triage',
        'Customer reports the problem came back; reopening for review.');
      if random() < 0.5 then
        perform public.transition_claim(c.id, 'approved', 'Still covered. Send a repair kit.');
        perform public.transition_claim(c.id, 'closed', null, 'repair');
      end if;
    end if;
  end loop;

  perform set_config('request.jwt.claims', '', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- Spread the generated history over realistic past dates.
-- Everything above ran "now"; this pass moves event times, closed_at and the
-- replacement orders' dates back to between submission and today. The audit
-- and claim triggers are switched off only for this backfill.
-- ---------------------------------------------------------------------------

alter table public.claim_events disable trigger claim_events_append_only;

update public.claim_events e
set created_at = x.event_time
from (
  select e.id,
         w.submitted_at
           + (row_number() over (partition by e.claim_id order by e.id) - 1)
             * least(interval '3 days', (now() - w.submitted_at) / 10) as event_time
  from public.claim_events e
  join public.warranty_claims w on w.id = e.claim_id
) x
where e.id = x.id;

alter table public.claim_events enable trigger claim_events_append_only;

alter table public.warranty_claims disable trigger warranty_claims_before_write;

update public.warranty_claims w
set closed_at  = case when w.status = 'closed' then t.last_closed end,
    updated_at = t.last_event
from (
  select claim_id,
         max(created_at) as last_event,
         max(created_at) filter (where to_status = 'closed') as last_closed
  from public.claim_events
  group by claim_id
) t
where t.claim_id = w.id;

alter table public.warranty_claims enable trigger warranty_claims_before_write;

-- Replacement orders: placed at approval, shipped and delivered with the claim.
-- (A claim has at most one replacement order in this seed; after a reopen it
-- is only remembered in claim_events.)
update public.orders o
set placed_at    = t.approved_at,
    created_at   = t.approved_at,
    shipped_at   = t.shipped_at,
    delivered_at = case when t.shipped_at is not null then t.closed_at end,
    status       = case when t.shipped_at is not null and t.closed_at is not null then 'delivered'
                        when t.shipped_at is not null then 'shipped'
                        else 'paid' end
from (
  select coalesce(w.replacement_order_id, max(e.replacement_order_id)) as order_id,
         min(e.created_at) filter (where e.to_status = 'approved')            as approved_at,
         min(e.created_at) filter (where e.to_status = 'replacement_shipped') as shipped_at,
         min(e.created_at) filter (where e.to_status = 'closed'
                                     and e.from_status = 'replacement_shipped') as closed_at
  from public.warranty_claims w
  join public.claim_events e on e.claim_id = w.id
  group by w.id, w.replacement_order_id
) t
where o.id = t.order_id and o.source = 'replacement';
