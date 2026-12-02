-- Prairie Iron Ops: initial schema
--
-- Tables, constraints, indexes, triggers, functions, row level security and
-- explicit grants. Nothing is reachable through the Data API unless it is
-- granted below (auto_expose_new_tables is off in config.jsonc).
--
-- Roles:
--   anon           no access to anything.
--   authenticated  a logged-in user. Only users with an active staff_profiles
--                  row get past the RLS policies.
--   service_role   server-side code only (Shopify import, claim submission).

-- ---------------------------------------------------------------------------
-- Baseline privileges
-- ---------------------------------------------------------------------------

revoke all on all tables    in schema public from anon, authenticated, service_role;
revoke all on all sequences in schema public from anon, authenticated, service_role;
revoke all on all functions in schema public from public, anon, authenticated, service_role;

alter default privileges in schema public revoke all on tables    from anon, authenticated, service_role;
alter default privileges in schema public revoke all on sequences from anon, authenticated, service_role;
alter default privileges in schema public revoke all on functions from public, anon, authenticated, service_role;
alter default privileges revoke execute on functions from public;

-- Helpers that must not be callable through the API live in "private",
-- which is not an exposed schema.
create schema private;
revoke all on schema private from public;
grant usage on schema private to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Types and sequences
-- ---------------------------------------------------------------------------

create domain public.claim_status as text
  check (value in ('new', 'triage', 'approved', 'rejected', 'replacement_shipped', 'closed'));

create sequence public.claim_number_seq start 100001;
create sequence public.replacement_order_number_seq start 1;

-- ---------------------------------------------------------------------------
-- Generic trigger: keep updated_at current
-- ---------------------------------------------------------------------------

create function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- warehouses
-- ---------------------------------------------------------------------------

