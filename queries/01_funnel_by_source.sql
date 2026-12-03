-- Funnel by lead source: how many leads reached each stage, and the
-- conversion from one stage to the next.
--
-- Uses lead_stage_history, so a lead that was qualified and later lost
-- still counts as "qualified". That is what a funnel should measure.

SET search_path TO crm;

WITH reached AS (
    SELECT l.source_id,
           count(*)                                                     AS leads,
           count(*) FILTER (WHERE h.stages ? 'contacted')               AS contacted,
           count(*) FILTER (WHERE h.stages ? 'qualified')               AS qualified,
           count(*) FILTER (WHERE h.stages ? 'site_visit_done')         AS site_visits,
           count(*) FILTER (WHERE h.stages ? 'booked')                  AS bookings
    FROM leads l
    CROSS JOIN LATERAL (
        SELECT jsonb_object_agg(stage, true) AS stages
        FROM lead_stage_history sh
        WHERE sh.lead_id = l.lead_id
    ) h
    GROUP BY l.source_id
)
SELECT s.name                                                     AS source,
       r.leads,
       r.contacted,
       r.qualified,
       r.site_visits,
       r.bookings,
       round(100.0 * r.contacted   / nullif(r.leads, 0), 1)       AS contact_rate_pct,
       round(100.0 * r.qualified   / nullif(r.contacted, 0), 1)   AS qualify_rate_pct,
       round(100.0 * r.site_visits / nullif(r.qualified, 0), 1)   AS visit_rate_pct,
       round(100.0 * r.bookings    / nullif(r.site_visits, 0), 1) AS visit_to_booking_pct,
       round(100.0 * r.bookings    / nullif(r.leads, 0), 2)       AS lead_to_booking_pct
FROM reached r
JOIN lead_sources s USING (source_id)
ORDER BY lead_to_booking_pct DESC;
