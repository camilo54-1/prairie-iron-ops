-- Claim rate by product, exactly as defined in docs/DATA_DICTIONARY.md:
-- of the delivered items (order lines of delivered Shopify orders) of each
-- product, the share that had at least one warranty claim, whatever its outcome.

-- For each product: how many items were delivered, how many had at least one
-- claim (several claims on one item count once), and that share as a percentage.
select p.sku,
       p.name,
       count(*) as delivered_items,
       count(*) filter (where exists (
         select 1 from public.warranty_claims w where w.order_line_id = ol.id
       )) as claimed_items,
       round(100.0 * count(*) filter (where exists (
         select 1 from public.warranty_claims w where w.order_line_id = ol.id
       )) / count(*), 2) as claim_rate_pct
-- Start from the items sold (order lines).
from public.order_lines ol
-- Find each item's order, to check where it came from and whether it was delivered.
join public.orders o on o.id = ol.order_id
-- Look up the product's SKU and name.
join public.products p on p.id = ol.product_id
-- Keep only items from Shopify orders (not free replacements) that were delivered.
where o.source = 'shopify'
  and o.delivered_at is not null
-- One result row per product.
group by p.id, p.sku, p.name
-- Highest claim rate first.
order by claim_rate_pct desc, p.sku;