create table public.warehouses (
  id          bigint generated always as identity primary key,
  code        text not null unique check (code ~ '^[A-Z]{3}$'),
  name        text not null check (char_length(name) between 1 and 100),
  province    char(2) not null
              check (province in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')),
  timezone    text not null,
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table public.warehouses is 'Sites that hold stock and ship orders (Calgary, Toronto).';

create trigger warehouses_set_updated_at
  before update on public.warehouses
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------
-- products
-- ---------------------------------------------------------------------------

create table public.products (
  id                bigint generated always as identity primary key,
  sku               text not null unique check (char_length(sku) between 1 and 64),
  name              text not null check (char_length(name) between 1 and 200),
  category          text not null check (category in ('rack', 'barbell', 'plate', 'bench')),
  description       text,
  unit_price_cents  integer not null check (unit_price_cents >= 0),
  weight_kg         numeric(7,2) check (weight_kg > 0),
  warranty_months   integer not null default 12 check (warranty_months >= 0),
  active            boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
comment on table public.products is 'The catalogue. unit_price_cents is the current list price; the price paid lives on order_lines.';

create index products_active_category_idx on public.products (category) where active;

create trigger products_set_updated_at
  before update on public.products
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------
-- inventory
-- ---------------------------------------------------------------------------

create table public.inventory (
  product_id     bigint not null references public.products (id) on delete restrict,
  warehouse_id   bigint not null references public.warehouses (id) on delete restrict,
  on_hand        integer not null default 0 check (on_hand >= 0),
  reserved       integer not null default 0 check (reserved >= 0),
  reorder_point  integer not null default 0 check (reorder_point >= 0),
  updated_at     timestamptz not null default now(),
  primary key (product_id, warehouse_id),
  check (reserved <= on_hand)
);
comment on table public.inventory is 'Stock per product per warehouse. Available = on_hand - reserved.';

create index inventory_warehouse_idx on public.inventory (warehouse_id);
create index inventory_low_stock_idx on public.inventory (warehouse_id, product_id)
  where on_hand - reserved <= reorder_point;

create trigger inventory_set_updated_at
  before update on public.inventory
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------
-- customers
-- ---------------------------------------------------------------------------

create table public.customers (
  id                   bigint generated always as identity primary key,
  shopify_customer_id  bigint unique,
  email                text not null unique
                       check (email = lower(email) and email like '%_@_%'),
  full_name            text not null check (char_length(full_name) between 1 and 200),
  phone                text,
  province             char(2)
                       check (province in ('AB','BC','MB','NB','NL','NS','NT','NU','ON','PE','QC','SK','YT')),
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
comment on table public.customers is 'Buyers, imported from Shopify. Customers never log in to this app.';

create trigger customers_set_updated_at
  before update on public.customers
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------
-- staff_profiles
-- ---------------------------------------------------------------------------

create table public.staff_profiles (
  id                 uuid primary key references auth.users (id) on delete restrict,
  full_name          text not null check (char_length(full_name) between 1 and 200),
  role               text not null check (role in ('agent', 'manager', 'admin')),
  active             boolean not null default true,
  home_warehouse_id  bigint references public.warehouses (id) on delete restrict,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
comment on table public.staff_profiles is 'Internal users. Being logged in is not enough: only an active profile grants access.';

create index staff_profiles_active_role_idx on public.staff_profiles (role) where active;

create trigger staff_profiles_set_updated_at
  before update on public.staff_profiles
  for each row execute function private.set_updated_at();

-- Never leave the system without an active admin.
create function private.staff_keep_one_admin()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.role = 'admin' and old.active
     and (new.role <> 'admin' or not new.active)
     and not exists (
       select 1 from public.staff_profiles
       where role = 'admin' and active and id <> old.id
     )
  then
    raise exception 'cannot demote or deactivate the last active admin'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger staff_profiles_keep_one_admin
  before update on public.staff_profiles
  for each row execute function private.staff_keep_one_admin();

-- ---------------------------------------------------------------------------
-- orders
-- ---------------------------------------------------------------------------

create table public.orders (
  id                bigint generated always as identity primary key,
  order_number      text not null unique check (order_number ~ '^[A-Z0-9#-]{3,32}$'),
  source            text not null default 'shopify' check (source in ('shopify', 'replacement')),
  shopify_order_id  bigint unique,
  customer_id       bigint not null references public.customers (id) on delete restrict,
  warehouse_id      bigint not null references public.warehouses (id) on delete restrict,
  status            text not null default 'pending'
                    check (status in ('pending', 'paid', 'shipped', 'delivered', 'cancelled', 'refunded')),
  currency          char(3) not null default 'CAD' check (currency = 'CAD'),
  subtotal_cents    integer not null check (subtotal_cents >= 0),
  tax_cents         integer not null default 0 check (tax_cents >= 0),
  shipping_cents    integer not null default 0 check (shipping_cents >= 0),
  total_cents       integer generated always as (subtotal_cents + tax_cents + shipping_cents) stored,
  placed_at         timestamptz not null default now(),
  shipped_at        timestamptz,
  delivered_at      timestamptz,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  check ((source = 'shopify') = (shopify_order_id is not null)),
  check (source = 'shopify' or subtotal_cents = 0),
  check (shipped_at is null or shipped_at >= placed_at),
  check (delivered_at is null or (shipped_at is not null and delivered_at >= shipped_at)),
  check (status not in ('shipped', 'delivered') or shipped_at is not null),
  check (status <> 'delivered' or delivered_at is not null)
);
comment on table public.orders is 'Orders imported from Shopify, plus free replacement orders created for warranty claims.';
comment on column public.orders.delivered_at is 'The warranty period starts here.';

-- Deliberately no index on customer_id yet (to be added and measured later).
create index orders_warehouse_status_idx on public.orders (warehouse_id, status);

create trigger orders_set_updated_at
  before update on public.orders
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------
-- order_lines
-- ---------------------------------------------------------------------------

create table public.order_lines (
  id                bigint generated always as identity primary key,
  order_id          bigint not null references public.orders (id) on delete cascade,
  line_no           smallint not null check (line_no > 0),
  product_id        bigint not null references public.products (id) on delete restrict,
  quantity          integer not null check (quantity > 0),
  unit_price_cents  integer not null check (unit_price_cents >= 0),
  unique (order_id, line_no),
  unique (id, order_id)
);
comment on table public.order_lines is 'Items within an order. Line revenue = quantity * unit_price_cents.';
comment on column public.order_lines.unit_price_cents is 'Price the customer paid per unit at the time of the order (0 on replacement orders).';

create index order_lines_product_idx on public.order_lines (product_id);

-- ---------------------------------------------------------------------------
-- warranty_claims
-- ---------------------------------------------------------------------------

create table public.warranty_claims (
  id                    bigint generated always as identity primary key,
  claim_number          text not null unique default ('WC-' || nextval('public.claim_number_seq')),
  order_id              bigint not null references public.orders (id) on delete restrict,
  order_line_id         bigint not null,
  quantity_affected     integer not null check (quantity_affected > 0),
  contact_email         text not null check (contact_email = lower(contact_email)),
  description           text not null check (char_length(description) between 10 and 5000),
  status                public.claim_status not null default 'new',
  resolution_type       text check (resolution_type in ('replacement', 'refund', 'repair')),
  assigned_to           uuid references public.staff_profiles (id) on delete restrict,
  resolution_note       text,
  replacement_order_id  bigint references public.orders (id) on delete restrict,
  submitted_at          timestamptz not null default now(),
  closed_at             timestamptz,
  updated_at            timestamptz not null default now(),
  constraint warranty_claims_line_belongs_to_order
    foreign key (order_line_id, order_id) references public.order_lines (id, order_id) on delete restrict,
  check ((status = 'closed') = (closed_at is not null)),
  check (status not in ('new', 'triage', 'rejected') or resolution_type is null),
  check (status <> 'replacement_shipped'
         or (resolution_type = 'replacement' and replacement_order_id is not null)),
  check (replacement_order_id is null or resolution_type = 'replacement'),
  check (status not in ('approved', 'rejected') or resolution_note is not null)
);
comment on table public.warranty_claims is 'A customer''s warranty claim against one order line. Status changes only through public.transition_claim().';

create index warranty_claims_open_queue_idx on public.warranty_claims (status, submitted_at)
  where status <> 'closed';
create index warranty_claims_assigned_open_idx on public.warranty_claims (assigned_to)
  where status <> 'closed';
create index warranty_claims_order_idx on public.warranty_claims (order_id);
create unique index warranty_claims_replacement_order_key on public.warranty_claims (replacement_order_id)
  where replacement_order_id is not null;
create unique index warranty_claims_one_open_per_line_key on public.warranty_claims (order_line_id)
  where status not in ('rejected', 'closed');

-- Validates inserts and status transitions, keeps closed_at and updated_at.
create function private.claims_before_write()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_line_quantity integer;
  v_move text;
begin
  if tg_op = 'INSERT' then
    if new.status <> 'new' then
      raise exception 'a claim must start in status new' using errcode = '23514';
    end if;
    select quantity into v_line_quantity from public.order_lines where id = new.order_line_id;
    if new.quantity_affected > v_line_quantity then
      raise exception 'quantity_affected (%) exceeds the quantity on the order line (%)',
        new.quantity_affected, v_line_quantity using errcode = '23514';
    end if;
    new.closed_at := null;
    return new;
  end if;

  -- UPDATE
  if new.assigned_to is distinct from old.assigned_to and new.assigned_to is not null
     and not exists (select 1 from public.staff_profiles where id = new.assigned_to and active)
  then
    raise exception 'claims can only be assigned to active staff' using errcode = '23514';
  end if;

  if new.status is distinct from old.status then
    v_move := old.status || '>' || new.status;
    if v_move not in (
      'new>triage',
      'triage>approved', 'triage>rejected',
      'approved>replacement_shipped', 'approved>closed',
      'replacement_shipped>closed',
      'rejected>closed',
      'closed>triage'  -- reopen
    ) then
      raise exception 'invalid claim status transition: % -> %', old.status, new.status
        using errcode = '23514';
    end if;

    if v_move = 'approved>closed' and new.resolution_type is distinct from 'refund'
       and new.resolution_type is distinct from 'repair' then
      raise exception 'closing an approved claim without a replacement needs resolution_type refund or repair'
        using errcode = '23514';
    end if;

    if v_move = 'rejected>closed' and new.resolution_type is not null then
      raise exception 'a rejected claim has no resolution_type' using errcode = '23514';
    end if;

    if new.status = 'closed' then
      new.closed_at := now();
    end if;

    if old.status = 'closed' then
      -- Reopen: the previous resolution is kept in claim_events.
      new.closed_at := null;
      new.resolution_type := null;
      new.replacement_order_id := null;
    end if;
  end if;

  new.updated_at := now();
  return new;
end;
$$;

create trigger warranty_claims_before_write
  before insert or update on public.warranty_claims
  for each row execute function private.claims_before_write();

-- ---------------------------------------------------------------------------
-- claim_events
-- ---------------------------------------------------------------------------

create table public.claim_events (
  id                    bigint generated always as identity primary key,
  claim_id              bigint not null references public.warranty_claims (id) on delete restrict,
  from_status           public.claim_status,
  to_status             public.claim_status not null,
  actor_id              uuid references public.staff_profiles (id) on delete restrict,
  note                  text,
  resolution_type       text check (resolution_type in ('replacement', 'refund', 'repair')),
  replacement_order_id  bigint references public.orders (id) on delete restrict,
  created_at            timestamptz not null default now(),
  check (from_status is distinct from to_status),
  check (from_status is distinct from 'closed' or note is not null)
);
comment on table public.claim_events is 'Append-only audit trail of every claim status change. A reopen is from_status = closed. actor_id null = customer or system.';
comment on column public.claim_events.resolution_type is 'The claim''s resolution at this event; for a reopen, the resolution being undone.';

create index claim_events_claim_idx on public.claim_events (claim_id, created_at);
create index claim_events_actor_idx on public.claim_events (actor_id);
create index claim_events_reopens_idx on public.claim_events (created_at) where from_status = 'closed';

-- Writes the audit row. security definer: nobody holds INSERT on claim_events.
-- An optional note is passed by transition_claim() through the
-- transaction-local setting app.claim_event_note.
create function private.claims_write_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_note text := nullif(current_setting('app.claim_event_note', true), '');
begin
  if tg_op = 'INSERT' then
    insert into public.claim_events (claim_id, from_status, to_status, actor_id, note)
    values (new.id, null, new.status, auth.uid(), v_note);
  elsif new.status is distinct from old.status then
    insert into public.claim_events
      (claim_id, from_status, to_status, actor_id, note, resolution_type, replacement_order_id)
    values (
      new.id, old.status, new.status, auth.uid(), v_note,
      case when old.status = 'closed' then old.resolution_type else new.resolution_type end,
      case when old.status = 'closed' then old.replacement_order_id else new.replacement_order_id end
    );
  end if;
  return null;
end;
$$;

create trigger warranty_claims_write_event
  after insert or update of status on public.warranty_claims
  for each row execute function private.claims_write_event();

create function private.claim_events_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'claim_events is append-only' using errcode = '42501';
end;
$$;

create trigger claim_events_append_only
  before update or delete on public.claim_events
  for each row execute function private.claim_events_append_only();

create trigger claim_events_no_truncate
  before truncate on public.claim_events
  for each statement execute function private.claim_events_append_only();

-- ---------------------------------------------------------------------------
-- Access helpers (used by RLS policies and functions)
-- ---------------------------------------------------------------------------

create function private.staff_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select role from public.staff_profiles where id = auth.uid() and active;
$$;

create function private.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.staff_role() is not null;
$$;

create function private.is_manager()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(private.staff_role() in ('manager', 'admin'), false);
$$;

create function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(private.staff_role() = 'admin', false);
$$;

-- Managers and admins can work any claim; agents only unassigned ones or their own.
create function private.can_work_claim(p_assigned_to uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    private.staff_role() in ('manager', 'admin')
    or (private.staff_role() = 'agent' and (p_assigned_to is null or p_assigned_to = auth.uid())),
    false
  );
$$;

revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function
  private.staff_role(),
  private.is_staff(),
  private.is_manager(),
  private.is_admin(),
  private.can_work_claim(uuid)
to authenticated;

-- ---------------------------------------------------------------------------
-- API functions
-- ---------------------------------------------------------------------------

-- Called by the server-side claim route with the service role key.
-- Errors carry a hint the route can map to a user-facing message. A wrong
-- order number and a wrong email give the same error, so order numbers
-- can't be probed.
create function public.submit_warranty_claim(
  p_order_number   text,
  p_email          text,
  p_order_line_id  bigint,
  p_quantity       integer,
  p_description    text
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

  insert into public.warranty_claims
    (order_id, order_line_id, quantity_affected, contact_email, description)
  values
    (v_order.id, v_line.id, p_quantity, lower(btrim(p_email)), btrim(p_description))
  returning claim_number into v_claim_number;

  return v_claim_number;
end;
$$;

-- The only way to change a claim's status.
create function public.transition_claim(
  p_claim_id         bigint,
  p_to_status        public.claim_status,
  p_note             text default null,
  p_resolution_type  text default null
)
returns public.warranty_claims
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role   text := private.staff_role();
  v_claim  public.warranty_claims%rowtype;
  v_note   text := nullif(btrim(p_note), '');
begin
  if v_role is null then
    raise exception 'not an active staff member' using errcode = '42501';
  end if;

  select * into v_claim from public.warranty_claims where id = p_claim_id for update;
  if not found then
    raise exception 'claim % not found', p_claim_id using errcode = 'P0002';
  end if;

  if not private.can_work_claim(v_claim.assigned_to) then
    raise exception 'this claim is assigned to someone else' using errcode = '42501';
  end if;

  if (p_to_status in ('approved', 'rejected') or v_claim.status = 'closed')
     and v_role not in ('manager', 'admin') then
    raise exception 'only managers and admins can approve, reject or reopen claims'
      using errcode = '42501';
  end if;

  if p_to_status in ('approved', 'rejected') and v_note is null then
    raise exception 'a note is required to approve or reject a claim' using errcode = '22023';
  end if;

  if v_claim.status = 'closed' and v_note is null then
    raise exception 'a reason is required to reopen a claim' using errcode = '22023';
  end if;

  if p_resolution_type is not null
     and not (v_claim.status = 'approved' and p_to_status = 'closed') then
    raise exception 'resolution_type is only given when closing an approved claim'
      using errcode = '22023';
  end if;

  if p_to_status = 'replacement_shipped' and v_claim.status = 'approved' then
    if v_claim.replacement_order_id is null then
      raise exception 'create a replacement order first' using errcode = '22023';
    end if;

    update public.orders
    set status = 'shipped', shipped_at = now()
    where id = v_claim.replacement_order_id and status in ('pending', 'paid');

    -- Move the reserved stock out of the warehouse.
    update public.inventory i
    set on_hand  = i.on_hand - ol.quantity,
        reserved = i.reserved - ol.quantity
    from public.order_lines ol
    join public.orders o on o.id = ol.order_id
    where ol.order_id = v_claim.replacement_order_id
      and i.product_id = ol.product_id
      and i.warehouse_id = o.warehouse_id;
  end if;

  perform set_config('app.claim_event_note', coalesce(v_note, ''), true);

  update public.warranty_claims
  set status = p_to_status,
      resolution_type = case
        when v_claim.status = 'approved' and p_to_status = 'closed' then p_resolution_type
        else resolution_type end,
      resolution_note = case
        when p_to_status in ('approved', 'rejected') then v_note
        else resolution_note end
  where id = p_claim_id
  returning * into v_claim;

  perform set_config('app.claim_event_note', '', true);

  return v_claim;
end;
$$;

-- Creates a free replacement order for an approved claim and reserves stock.
create function public.create_replacement_order(
  p_claim_id      bigint,
  p_warehouse_id  bigint default null
)
returns public.orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_claim      public.warranty_claims%rowtype;
  v_line       public.order_lines%rowtype;
  v_original   public.orders%rowtype;
  v_order      public.orders%rowtype;
  v_warehouse  bigint;
begin
  if private.staff_role() is null then
    raise exception 'not an active staff member' using errcode = '42501';
  end if;

  select * into v_claim from public.warranty_claims where id = p_claim_id for update;
  if not found then
    raise exception 'claim % not found', p_claim_id using errcode = 'P0002';
  end if;

  if not private.can_work_claim(v_claim.assigned_to) then
    raise exception 'this claim is assigned to someone else' using errcode = '42501';
  end if;

  if v_claim.status <> 'approved' then
    raise exception 'only approved claims get a replacement order' using errcode = '22023';
  end if;

  if v_claim.replacement_order_id is not null then
    raise exception 'this claim already has a replacement order' using errcode = '22023';
  end if;

  select * into v_line from public.order_lines where id = v_claim.order_line_id;
  select * into v_original from public.orders where id = v_claim.order_id;
  v_warehouse := coalesce(p_warehouse_id, v_original.warehouse_id);

  update public.inventory
  set reserved = reserved + v_claim.quantity_affected
  where product_id = v_line.product_id
    and warehouse_id = v_warehouse
    and on_hand - reserved >= v_claim.quantity_affected;
  if not found then
    raise exception 'not enough stock for a replacement at that warehouse' using errcode = '22023';
  end if;

  insert into public.orders
    (order_number, source, customer_id, warehouse_id, status, subtotal_cents)
  values (
    'PIO-R' || lpad(nextval('public.replacement_order_number_seq')::text, 6, '0'),
    'replacement', v_original.customer_id, v_warehouse, 'paid', 0
  )
  returning * into v_order;

  insert into public.order_lines (order_id, line_no, product_id, quantity, unit_price_cents)
  values (v_order.id, 1, v_line.product_id, v_claim.quantity_affected, 0);

  update public.warranty_claims
  set replacement_order_id = v_order.id,
      resolution_type = 'replacement'
  where id = p_claim_id;

  return v_order;
end;
$$;

revoke all on function public.submit_warranty_claim(text, text, bigint, integer, text)
  from public, anon, authenticated;
grant execute on function public.submit_warranty_claim(text, text, bigint, integer, text)
  to service_role;

revoke all on function public.transition_claim(bigint, public.claim_status, text, text)
  from public, anon, service_role;
grant execute on function public.transition_claim(bigint, public.claim_status, text, text)
  to authenticated;

revoke all on function public.create_replacement_order(bigint, bigint)
  from public, anon, service_role;
grant execute on function public.create_replacement_order(bigint, bigint)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------
-- anon has no grants and no policies. service_role bypasses RLS.
-- Helpers are wrapped in (select ...) so they run once per statement.

alter table public.warehouses      enable row level security;
alter table public.products        enable row level security;
alter table public.inventory       enable row level security;
alter table public.customers       enable row level security;
alter table public.staff_profiles  enable row level security;
alter table public.orders          enable row level security;
alter table public.order_lines     enable row level security;
alter table public.warranty_claims enable row level security;
alter table public.claim_events    enable row level security;

-- warehouses: staff read, admins write
create policy "staff can read warehouses" on public.warehouses
  for select to authenticated using ((select private.is_staff()));
create policy "admins can add warehouses" on public.warehouses
  for insert to authenticated with check ((select private.is_admin()));
create policy "admins can edit warehouses" on public.warehouses
  for update to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));

-- products: staff read, managers write
create policy "staff can read products" on public.products
  for select to authenticated using ((select private.is_staff()));
create policy "managers can add products" on public.products
  for insert to authenticated with check ((select private.is_manager()));
create policy "managers can edit products" on public.products
  for update to authenticated
  using ((select private.is_manager())) with check ((select private.is_manager()));

-- inventory: staff read, managers write
create policy "staff can read inventory" on public.inventory
  for select to authenticated using ((select private.is_staff()));
create policy "managers can add inventory rows" on public.inventory
  for insert to authenticated with check ((select private.is_manager()));
create policy "managers can adjust inventory" on public.inventory
  for update to authenticated
  using ((select private.is_manager())) with check ((select private.is_manager()));

-- customers: staff read, managers edit contact details
create policy "staff can read customers" on public.customers
  for select to authenticated using ((select private.is_staff()));
create policy "managers can edit customers" on public.customers
  for update to authenticated
  using ((select private.is_manager())) with check ((select private.is_manager()));

-- staff_profiles: staff read, admins write
create policy "staff can read staff profiles" on public.staff_profiles
  for select to authenticated using ((select private.is_staff()));
create policy "admins can add staff" on public.staff_profiles
  for insert to authenticated with check ((select private.is_admin()));
create policy "admins can edit staff" on public.staff_profiles
  for update to authenticated
  using ((select private.is_admin())) with check ((select private.is_admin()));

-- orders and order_lines: staff read; writes come from the import or functions
create policy "staff can read orders" on public.orders
  for select to authenticated using ((select private.is_staff()));
create policy "staff can read order lines" on public.order_lines
  for select to authenticated using ((select private.is_staff()));

-- warranty_claims: all staff read every claim; agents update only unassigned or their own
create policy "staff can read claims" on public.warranty_claims
  for select to authenticated using ((select private.is_staff()));
create policy "staff can update claims they may work on" on public.warranty_claims
  for update to authenticated
  using (private.can_work_claim(assigned_to))
  with check (private.can_work_claim(assigned_to));

-- claim_events: staff read; rows only come from the trigger
create policy "staff can read claim events" on public.claim_events
  for select to authenticated using ((select private.is_staff()));

-- ---------------------------------------------------------------------------
-- Grants (column lists keep ids, timestamps and audit fields out of reach)
-- ---------------------------------------------------------------------------

grant select on public.warehouses to authenticated, service_role;
grant insert (code, name, province, timezone, active),
      update (code, name, province, timezone, active)
  on public.warehouses to authenticated;

grant select on public.products to authenticated, service_role;
grant insert (sku, name, category, description, unit_price_cents, weight_kg, warranty_months, active),
      update (sku, name, category, description, unit_price_cents, weight_kg, warranty_months, active)
  on public.products to authenticated;

grant select on public.inventory to authenticated, service_role;
grant insert (product_id, warehouse_id, on_hand, reserved, reorder_point),
      update (on_hand, reserved, reorder_point)
  on public.inventory to authenticated;
grant update (on_hand, reserved) on public.inventory to service_role;

grant select, update (full_name, phone, province) on public.customers to authenticated;
grant select, insert, update on public.customers to service_role;

grant select on public.staff_profiles to authenticated, service_role;
grant insert (id, full_name, role, active, home_warehouse_id),
      update (full_name, role, active, home_warehouse_id)
  on public.staff_profiles to authenticated;

grant select on public.orders to authenticated;
grant select, insert, update on public.orders to service_role;

grant select on public.order_lines to authenticated;
grant select, insert on public.order_lines to service_role;

grant select, update (assigned_to, resolution_note) on public.warranty_claims to authenticated;
grant select on public.warranty_claims to service_role;

grant select on public.claim_events to authenticated, service_role;
