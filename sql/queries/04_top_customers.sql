-- Top 10 customers by revenue, ranked with a window function.
-- Revenue here = the price customers actually paid for their items
-- (quantity x order_lines.unit_price_cents), before tax and shipping, on
-- Shopify orders that are paid, shipped or delivered. Pending, cancelled and
-- refunded orders and free replacement orders are left out.

-- Step 1: add up each customer's revenue and count their orders.
with customer_revenue as (
  -- One value per customer: total spent and number of orders.
  select o.customer_id,
         sum(ol.quantity * ol.unit_price_cents) as revenue_cents,
         count(distinct o.id) as orders
  -- Start from the orders.
  from public.orders o
  -- Bring in each order's items, to add up what was paid.
  join public.order_lines ol on ol.order_id = o.id
  -- Keep only real, paid-for Shopify sales.
  where o.source = 'shopify'
    and o.status in ('paid', 'shipped', 'delivered')
  -- One row per customer.
  group by o.customer_id
),

-- Step 2: rank every customer with window functions (they look across all
-- customers' rows without merging them into one).
ranked as (
  -- rank(): 1 for the biggest spender; ties share a rank.
  -- sum() over (): everyone's revenue added up, to work out each share.
  select cr.*,
         rank() over (order by cr.revenue_cents desc) as revenue_rank,
         round(100.0 * cr.revenue_cents / sum(cr.revenue_cents) over (), 3) as share_of_revenue_pct
  from customer_revenue cr
)

-- Step 3: show the top 10 with their names, revenue in dollars and share.
select r.revenue_rank,
       c.full_name,
       c.email,
       c.province,
       r.orders,
       to_char(r.revenue_cents / 100.0, 'FM$999,999,990.00') as revenue,
       r.share_of_revenue_pct
-- Start from the ranked customers.
from ranked r
-- Look up each customer's name, email and province.
join public.customers c on c.id = r.customer_id
-- Keep the top 10 ranks (a tie at 10th place would show more than 10 rows).
where r.revenue_rank <= 10
-- Biggest spender first.
order by r.revenue_rank, c.full_name;
