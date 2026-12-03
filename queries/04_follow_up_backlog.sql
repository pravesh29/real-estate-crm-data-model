-- Follow-up backlog as of the report date: open follow-ups per owner,
-- how many are overdue, and how late the oldest one is.

SET search_path TO crm;

WITH as_of AS (
    SELECT as_of_date::timestamp + interval '1 day' - interval '1 second' AS ts
    FROM report_settings
)
SELECT u.full_name                                              AS owner,
       count(*)                                                 AS open_follow_ups,
       count(*) FILTER (WHERE f.due_at < a.ts)                  AS overdue,
       count(*) FILTER (WHERE f.due_at < a.ts - interval '3 days')
                                                                AS overdue_over_3_days,
       max(date_part('day', a.ts - f.due_at))
           FILTER (WHERE f.due_at < a.ts)                       AS oldest_overdue_days
FROM follow_ups f
CROSS JOIN as_of a
JOIN users u ON u.user_id = f.owner_id
WHERE f.completed_at IS NULL
GROUP BY u.full_name
ORDER BY overdue DESC, open_follow_ups DESC;
