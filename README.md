# Real Estate CRM Data Model (sample)

A sample PostgreSQL data model for a residential real estate sales CRM, from the first enquiry to the last payment, with a synthetic data generator and six ready-to-run reports.

> **This is a learning and portfolio sample.** All data is generated and fictional: the lead sources ("Portal A", "Search Ads"), projects, places, people and contact details do not refer to any real company, product or person. The schema was written from scratch for this repository and is not taken from any employer's or client's system.

## What it covers

```mermaid
erDiagram
    lead_sources ||--o{ campaigns : runs
    campaigns ||--o{ campaign_spend : "spends daily"
    lead_sources ||--o{ leads : brings
    campaigns |o--o{ leads : "attributed to"
    users ||--o{ leads : owns
    leads ||--|{ lead_stage_history : "moves through"
    leads ||--o{ lead_assignments : "assigned via"
    leads ||--o{ activities : "calls, messages"
    leads ||--o{ follow_ups : "has"
    leads ||--o{ site_visits : "visits"
    projects ||--o{ units : contains
    projects ||--o{ site_visits : "at"
    leads ||--o{ bookings : "books"
    units ||--o{ bookings : "booked as"
    bookings ||--|{ installments : "payment plan"
    installments ||--o{ payments : "paid by"
```

**Pre-sales:** lead sources, campaigns and daily spend, leads, round-robin assignments, calls and follow-ups, site visits with check-in.
**Sales:** projects, unit inventory, bookings (one active booking per unit, enforced by a partial unique index).
**Post-sales:** payment plans by construction milestone, payments including partial ones, collections.

## Design decisions

| Decision | Why |
|---|---|
| Stage **history** table, not just a current stage | A funnel should count leads that *reached* a stage, even if they were lost later. |
| Spend stored **per campaign per day** | Cost per lead and cost per booking can be cut by any period without re-aggregating. |
| Partial unique index on active bookings | The database itself stops a unit being sold twice; a cancelled booking frees the unit. |
| Money in whole rupees (`bigint`) | No floating-point rounding drift in totals. |
| `report_settings.as_of_date` | Every report uses one pinned "today", so results are reproducible. |
| Check constraints for statuses | Invalid values never reach the table; `lost` always carries a reason. |

## Reports

| File | Question it answers |
|---|---|
| [`01_funnel_by_source.sql`](queries/01_funnel_by_source.sql) | Which sources convert, and where in the funnel do they drop? |
| [`02_cost_per_lead_and_booking.sql`](queries/02_cost_per_lead_and_booking.sql) | What does a lead, a site visit and a booking cost per paid source, by quarter? |
| [`03_presales_response_time.sql`](queries/03_presales_response_time.sql) | How fast does each rep call new leads, and does speed change conversion? |
| [`04_follow_up_backlog.sql`](queries/04_follow_up_backlog.sql) | Who has overdue follow-ups, and how late are they? |
| [`05_inventory_and_sales.sql`](queries/05_inventory_and_sales.sql) | Sell-through and realised price per sq ft by project and configuration. |
| [`06_collections_ageing.sql`](queries/06_collections_ageing.sql) | Outstanding dues in 0-30 / 31-60 / 61-90 / 90+ day buckets. |

### Sample output (synthetic data)

Speed to lead, from `03_presales_response_time.sql`:

| response_band | leads | qualified_pct |
|---|---:|---:|
| 1. within 5 min | 2951 | 45.4 |
| 2. 5 to 30 min | 3669 | 40.9 |
| 3. 30 min to 2 h | 340 | 33.5 |
| 4. over 2 h | 1040 | 29.3 |

## Run it

Needs PostgreSQL 14+ and Python 3.10+ (standard library only).

```bash
createdb crm_demo
./run_all.sh            # builds the schema, loads 8,000 synthetic leads, runs every report
```

Or step by step:

```bash
psql -d crm_demo -f schema/01_schema.sql
python3 data/generate_seed.py --leads 8000 --seed 42 | psql -d crm_demo
psql -d crm_demo -f queries/01_funnel_by_source.sql
```

GitHub Actions runs the whole build and a set of integrity checks on every push.

## Layout

```
schema/01_schema.sql        tables, constraints, indexes
data/generate_seed.py       deterministic synthetic data (COPY format)
queries/                    six report queries
run_all.sh                  build + load + run everything
.github/workflows/ci.yml    CI: Postgres 16 service, build, integrity checks
```

## License

MIT
