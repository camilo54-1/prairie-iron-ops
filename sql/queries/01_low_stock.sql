-- Low stock: every product at every warehouse whose available stock
-- (on_hand minus reserved) is at or below its reorder point.
-- Read-only. Run as staff (or in the SQL editor); anonymous users see nothing.

-- Show where the stock is, what it is, how much is available and how far
-- below the reorder point it has fallen (0 = exactly at the reorder point).
select w.code as warehouse,
       p.sku,
       p.name as product,
       i.on_hand,
       i.reserved,
       i.on_hand - i.reserved as available,
       i.reorder_point,
       i.reorder_point - (i.on_hand - i.reserved) as units_below_reorder_point
-- Start from the stock table: one row per product per warehouse.
from public.inventory i
-- Look up the warehouse code for each stock row.
join public.warehouses w on w.id = i.warehouse_id
-- Look up the product's SKU and name for each stock row.
join public.products p on p.id = i.product_id
-- Keep only rows where available stock is at or below the reorder point,
-- and skip warehouses and products we no longer use or sell.
where i.on_hand - i.reserved <= i.reorder_point
  and w.active
  and p.active
-- Group the list by warehouse, then show the products in SKU order.
order by w.code, p.sku;
