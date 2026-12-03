-- Public warranty claim form (feature 1).
--
-- 1. warranty_claims gets issue_type and photo_path.
-- 2. list_claimable_items(): lets the server show a customer the items on
--    their order, but ONLY when the order number AND the email both match.
-- 3. submit_warranty_claim() gains p_issue_type and p_photo_path. Its existing
--    checks are unchanged; the photo rules are added before the insert.
-- 4. A private Storage bucket, claim-photos, with no policies: only the
--    server (secret key = service_role) can read or write it.
--
-- No new tables, so no new RLS. Both functions are service_role only.

-- ---------------------------------------------------------------------------
-- 1. New columns
-- ---------------------------------------------------------------------------

-- Added nullable, filled, then made required, so a database that already holds
-- claims upgrades cleanly. Claims from before this change get 'other'.
alter table public.warranty_claims add column issue_type text;
update public.warranty_claims set issue_type = 'other' where issue_type is null;
alter table public.warranty_claims
  alter column issue_type set not null,
  add constraint warranty_claims_issue_type_check
    check (issue_type in ('damaged_in_shipping', 'missing_parts', 'defect', 'other'));

-- Only ever a random file name chosen by the server: no customer details and
-- nothing taken from the browser.
alter table public.warranty_claims
  add column photo_path text,
  add constraint warranty_claims_photo_path_check
    check (photo_path ~ '^claims/[0-9a-f-]{36}\.(jpg|png)$');

-- One photo belongs to one claim.
create unique index warranty_claims_photo_path_key on public.warranty_claims (photo_path)
  where photo_path is not null;

comment on column public.warranty_claims.issue_type is
  'What the customer says went wrong: damaged_in_shipping, missing_parts, defect or other. Claims from before issue types were recorded are other.';
comment on column public.warranty_claims.photo_path is
  'The customer''s photo: an object name in the private claim-photos Storage bucket. Required on new claims unless issue_type is other. GPS and other metadata are removed before storing.';

-- ---------------------------------------------------------------------------
-- 2. list_claimable_items
-- ---------------------------------------------------------------------------

-- Called by the server-side claim routes with the secret key. Returns the
-- items on an order ONLY when the order number and the email both match, and
-- zero rows otherwise (never an error), so an unknown order number and a wrong
-- email can't be told apart. Returns no prices or customer details.
-- reason is empty when the item can be claimed; otherwise not_delivered,
-- warranty_expired or claim_open (the same rules submit_warranty_claim uses).
create function public.list_claimable_items(
  p_order_number  text,
  p_email         text
)
returns table (
  order_line_id     bigint,
  line_no           smallint,
  product_name      text,
  quantity          integer,
  warranty_ends_at  timestamptz,
  claimable         boolean,
  reason            text
)
language sql
stable
security definer
set search_path = ''
as $$
  select ol.id,
         ol.line_no,
         p.name,
         ol.quantity,
         o.delivered_at + make_interval(months => p.warranty_months),
         r.reason is null,
         r.reason
  from public.orders o
  join public.customers c on c.id = o.customer_id
  join public.order_lines ol on ol.order_id = o.id
  join public.products p on p.id = ol.product_id
  cross join lateral (
    select case
      when o.status <> 'delivered' then 'not_delivered'
      when o.delivered_at + make_interval(months => p.warranty_months) < now() then 'warranty_expired'
      when exists (
        select 1 from public.warranty_claims w
        where w.order_line_id = ol.id and w.status not in ('rejected', 'closed')
      ) then 'claim_open'
    end as reason
  ) r
  where o.order_number = upper(btrim(p_order_number))
    and c.email = lower(btrim(p_email))
  order by ol.line_no;
$$;

comment on function public.list_claimable_items(text, text) is
  'Items on an order, for the public claim form. Rows only when the order number AND email both match; zero rows otherwise. service_role only.';

