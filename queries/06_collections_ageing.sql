-- Collections ageing as of the report date: what is due and unpaid,
-- bucketed by days overdue, per project.
--
-- Partial payments are netted against their installment, so an installment
-- that is 80% paid shows only the remaining 20% as outstanding.

SET search_path TO crm;

WITH as_of AS (
    SELECT as_of_date FROM report_settings
),
installment_balance AS (
    SELECT i.installment_id,
           i.booking_id,
           i.due_date,
           i.amount_due_inr,
           coalesce(sum(pay.amount_inr), 0)                    AS paid_inr,
           i.amount_due_inr - coalesce(sum(pay.amount_inr), 0) AS outstanding_inr
    FROM installments i
    CROSS JOIN as_of a
    LEFT JOIN payments pay
           ON pay.installment_id = i.installment_id
          AND pay.received_on <= a.as_of_date
    WHERE i.due_date <= a.as_of_date
    GROUP BY i.installment_id, i.booking_id, i.due_date, i.amount_due_inr
),
aged AS (
    SELECT p.name AS project,
           ib.outstanding_inr,
           a.as_of_date - ib.due_date AS days_overdue
    FROM installment_balance ib
    CROSS JOIN as_of a
    JOIN bookings b ON b.booking_id = ib.booking_id AND b.status = 'active'
    JOIN units u    ON u.unit_id = b.unit_id
    JOIN projects p ON p.project_id = u.project_id
    WHERE ib.outstanding_inr > 0
)
SELECT coalesce(project, 'All projects')                                       AS project,
       count(*)                                                                AS unpaid_installments,
       sum(outstanding_inr) FILTER (WHERE days_overdue <= 30)                  AS due_0_30_inr,
       sum(outstanding_inr) FILTER (WHERE days_overdue BETWEEN 31 AND 60)      AS due_31_60_inr,
       sum(outstanding_inr) FILTER (WHERE days_overdue BETWEEN 61 AND 90)      AS due_61_90_inr,
       sum(outstanding_inr) FILTER (WHERE days_overdue > 90)                   AS due_over_90_inr,
       sum(outstanding_inr)                                                    AS total_outstanding_inr
FROM aged
GROUP BY ROLLUP (project)
ORDER BY project NULLS LAST;
