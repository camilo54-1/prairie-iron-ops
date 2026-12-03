# Data dictionary

What every table and column in the Prairie Iron Ops database means, and how we define the numbers
we report on.

- **Business definitions** (below) are written by hand. Change them only when the team agrees a new
  definition.
- **Tables** and **Types** are generated from the database. The descriptions come from `COMMENT ON`
  statements in `supabase/migrations`. To change one, add a migration, then run:

  ```
  npx supabase db reset
  python3 scripts/generate_data_dictionary.py
  ```

  `python3 scripts/generate_data_dictionary.py --check` tells you whether this file is out of date.

Conventions: money is in whole cents (CAD), so `129999` means $1,299.99. Times are stored in UTC.
"Shopify orders" means `orders.source = 'shopify'`; replacement orders are free and are left out of
sales figures.

## Business definitions

### Open claim

A claim that still needs work from us: its status is **new**, **triage**, **approved** or
**replacement_shipped**.

- **Rejected** claims are not open. The decision has been made; they only wait to be closed after
  the customer is told. Count them separately if needed.
- **Closed** claims are not open. A reopened claim goes back to triage, so it counts as open again.
- This is the same rule the database uses to allow only one open claim per order line.

```sql
select count(*) as open_claims
from public.warranty_claims
where status in ('new', 'triage', 'approved', 'replacement_shipped');
```

### Claim rate

Of the items we delivered, the share that had at least one warranty claim.

- **Items** are order lines of Shopify orders that were delivered (`orders.delivered_at` is set).
  A line with 4 plates counts as one item.
- An item counts as claimed if it has **at least one** claim, whatever the outcome (rejected claims
  count). Several claims on the same item count once.
- Group by **delivery month** (the month of `orders.delivered_at`). Recent months look lower
  because customers have had less time to claim, so compare months of the same age, or only months
  whose warranty periods have ended.

```sql
select date_trunc('month', o.delivered_at)::date as delivery_month,
       count(*) as delivered_items,
       count(*) filter (where exists (
         select 1 from public.warranty_claims w where w.order_line_id = ol.id
       )) as claimed_items,
       round(100.0 * count(*) filter (where exists (
         select 1 from public.warranty_claims w where w.order_line_id = ol.id
       )) / count(*), 2) as claim_rate_pct
from public.order_lines ol
join public.orders o on o.id = ol.order_id
where o.source = 'shopify'
  and o.delivered_at is not null
group by 1
order by 1;
```

### Claim rate by product

