-- Open claims submitted in the last 90 days, counted by product and warehouse.
-- "Open" follows docs/DATA_DICTIONARY.md: status new, triage, approved or
-- replacement_shipped (rejected and closed claims are not open).
-- The warehouse is the one that shipped the original order.

-- For each product and warehouse: how many open claims, split by status,
-- and when the oldest one was submitted (the one waiting longest).
select p.sku,
       p.name as product,
       w.code as warehouse,
       count(*) as open_claims,
       count(*) filter (where c.status = 'new') as new,
       count(*) filter (where c.status = 'triage') as triage,
       count(*) filter (where c.status = 'approved') as approved,
       count(*) filter (where c.status = 'replacement_shipped') as replacement_shipped,
       min(c.submitted_at)::date as oldest_submitted
-- Start from the claims.
from public.warranty_claims c
-- Find the item each claim is about, to know the product.
join public.order_lines ol on ol.id = c.order_line_id
-- Look up that product's SKU and name.
join public.products p on p.id = ol.product_id
-- Find the original order, to know which warehouse shipped it.
join public.orders o on o.id = c.order_id
-- Look up that warehouse's code.
join public.warehouses w on w.id = o.warehouse_id
-- Keep only open claims that were submitted in the last 90 days.
where c.status in ('new', 'triage', 'approved', 'replacement_shipped')
  and c.submitted_at >= now() - interval '90 days'
-- One result row per product per warehouse.
group by p.id, p.sku, p.name, w.code
-- Biggest piles of open claims first.
order by open_claims desc, p.sku, w.code;
