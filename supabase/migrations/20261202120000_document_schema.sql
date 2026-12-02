-- Prairie Iron Ops: plain-English descriptions for every table and column.
--
-- These comments are the source for docs/DATA_DICTIONARY.md
-- (regenerate with `python3 scripts/generate_data_dictionary.py`).
-- Money is always in whole cents (CAD). Times are timestamptz (UTC in the database).

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------

comment on domain public.claim_status is
  'Warranty claim status: new, triage, approved, rejected, replacement_shipped or closed.';

-- ---------------------------------------------------------------------------
-- warehouses
-- ---------------------------------------------------------------------------

comment on table public.warehouses is
  'Sites that hold stock and ship orders (Calgary and Toronto).';
comment on column public.warehouses.id is 'Internal id.';
comment on column public.warehouses.code is 'Three-letter code, e.g. YYC for Calgary, YTO for Toronto. Unique.';
comment on column public.warehouses.name is 'Display name, e.g. Calgary.';
comment on column public.warehouses.province is 'Two-letter Canadian province or territory code.';
comment on column public.warehouses.timezone is 'IANA time zone used for local dates and cut-off times, e.g. America/Edmonton.';
comment on column public.warehouses.active is 'False when the warehouse is no longer used. Warehouses are deactivated, never deleted.';
comment on column public.warehouses.created_at is 'When the row was created.';
comment on column public.warehouses.updated_at is 'When the row was last changed. Set automatically.';

-- ---------------------------------------------------------------------------
-- products
-- ---------------------------------------------------------------------------

comment on table public.products is
  'The catalogue of racks, barbells, plates and benches. unit_price_cents is the current list price; the price a customer actually paid is on order_lines.';
comment on column public.products.id is 'Internal id.';
comment on column public.products.sku is 'Stock-keeping unit, the product code shared with Shopify. Unique.';
comment on column public.products.name is 'Product name shown to staff and customers.';
comment on column public.products.category is 'One of: rack, barbell, plate, bench.';
comment on column public.products.description is 'Optional longer description.';
comment on column public.products.unit_price_cents is 'Current list price per unit, in cents (CAD). Changing it does not change past orders.';
comment on column public.products.weight_kg is 'Shipping weight in kilograms.';
comment on column public.products.warranty_months is 'Length of the warranty, counted from the order''s delivered_at. 0 means no warranty.';
comment on column public.products.active is 'False when the product is no longer sold. Products are deactivated, never deleted.';
comment on column public.products.created_at is 'When the row was created.';
comment on column public.products.updated_at is 'When the row was last changed. Set automatically.';

-- ---------------------------------------------------------------------------
-- inventory
-- ---------------------------------------------------------------------------

comment on table public.inventory is
  'Stock of each product at each warehouse: one row per product per warehouse. Available stock = on_hand - reserved.';
comment on column public.inventory.product_id is 'The product. Part of the primary key.';
comment on column public.inventory.warehouse_id is 'The warehouse. Part of the primary key.';
comment on column public.inventory.on_hand is 'Units physically in the warehouse. Never negative.';
comment on column public.inventory.reserved is 'Units on the shelf but promised to an order (for example a replacement not yet shipped). Never more than on_hand.';
comment on column public.inventory.reorder_point is 'Reorder when available stock (on_hand - reserved) falls to this level or below.';
comment on column public.inventory.updated_at is 'When the row was last changed. Set automatically.';

-- ---------------------------------------------------------------------------
-- customers
-- ---------------------------------------------------------------------------

comment on table public.customers is
  'People who bought from the Shopify store. Customers never log in to this app; they submit claims with their order number and email.';
comment on column public.customers.id is 'Internal id.';
comment on column public.customers.shopify_customer_id is 'The customer''s id in Shopify. Unique. Empty for customers not created by the import.';
comment on column public.customers.email is 'Email address, stored in lower case. Unique. Used with the order number to check claim submissions.';
comment on column public.customers.full_name is 'Customer''s name.';
comment on column public.customers.phone is 'Optional phone number.';
comment on column public.customers.province is 'Two-letter province or territory code of the customer''s address.';
comment on column public.customers.created_at is 'When the row was created.';
comment on column public.customers.updated_at is 'When the row was last changed. Set automatically.';

-- ---------------------------------------------------------------------------
-- staff_profiles
-- ---------------------------------------------------------------------------

comment on table public.staff_profiles is
  'Internal users, one per Supabase Auth user. Being logged in is not enough: only an active profile grants access.';
comment on column public.staff_profiles.id is 'The Supabase Auth user id (auth.users.id).';
comment on column public.staff_profiles.full_name is 'Staff member''s name, shown on claims and in the audit trail.';
comment on column public.staff_profiles.role is 'agent (handles claims), manager (also approves, rejects and reopens claims, manages products and stock) or admin (also manages staff and warehouses).';
comment on column public.staff_profiles.active is 'False when the person has left. Inactive staff see nothing. There must always be at least one active admin.';
comment on column public.staff_profiles.home_warehouse_id is 'Optional warehouse the person normally works from.';
comment on column public.staff_profiles.created_at is 'When the row was created.';
comment on column public.staff_profiles.updated_at is 'When the row was last changed. Set automatically.';

-- ---------------------------------------------------------------------------
-- orders
-- ---------------------------------------------------------------------------

