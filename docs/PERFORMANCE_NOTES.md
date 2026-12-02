# Performance notes

Decisions about indexes, and suggestions from the Supabase performance advisor that we have looked
at. Rule of thumb: add an index when a real query filters or joins on the column, not just because
the advisor suggests it. Every index costs disk space and slows down writes.

## Unindexed foreign keys (advisor, 2026-12-02)

| Foreign key | Decision | Why |
|---|---|---|
| `warranty_claims.order_line_id` → `order_lines` | **Indexed** (`warranty_claims_order_line_idx`, migration `20261202180000`) | Real queries filter on it. The claim-rate definitions and `sql/queries/03_claim_rate_by_product.sql` check `where w.order_line_id = ol.id` for every delivered item, and the app will list the claims on each item. The existing unique index on this column only covers open claims. With the index, query 3 reads it (`Index Only Scan`) instead of the whole claims table. |
| `claim_events.replacement_order_id` → `orders` | **Not indexed** | Nothing joins or filters on it. It's a snapshot in the audit trail of which replacement a claim had at that moment; the current one is on `warranty_claims.replacement_order_id`, which is indexed. The only thing that would use an index is Postgres checking for events when an order is deleted, and nobody can delete orders. An index would slow down every new claim event for no benefit. |
| `staff_profiles.home_warehouse_id` → `warehouses` | **Not indexed** | The table has a handful of rows, and reading all of them is faster than using an index. Nothing filters on it yet, and warehouses are deactivated, never deleted. Reconsider if staff numbers reach the thousands. |

If a new query starts filtering or joining on one of the unindexed columns, add the index in a new
migration and update this table.

## "Unused" indexes: review after 30 days of real use

The advisor reports these indexes as unused. They are **kept on purpose**. The local database only
ever runs seed data, tests and a few reports, so "never used" there means nothing. Each one is
built for a screen or report the app will have:

| Index | Built for |
|---|---|
| `claim_events_reopens_idx` | Listing recent reopens (only events where `from_status = 'closed'`) |
| `inventory_low_stock_idx` | The low-stock list in each warehouse |
| `products_active_category_idx` | Browsing active products by category |
| `warranty_claims_assigned_open_idx` | "My open claims" for each agent |

**Review: 30 days after the app goes live with real staff using it.** Put the date here when that
happens: _not live yet_.

How to review on the production database (read-only):

```sql
select relname as table_name, indexrelname as index_name, idx_scan as times_used,
       pg_size_pretty(pg_relation_size(indexrelid)) as size
from pg_stat_user_indexes
where schemaname = 'public'
order by idx_scan, relname;
```

- `times_used` counts since the statistics were last reset. Note the date you start counting.
- An index still at 0 after 30 days of real use: check that no screen or report needs it, then drop
  it in a new migration and record that here.
- Small tables are often scanned instead of using an index, so 0 on a tiny table can still be fine.
