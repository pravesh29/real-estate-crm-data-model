-- Cost per lead, per site visit and per booking for each paid source,
-- by quarter. Spend and outcomes are aggregated separately and then joined,
-- so one side never multiplies the other.

SET search_path TO crm;

WITH spend AS (
    SELECT c.source_id,
           date_trunc('quarter', cs.spend_date)::date AS quarter,
           sum(cs.amount_inr)                        AS spend_inr
    FROM campaign_spend cs
    JOIN campaigns c USING (campaign_id)
    GROUP BY 1, 2
),
outcomes AS (
    SELECT l.source_id,
           date_trunc('quarter', l.created_at)::date                         AS quarter,
           count(*)                                                          AS leads,
           count(*) FILTER (WHERE EXISTS (
               SELECT 1 FROM lead_stage_history h
               WHERE h.lead_id = l.lead_id AND h.stage = 'site_visit_done')) AS site_visits,
           count(*) FILTER (WHERE EXISTS (
               SELECT 1 FROM bookings b
               WHERE b.lead_id = l.lead_id AND b.status = 'active'))         AS bookings
    FROM leads l
    GROUP BY 1, 2
)
SELECT s.name                                              AS source,
       to_char(sp.quarter, 'YYYY-"Q"Q')                    AS quarter,
       sp.spend_inr,
       o.leads,
       o.site_visits,
       o.bookings,
       round(sp.spend_inr::numeric / nullif(o.leads, 0))       AS cost_per_lead,
       round(sp.spend_inr::numeric / nullif(o.site_visits, 0)) AS cost_per_site_visit,
       round(sp.spend_inr::numeric / nullif(o.bookings, 0))    AS cost_per_booking
FROM spend sp
JOIN lead_sources s USING (source_id)
LEFT JOIN outcomes o USING (source_id, quarter)
ORDER BY sp.quarter, cost_per_booking NULLS LAST;