comment on table public.orders is
  'Orders imported from Shopify, plus free replacement orders created for warranty claims (source = replacement).';
comment on column public.orders.id is 'Internal id.';
comment on column public.orders.order_number is 'Order number the customer sees, e.g. PIO-100234 (Shopify) or PIO-R000012 (replacement). Unique.';
comment on column public.orders.source is 'shopify (imported sale) or replacement (free order created for a warranty claim).';
comment on column public.orders.shopify_order_id is 'The order''s id in Shopify. Set for Shopify orders, empty for replacements. Unique.';
comment on column public.orders.customer_id is 'The customer who placed the order.';
comment on column public.orders.warehouse_id is 'The warehouse that ships the order.';
comment on column public.orders.status is 'pending, paid, shipped, delivered, cancelled or refunded.';
comment on column public.orders.currency is 'Always CAD for now.';
comment on column public.orders.subtotal_cents is 'Sum of the order lines (quantity x price paid), in cents. Always 0 for replacements.';
comment on column public.orders.tax_cents is 'Sales tax charged, in cents.';
comment on column public.orders.shipping_cents is 'Shipping charged, in cents.';
comment on column public.orders.total_cents is 'subtotal + tax + shipping, in cents. Calculated automatically.';
comment on column public.orders.placed_at is 'When the customer placed the order.';
comment on column public.orders.shipped_at is 'When the order left the warehouse. Required once shipped.';
comment on column public.orders.delivered_at is 'When the order was delivered. The warranty period starts here.';
comment on column public.orders.created_at is 'When the row was created in this database (may be later than placed_at for imported orders).';
comment on column public.orders.updated_at is 'When the row was last changed. Set automatically.';

-- ---------------------------------------------------------------------------
-- order_lines
-- ---------------------------------------------------------------------------

comment on table public.order_lines is
  'The items within an order. Line revenue = quantity x unit_price_cents.';
comment on column public.order_lines.id is 'Internal id.';
comment on column public.order_lines.order_id is 'The order this line belongs to.';
comment on column public.order_lines.line_no is 'Position of the line within the order (1, 2, 3...). Unique per order.';
comment on column public.order_lines.product_id is 'The product sold.';
comment on column public.order_lines.quantity is 'Number of units. At least 1.';
comment on column public.order_lines.unit_price_cents is 'Price the customer paid per unit at the time of the order, in cents, after discounts. 0 on replacement orders. Use this, not products.unit_price_cents, for revenue.';

-- ---------------------------------------------------------------------------
-- warranty_claims
-- ---------------------------------------------------------------------------

comment on table public.warranty_claims is
  'A customer''s warranty claim against one order line. Status changes only through public.transition_claim(); every change is recorded in claim_events.';
comment on column public.warranty_claims.id is 'Internal id.';
comment on column public.warranty_claims.claim_number is 'Reference given to the customer, e.g. WC-101234. Unique.';
comment on column public.warranty_claims.order_id is 'The order the claim is about.';
comment on column public.warranty_claims.order_line_id is 'The item (order line) the claim is about. Must belong to order_id.';
comment on column public.warranty_claims.quantity_affected is 'How many units of that line are faulty. At least 1, at most the line quantity.';
comment on column public.warranty_claims.contact_email is 'Email the customer gave when submitting, in lower case.';
comment on column public.warranty_claims.description is 'The customer''s description of the problem (10 to 5,000 characters).';
comment on column public.warranty_claims.status is 'new, triage, approved, rejected, replacement_shipped or closed. See claim_status.';
comment on column public.warranty_claims.resolution_type is 'How an approved claim was resolved: replacement, refund or repair. Empty for new, triage and rejected claims.';
comment on column public.warranty_claims.assigned_to is 'Staff member handling the claim. Empty = unassigned (any agent may pick it up).';
comment on column public.warranty_claims.resolution_note is 'The manager''s note when approving or rejecting. Required for approved and rejected claims.';
comment on column public.warranty_claims.replacement_order_id is 'The free replacement order, when the resolution is a replacement.';
comment on column public.warranty_claims.submitted_at is 'When the customer submitted the claim.';
comment on column public.warranty_claims.closed_at is 'When the claim was last closed. Set automatically; cleared if the claim is reopened.';
comment on column public.warranty_claims.updated_at is 'When the row was last changed. Set automatically.';

-- ---------------------------------------------------------------------------
-- claim_events
-- ---------------------------------------------------------------------------

comment on table public.claim_events is
  'Append-only audit trail: one row for every claim status change, written automatically. Rows can never be edited or deleted. A reopen is a row with from_status = closed.';
comment on column public.claim_events.id is 'Internal id. Increases with time, so it gives the order of events.';
comment on column public.claim_events.claim_id is 'The claim that changed.';
comment on column public.claim_events.from_status is 'Status before the change. Empty for the first event (claim submitted).';
comment on column public.claim_events.to_status is 'Status after the change.';
comment on column public.claim_events.actor_id is 'Staff member who made the change. Empty = the customer or the system.';
comment on column public.claim_events.note is 'Note given with the change. Required for approvals, rejections and reopens.';
comment on column public.claim_events.resolution_type is 'The claim''s resolution at this event; for a reopen, the resolution being undone.';
comment on column public.claim_events.replacement_order_id is 'The claim''s replacement order at this event; for a reopen, the one being undone.';
comment on column public.claim_events.created_at is 'When the change happened.';
