-- Inventory position per project and configuration: units sold, unsold,
-- blocked, sell-through and the average realised price per sq ft.

SET search_path TO crm;

SELECT p.name                                                           AS project,
       u.configuration,
       count(*)                                                         AS total_units,
       count(b.booking_id)                                              AS sold,
       count(*) FILTER (WHERE b.booking_id IS NULL AND NOT u.is_blocked) AS available,
       count(*) FILTER (WHERE u.is_blocked)                             AS blocked,
       round(100.0 * count(b.booking_id)
             / nullif(count(*) FILTER (WHERE NOT u.is_blocked), 0), 1)  AS sell_through_pct,
       round(avg(b.agreement_value_inr::numeric / u.carpet_area_sqft))  AS avg_realised_psf,
       round(avg(u.base_price_inr::numeric / u.carpet_area_sqft))       AS avg_list_psf,
       sum(b.agreement_value_inr)                                       AS sales_value_inr
FROM units u
JOIN projects p USING (project_id)
LEFT JOIN bookings b
       ON b.unit_id = u.unit_id
      AND b.status = 'active'
GROUP BY ROLLUP (p.name, u.configuration)
ORDER BY p.name NULLS LAST, u.configuration NULLS LAST;
