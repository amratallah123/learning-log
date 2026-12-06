-- Stock reconciliation check for my perfume shop (week 1, DDIA ch. 1: system of record vs derived data).
--
-- perfume_size_stock.quantity is the source of truth; perfume_stock_logs is the audit trail.
-- Every change should go through one function that writes both in one transaction.
-- This lists every size whose current quantity differs from the last quantity recorded in the log,
-- i.e. stock that changed without leaving a trace. No rows = the two tables agree.

SELECT s.perfume_id,
       s.size_label,
       s.quantity       AS current_quantity,
       l.quantity_after AS last_logged_quantity
FROM perfume_size_stock s
LEFT JOIN LATERAL (
  SELECT quantity_after
  FROM perfume_stock_logs g
  WHERE g.perfume_id = s.perfume_id
    AND g.size_label = s.size_label
  ORDER BY g.created_at DESC
  LIMIT 1
) l ON true
WHERE l.quantity_after IS DISTINCT FROM s.quantity;

-- Note: a size that has never had a logged movement shows up with last_logged_quantity = NULL.
-- That's expected for stock entered before the log existed, not necessarily an error.