revoke all on function public.list_claimable_items(text, text) from public, anon, authenticated;
grant execute on function public.list_claimable_items(text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 3. submit_warranty_claim with issue type and photo
-- ---------------------------------------------------------------------------

-- Replace, not overload: only one version may exist.
drop function public.submit_warranty_claim(text, text, bigint, integer, text);

create function public.submit_warranty_claim(
  p_order_number   text,
  p_email          text,
  p_order_line_id  bigint,
  p_quantity       integer,
  p_description    text,
  p_issue_type     text,
  p_photo_path     text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order            public.orders%rowtype;
  v_line             public.order_lines%rowtype;
  v_warranty_months  integer;
  v_claim_number     text;
begin
  -- Unchanged checks, in the same order as before ----------------------------
  select o.* into v_order
  from public.orders o
  join public.customers c on c.id = o.customer_id
  where o.order_number = upper(btrim(p_order_number))
    and c.email = lower(btrim(p_email));
  if not found then
    raise exception 'order number and email do not match'
      using errcode = 'P0001', hint = 'order_mismatch';
  end if;

  select * into v_line
  from public.order_lines
  where id = p_order_line_id and order_id = v_order.id;
  if not found then
    raise exception 'that item is not on this order'
      using errcode = 'P0001', hint = 'line_mismatch';
  end if;

  if v_order.status <> 'delivered' then
    raise exception 'the order has not been delivered'
      using errcode = 'P0001', hint = 'not_delivered';
  end if;

  select warranty_months into v_warranty_months
  from public.products where id = v_line.product_id;
  if v_order.delivered_at + make_interval(months => v_warranty_months) < now() then
    raise exception 'the warranty period for this item has ended'
      using errcode = 'P0001', hint = 'warranty_expired';
  end if;

  if p_quantity is null or p_quantity < 1 or p_quantity > v_line.quantity then
    raise exception 'quantity must be between 1 and %', v_line.quantity
      using errcode = 'P0001', hint = 'bad_quantity';
  end if;

  if exists (
    select 1 from public.warranty_claims
    where order_line_id = v_line.id and status not in ('rejected', 'closed')
  ) then
    raise exception 'an open claim already exists for this item'
      using errcode = 'P0001', hint = 'claim_open';
  end if;

  -- New: issue type and photo ------------------------------------------------
  if p_issue_type is null
     or p_issue_type not in ('damaged_in_shipping', 'missing_parts', 'defect', 'other') then
    raise exception 'issue type must be damaged_in_shipping, missing_parts, defect or other'
      using errcode = 'P0001', hint = 'bad_issue_type';
  end if;

  if p_photo_path is null and p_issue_type <> 'other' then
    raise exception 'a photo is required unless the issue type is other'
      using errcode = 'P0001', hint = 'photo_required';
  end if;

  if p_photo_path is not null and not exists (
    select 1 from storage.objects
    where bucket_id = 'claim-photos' and name = p_photo_path
  ) then
    raise exception 'the photo was not found in storage'
      using errcode = 'P0001', hint = 'photo_missing';
  end if;

  insert into public.warranty_claims
    (order_id, order_line_id, quantity_affected, contact_email, description, issue_type, photo_path)
  values
    (v_order.id, v_line.id, p_quantity, lower(btrim(p_email)), btrim(p_description),
     p_issue_type, p_photo_path)
  returning claim_number into v_claim_number;

  return v_claim_number;
end;
$$;

revoke all on function public.submit_warranty_claim(text, text, bigint, integer, text, text, text)
  from public, anon, authenticated;
grant execute on function public.submit_warranty_claim(text, text, bigint, integer, text, text, text)
  to service_role;

-- ---------------------------------------------------------------------------
-- 4. Private bucket for claim photos
-- ---------------------------------------------------------------------------

-- Private, 5 MB, JPEG and PNG only. No storage.objects policies are added, so
-- anon and logged-in users can neither read nor upload; service_role (the
-- server) can. Staff get a read policy when the dashboard needs photos.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('claim-photos', 'claim-photos', false, 5242880, array['image/jpeg', 'image/png']);