The [claim rate](#claim-rate), grouped by product instead of by delivery month: of the items of
each product that we delivered, the share that had at least one warranty claim.

- **Items** and **claimed** mean exactly the same as in the claim rate: order lines of delivered
  Shopify orders, each line counted once however many units it has or claims it got.
- Counts every delivery so far, not one month. Products with more recent sales look lower because
  their customers have had less time to claim.
- Products with no delivered items are left out (there is nothing to divide by).
- Few deliveries make the rate unreliable, so read `claim_rate_pct` next to `delivered_items`.

```sql
select p.sku, p.name,
       count(*) as delivered_items,
       count(*) filter (where exists (
         select 1 from public.warranty_claims w where w.order_line_id = ol.id
       )) as claimed_items,
       round(100.0 * count(*) filter (where exists (
         select 1 from public.warranty_claims w where w.order_line_id = ol.id
       )) / count(*), 2) as claim_rate_pct
from public.order_lines ol
join public.orders o on o.id = ol.order_id
join public.products p on p.id = ol.product_id
where o.source = 'shopify'
  and o.delivered_at is not null
group by p.id, p.sku, p.name
order by claim_rate_pct desc, p.sku;
```

### Days to resolve

For a closed claim, the time from when the customer submitted it to when we closed it, in days
(with decimals): `closed_at - submitted_at`.

- Only **closed** claims have a value. Claims that are still open are not included; report their
  age separately.
- Rejected-then-closed claims are included. Filter on `resolution_type` to compare outcomes
  (empty = rejected).
- If a claim was reopened, `closed_at` is its **latest** closing, so the time it spent reopened
  is included.
- Report the **median**, not the average. A few slow claims would pull the average up.
- Group by the month the claim was closed.

```sql
select date_trunc('month', closed_at)::date as closed_month,
       count(*) as closed_claims,
       round((percentile_cont(0.5) within group (
         order by extract(epoch from closed_at - submitted_at) / 86400
       ))::numeric, 1) as median_days_to_resolve
from public.warranty_claims
where status = 'closed'
group by 1
order by 1;
```

<!-- BEGIN GENERATED: run `python3 scripts/generate_data_dictionary.py`; do not edit by hand -->

## Tables

- [`warehouses`](#warehouses)
- [`products`](#products)
- [`inventory`](#inventory)
- [`customers`](#customers)
- [`orders`](#orders)
- [`order_lines`](#order_lines)
- [`warranty_claims`](#warranty_claims)
- [`claim_events`](#claim_events)
- [`staff_profiles`](#staff_profiles)

### warehouses

Sites that hold stock and ship orders (Calgary and Toronto).

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | bigint | yes | automatic (identity) | Internal id. |
| `code` | text | yes |  | Three-letter code, e.g. YYC for Calgary, YTO for Toronto. Unique. |
| `name` | text | yes |  | Display name, e.g. Calgary. |
| `province` | character(2) | yes |  | Two-letter Canadian province or territory code. |
| `timezone` | text | yes |  | IANA time zone used for local dates and cut-off times, e.g. America/Edmonton. |
| `active` | boolean | yes | `true` | False when the warehouse is no longer used. Warehouses are deactivated, never deleted. |
| `created_at` | timestamp with time zone | yes | `now()` | When the row was created. |
| `updated_at` | timestamp with time zone | yes | `now()` | When the row was last changed. Set automatically. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Unique: `UNIQUE (code)`
- Check: `CHECK ((code ~ '^[A-Z]{3}$'::text))`
- Check: `CHECK (((char_length(name) >= 1) AND (char_length(name) <= 100)))`
- Check: `CHECK ((province = ANY (ARRAY['AB'::bpchar, 'BC'::bpchar, 'MB'::bpchar, 'NB'::bpchar, 'NL'::bpchar, 'NS'::bpchar, 'NT'::bpchar, 'NU'::bpchar, 'ON'::bpchar, 'PE'::bpchar, 'QC'::bpchar, 'SK'::bpchar, 'YT'::bpchar])))`

**Indexes**

- `warehouses_code_key`: `unique (code)`
- `warehouses_pkey`: `unique (id)`

### products

The catalogue of racks, barbells, plates and benches. unit_price_cents is the current list price; the price a customer actually paid is on order_lines.

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | bigint | yes | automatic (identity) | Internal id. |
| `sku` | text | yes |  | Stock-keeping unit, the product code shared with Shopify. Unique. |
| `name` | text | yes |  | Product name shown to staff and customers. |
| `category` | text | yes |  | One of: rack, barbell, plate, bench. |
| `description` | text | no |  | Optional longer description. |
| `unit_price_cents` | integer | yes |  | Current list price per unit, in cents (CAD). Changing it does not change past orders. |
| `weight_kg` | numeric(7,2) | no |  | Shipping weight in kilograms. |
| `warranty_months` | integer | yes | `12` | Length of the warranty, counted from the order's delivered_at. 0 means no warranty. |
| `active` | boolean | yes | `true` | False when the product is no longer sold. Products are deactivated, never deleted. |
| `created_at` | timestamp with time zone | yes | `now()` | When the row was created. |
| `updated_at` | timestamp with time zone | yes | `now()` | When the row was last changed. Set automatically. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Unique: `UNIQUE (sku)`
- Check: `CHECK ((category = ANY (ARRAY['rack'::text, 'barbell'::text, 'plate'::text, 'bench'::text])))`
- Check: `CHECK (((char_length(name) >= 1) AND (char_length(name) <= 200)))`
- Check: `CHECK (((char_length(sku) >= 1) AND (char_length(sku) <= 64)))`
- Check: `CHECK ((unit_price_cents >= 0))`
- Check: `CHECK ((warranty_months >= 0))`
- Check: `CHECK ((weight_kg > (0)::numeric))`

**Indexes**

- `products_active_category_idx`: `(category) WHERE active`
- `products_pkey`: `unique (id)`
- `products_sku_key`: `unique (sku)`

### inventory

Stock of each product at each warehouse: one row per product per warehouse. Available stock = on_hand - reserved.

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `product_id` | bigint | yes |  | The product. Part of the primary key. |
| `warehouse_id` | bigint | yes |  | The warehouse. Part of the primary key. |
| `on_hand` | integer | yes | `0` | Units physically in the warehouse. Never negative. |
| `reserved` | integer | yes | `0` | Units on the shelf but promised to an order (for example a replacement not yet shipped). Never more than on_hand. |
| `reorder_point` | integer | yes | `0` | Reorder when available stock (on_hand - reserved) falls to this level or below. |
| `updated_at` | timestamp with time zone | yes | `now()` | When the row was last changed. Set automatically. |

**Keys and rules**

- Primary key: `PRIMARY KEY (product_id, warehouse_id)`
- Foreign key: `FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (warehouse_id) REFERENCES warehouses(id) ON DELETE RESTRICT`
- Check: `CHECK ((reserved <= on_hand))`
- Check: `CHECK ((on_hand >= 0))`
- Check: `CHECK ((reorder_point >= 0))`
- Check: `CHECK ((reserved >= 0))`

**Indexes**

- `inventory_low_stock_idx`: `(warehouse_id, product_id) WHERE ((on_hand - reserved) <= reorder_point)`
- `inventory_pkey`: `unique (product_id, warehouse_id)`
- `inventory_warehouse_idx`: `(warehouse_id)`

### customers

People who bought from the Shopify store. Customers never log in to this app; they submit claims with their order number and email.

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | bigint | yes | automatic (identity) | Internal id. |
| `shopify_customer_id` | bigint | no |  | The customer's id in Shopify. Unique. Empty for customers not created by the import. |
| `email` | text | yes |  | Email address, stored in lower case. Unique. Used with the order number to check claim submissions. |
| `full_name` | text | yes |  | Customer's name. |
| `phone` | text | no |  | Optional phone number. |
| `province` | character(2) | no |  | Two-letter province or territory code of the customer's address. |
| `created_at` | timestamp with time zone | yes | `now()` | When the row was created. |
| `updated_at` | timestamp with time zone | yes | `now()` | When the row was last changed. Set automatically. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Unique: `UNIQUE (email)`
- Unique: `UNIQUE (shopify_customer_id)`
- Check: `CHECK (((email = lower(email)) AND (email ~~ '%_@_%'::text)))`
- Check: `CHECK (((char_length(full_name) >= 1) AND (char_length(full_name) <= 200)))`
- Check: `CHECK ((province = ANY (ARRAY['AB'::bpchar, 'BC'::bpchar, 'MB'::bpchar, 'NB'::bpchar, 'NL'::bpchar, 'NS'::bpchar, 'NT'::bpchar, 'NU'::bpchar, 'ON'::bpchar, 'PE'::bpchar, 'QC'::bpchar, 'SK'::bpchar, 'YT'::bpchar])))`

**Indexes**

- `customers_email_key`: `unique (email)`
- `customers_pkey`: `unique (id)`
- `customers_shopify_customer_id_key`: `unique (shopify_customer_id)`

### orders

Orders imported from Shopify, plus free replacement orders created for warranty claims (source = replacement).

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | bigint | yes | automatic (identity) | Internal id. |
| `order_number` | text | yes |  | Order number the customer sees, e.g. PIO-100234 (Shopify) or PIO-R000012 (replacement). Unique. |
| `source` | text | yes | `'shopify'::text` | shopify (imported sale) or replacement (free order created for a warranty claim). |
| `shopify_order_id` | bigint | no |  | The order's id in Shopify. Set for Shopify orders, empty for replacements. Unique. |
| `customer_id` | bigint | yes |  | The customer who placed the order. |
| `warehouse_id` | bigint | yes |  | The warehouse that ships the order. |
| `status` | text | yes | `'pending'::text` | pending, paid, shipped, delivered, cancelled or refunded. |
| `currency` | character(3) | yes | `'CAD'::bpchar` | Always CAD for now. |
| `subtotal_cents` | integer | yes |  | Sum of the order lines (quantity x price paid), in cents. Always 0 for replacements. |
| `tax_cents` | integer | yes | `0` | Sales tax charged, in cents. |
| `shipping_cents` | integer | yes | `0` | Shipping charged, in cents. |
| `total_cents` | integer | no | calculated: `((subtotal_cents + tax_cents) + shipping_cents)` | subtotal + tax + shipping, in cents. Calculated automatically. |
| `placed_at` | timestamp with time zone | yes | `now()` | When the customer placed the order. |
| `shipped_at` | timestamp with time zone | no |  | When the order left the warehouse. Required once shipped. |
| `delivered_at` | timestamp with time zone | no |  | When the order was delivered. The warranty period starts here. |
| `created_at` | timestamp with time zone | yes | `now()` | When the row was created in this database (may be later than placed_at for imported orders). |
| `updated_at` | timestamp with time zone | yes | `now()` | When the row was last changed. Set automatically. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Unique: `UNIQUE (order_number)`
- Unique: `UNIQUE (shopify_order_id)`
- Foreign key: `FOREIGN KEY (customer_id) REFERENCES customers(id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (warehouse_id) REFERENCES warehouses(id) ON DELETE RESTRICT`
- Check: `CHECK (((source = 'shopify'::text) = (shopify_order_id IS NOT NULL)))`
- Check: `CHECK (((source = 'shopify'::text) OR (subtotal_cents = 0)))`
- Check: `CHECK (((shipped_at IS NULL) OR (shipped_at >= placed_at)))`
- Check: `CHECK (((delivered_at IS NULL) OR ((shipped_at IS NOT NULL) AND (delivered_at >= shipped_at))))`
- Check: `CHECK (((status <> ALL (ARRAY['shipped'::text, 'delivered'::text])) OR (shipped_at IS NOT NULL)))`
- Check: `CHECK (((status <> 'delivered'::text) OR (delivered_at IS NOT NULL)))`
- Check: `CHECK ((currency = 'CAD'::bpchar))`
- Check: `CHECK ((order_number ~ '^[A-Z0-9#-]{3,32}$'::text))`
- Check: `CHECK ((shipping_cents >= 0))`
- Check: `CHECK ((source = ANY (ARRAY['shopify'::text, 'replacement'::text])))`
- Check: `CHECK ((status = ANY (ARRAY['pending'::text, 'paid'::text, 'shipped'::text, 'delivered'::text, 'cancelled'::text, 'refunded'::text])))`
- Check: `CHECK ((subtotal_cents >= 0))`
- Check: `CHECK ((tax_cents >= 0))`

**Indexes**

- `orders_customer_id_placed_at_idx`: `(customer_id, placed_at)`
- `orders_order_number_key`: `unique (order_number)`
- `orders_pkey`: `unique (id)`
- `orders_shopify_order_id_key`: `unique (shopify_order_id)`
- `orders_warehouse_status_idx`: `(warehouse_id, status)`

### order_lines

The items within an order. Line revenue = quantity x unit_price_cents.

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | bigint | yes | automatic (identity) | Internal id. |
| `order_id` | bigint | yes |  | The order this line belongs to. |
| `line_no` | smallint | yes |  | Position of the line within the order (1, 2, 3...). Unique per order. |
| `product_id` | bigint | yes |  | The product sold. |
| `quantity` | integer | yes |  | Number of units. At least 1. |
| `unit_price_cents` | integer | yes |  | Price the customer paid per unit at the time of the order, in cents, after discounts. 0 on replacement orders. Use this, not products.unit_price_cents, for revenue. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Unique: `UNIQUE (id, order_id)`
- Unique: `UNIQUE (order_id, line_no)`
- Foreign key: `FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE`
- Foreign key: `FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT`
- Check: `CHECK ((line_no > 0))`
- Check: `CHECK ((quantity > 0))`
- Check: `CHECK ((unit_price_cents >= 0))`

**Indexes**

- `order_lines_id_order_id_key`: `unique (id, order_id)`
- `order_lines_order_id_line_no_key`: `unique (order_id, line_no)`
- `order_lines_pkey`: `unique (id)`
- `order_lines_product_idx`: `(product_id)`

### warranty_claims

A customer's warranty claim against one order line. Status changes only through public.transition_claim(); every change is recorded in claim_events.

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | bigint | yes | automatic (identity) | Internal id. |
| `claim_number` | text | yes | `('WC-'::text \|\| nextval('claim_number_seq'::regclass))` | Reference given to the customer, e.g. WC-101234. Unique. |
| `order_id` | bigint | yes |  | The order the claim is about. |
| `order_line_id` | bigint | yes |  | The item (order line) the claim is about. Must belong to order_id. |
| `quantity_affected` | integer | yes |  | How many units of that line are faulty. At least 1, at most the line quantity. |
| `contact_email` | text | yes |  | Email the customer gave when submitting, in lower case. |
| `description` | text | yes |  | The customer's description of the problem (10 to 5,000 characters). |
| `status` | claim_status | yes | `'new'::text` | new, triage, approved, rejected, replacement_shipped or closed. See claim_status. |
| `resolution_type` | text | no |  | How an approved claim was resolved: replacement, refund or repair. Empty for new, triage and rejected claims. |
| `assigned_to` | uuid | no |  | Staff member handling the claim. Empty = unassigned (any agent may pick it up). |
| `resolution_note` | text | no |  | The manager's note when approving or rejecting. Required for approved and rejected claims. |
| `replacement_order_id` | bigint | no |  | The free replacement order, when the resolution is a replacement. |
| `submitted_at` | timestamp with time zone | yes | `now()` | When the customer submitted the claim. |
| `closed_at` | timestamp with time zone | no |  | When the claim was last closed. Set automatically; cleared if the claim is reopened. |
| `updated_at` | timestamp with time zone | yes | `now()` | When the row was last changed. Set automatically. |
| `issue_type` | text | yes |  | What the customer says went wrong: damaged_in_shipping, missing_parts, defect or other. Claims from before issue types were recorded are other. |
| `photo_path` | text | no |  | The customer's photo: an object name in the private claim-photos Storage bucket. Required on new claims unless issue_type is other. GPS and other metadata are removed before storing. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Unique: `UNIQUE (claim_number)`
- Foreign key: `FOREIGN KEY (assigned_to) REFERENCES staff_profiles(id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (order_line_id, order_id) REFERENCES order_lines(id, order_id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (replacement_order_id) REFERENCES orders(id) ON DELETE RESTRICT`
- Check: `CHECK ((((status)::text = 'closed'::text) = (closed_at IS NOT NULL)))`
- Check: `CHECK ((((status)::text <> ALL (ARRAY['new'::text, 'triage'::text, 'rejected'::text])) OR (resolution_type IS NULL)))`
- Check: `CHECK ((((status)::text <> 'replacement_shipped'::text) OR ((resolution_type = 'replacement'::text) AND (replacement_order_id IS NOT NULL))))`
- Check: `CHECK (((replacement_order_id IS NULL) OR (resolution_type = 'replacement'::text)))`
- Check: `CHECK ((((status)::text <> ALL (ARRAY['approved'::text, 'rejected'::text])) OR (resolution_note IS NOT NULL)))`
- Check: `CHECK ((contact_email = lower(contact_email)))`
- Check: `CHECK (((char_length(description) >= 10) AND (char_length(description) <= 5000)))`
- Check: `CHECK ((issue_type = ANY (ARRAY['damaged_in_shipping'::text, 'missing_parts'::text, 'defect'::text, 'other'::text])))`
- Check: `CHECK ((photo_path ~ '^claims/[0-9a-f-]{36}\.(jpg\|png)$'::text))`
- Check: `CHECK ((quantity_affected > 0))`
- Check: `CHECK ((resolution_type = ANY (ARRAY['replacement'::text, 'refund'::text, 'repair'::text])))`

**Indexes**

- `warranty_claims_assigned_open_idx`: `(assigned_to) WHERE ((status)::text <> 'closed'::text)`
- `warranty_claims_claim_number_key`: `unique (claim_number)`
- `warranty_claims_one_open_per_line_key`: `unique (order_line_id) WHERE ((status)::text <> ALL (ARRAY['rejected'::text, 'closed'::text]))`
- `warranty_claims_open_queue_idx`: `(status, submitted_at) WHERE ((status)::text <> 'closed'::text)`
- `warranty_claims_order_idx`: `(order_id)`
- `warranty_claims_order_line_idx`: `(order_line_id)`
- `warranty_claims_photo_path_key`: `unique (photo_path) WHERE (photo_path IS NOT NULL)`
- `warranty_claims_pkey`: `unique (id)`
- `warranty_claims_replacement_order_key`: `unique (replacement_order_id) WHERE (replacement_order_id IS NOT NULL)`

### claim_events

Append-only audit trail: one row for every claim status change, written automatically. Rows can never be edited or deleted. A reopen is a row with from_status = closed.

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | bigint | yes | automatic (identity) | Internal id. Increases with time, so it gives the order of events. |
| `claim_id` | bigint | yes |  | The claim that changed. |
| `from_status` | claim_status | no |  | Status before the change. Empty for the first event (claim submitted). |
| `to_status` | claim_status | yes |  | Status after the change. |
| `actor_id` | uuid | no |  | Staff member who made the change. Empty = the customer or the system. |
| `note` | text | no |  | Note given with the change. Required for approvals, rejections and reopens. |
| `resolution_type` | text | no |  | The claim's resolution at this event; for a reopen, the resolution being undone. |
| `replacement_order_id` | bigint | no |  | The claim's replacement order at this event; for a reopen, the one being undone. |
| `created_at` | timestamp with time zone | yes | `now()` | When the change happened. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Foreign key: `FOREIGN KEY (actor_id) REFERENCES staff_profiles(id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (claim_id) REFERENCES warranty_claims(id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (replacement_order_id) REFERENCES orders(id) ON DELETE RESTRICT`
- Check: `CHECK (((from_status)::text IS DISTINCT FROM (to_status)::text))`
- Check: `CHECK ((((from_status)::text IS DISTINCT FROM 'closed'::text) OR (note IS NOT NULL)))`
- Check: `CHECK ((resolution_type = ANY (ARRAY['replacement'::text, 'refund'::text, 'repair'::text])))`

**Indexes**

- `claim_events_actor_idx`: `(actor_id)`
- `claim_events_claim_idx`: `(claim_id, created_at)`
- `claim_events_pkey`: `unique (id)`
- `claim_events_reopens_idx`: `(created_at) WHERE ((from_status)::text = 'closed'::text)`

### staff_profiles

Internal users, one per Supabase Auth user. Being logged in is not enough: only an active profile grants access.

Row level security: **on**

| Column | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` | uuid | yes |  | The Supabase Auth user id (auth.users.id). |
| `full_name` | text | yes |  | Staff member's name, shown on claims and in the audit trail. |
| `role` | text | yes |  | agent (handles claims), manager (also approves, rejects and reopens claims, manages products and stock) or admin (also manages staff and warehouses). |
| `active` | boolean | yes | `true` | False when the person has left. Inactive staff see nothing. There must always be at least one active admin. |
| `home_warehouse_id` | bigint | no |  | Optional warehouse the person normally works from. |
| `created_at` | timestamp with time zone | yes | `now()` | When the row was created. |
| `updated_at` | timestamp with time zone | yes | `now()` | When the row was last changed. Set automatically. |

**Keys and rules**

- Primary key: `PRIMARY KEY (id)`
- Foreign key: `FOREIGN KEY (home_warehouse_id) REFERENCES warehouses(id) ON DELETE RESTRICT`
- Foreign key: `FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE RESTRICT`
- Check: `CHECK (((char_length(full_name) >= 1) AND (char_length(full_name) <= 200)))`
- Check: `CHECK ((role = ANY (ARRAY['agent'::text, 'manager'::text, 'admin'::text])))`

**Indexes**

- `staff_profiles_active_role_idx`: `(role) WHERE active`
- `staff_profiles_pkey`: `unique (id)`

## Types

### claim_status

Warranty claim status: new, triage, approved, rejected, replacement_shipped or closed.

Based on `text`.
Rule: `CHECK ((VALUE = ANY (ARRAY['new'::text, 'triage'::text, 'approved'::text, 'rejected'::text, 'replacement_shipped'::text, 'closed'::text])))`

<!-- END GENERATED -->
