-- Pre-sales speed to lead: how fast each rep makes the first call after a
-- lead is assigned, and whether faster response converts better.
--
-- Speed to lead is the single biggest lever in real estate pre-sales:
-- portal leads enquire with several brokers at once.

SET search_path TO crm;

WITH first_touch AS (
    SELECT l.lead_id,
           l.owner_id,
           l.created_at,
           min(a.created_at) AS first_call_at
    FROM leads l
    LEFT JOIN activities a
           ON a.lead_id = l.lead_id
          AND a.user_id = l.owner_id
    GROUP BY l.lead_id, l.owner_id, l.created_at
),
timed AS (
    SELECT ft.*,
           extract(epoch FROM ft.first_call_at - ft.created_at) / 60 AS minutes_to_call,
           EXISTS (SELECT 1 FROM lead_stage_history h
                   WHERE h.lead_id = ft.lead_id AND h.stage = 'qualified') AS qualified
    FROM first_touch ft
)
-- Per rep
SELECT u.full_name                                                       AS rep,
       count(*)                                                          AS leads,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY minutes_to_call)::numeric, 1)
                                                                         AS median_minutes_to_call,
       round(100.0 * count(*) FILTER (WHERE minutes_to_call <= 15) / count(*), 1)
                                                                         AS called_within_15_min_pct,
       count(*) FILTER (WHERE first_call_at IS NULL)                     AS never_called,
       round(100.0 * count(*) FILTER (WHERE qualified) / count(*), 1)    AS qualified_pct
FROM timed t
JOIN users u ON u.user_id = t.owner_id
GROUP BY u.full_name
ORDER BY median_minutes_to_call;

-- Does speed matter? Qualification rate by response-time band.
SELECT CASE
           WHEN minutes_to_call IS NULL THEN '5. never called'
           WHEN minutes_to_call <= 5    THEN '1. within 5 min'
           WHEN minutes_to_call <= 30   THEN '2. 5 to 30 min'
           WHEN minutes_to_call <= 120  THEN '3. 30 min to 2 h'
           ELSE                              '4. over 2 h'
       END                                                            AS response_band,
       count(*)                                                       AS leads,
       round(100.0 * count(*) FILTER (WHERE qualified) / count(*), 1) AS qualified_pct
FROM (
    SELECT ft.lead_id,
           extract(epoch FROM ft.first_call_at - ft.created_at) / 60 AS minutes_to_call,
           EXISTS (SELECT 1 FROM lead_stage_history h
                   WHERE h.lead_id = ft.lead_id AND h.stage = 'qualified') AS qualified
    FROM (
        SELECT l.lead_id, l.created_at, min(a.created_at) AS first_call_at
        FROM leads l
        LEFT JOIN activities a ON a.lead_id = l.lead_id AND a.user_id = l.owner_id
        GROUP BY l.lead_id, l.created_at
    ) ft
) banded
GROUP BY 1
ORDER BY 1;
