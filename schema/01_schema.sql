-- Real estate CRM data model: lead -> site visit -> booking -> collections
-- PostgreSQL 14+
--
-- Design notes
--   * Every lead keeps its full stage history, so funnels are measured on
--     "reached this stage", not on the stage a lead happens to be in today.
--   * Marketing spend is stored per campaign per day, so cost per lead and
--     cost per booking can be cut by any period.
--   * A unit can have at most one active booking (partial unique index).
--   * Money is stored in whole rupees (bigint) to avoid rounding drift.
--   * report_settings.as_of_date pins "today" so every report is reproducible.

BEGIN;

DROP SCHEMA IF EXISTS crm CASCADE;
CREATE SCHEMA crm;
SET search_path TO crm;

-- ---------------------------------------------------------------------------
-- Reference data
-- ---------------------------------------------------------------------------

CREATE TABLE report_settings (
    id          boolean PRIMARY KEY DEFAULT true CHECK (id),  -- single row
    as_of_date  date NOT NULL
);

CREATE TABLE lead_sources (
    source_id     smallint PRIMARY KEY,
    name          text NOT NULL UNIQUE,
    channel_type  text NOT NULL CHECK (channel_type IN
                    ('website', 'portal', 'paid_search', 'paid_social',
                     'referral', 'walk_in', 'channel_partner')),
    is_paid       boolean NOT NULL
);

CREATE TABLE campaigns (
    campaign_id  integer PRIMARY KEY,
    source_id    smallint NOT NULL REFERENCES lead_sources,
    name         text NOT NULL,
    start_date   date NOT NULL,
    end_date     date NOT NULL,
    CHECK (end_date >= start_date)
);

CREATE TABLE campaign_spend (
    campaign_id  integer NOT NULL REFERENCES campaigns,
    spend_date   date NOT NULL,
    amount_inr   bigint NOT NULL CHECK (amount_inr >= 0),
    PRIMARY KEY (campaign_id, spend_date)
);

CREATE TABLE teams (
    team_id  smallint PRIMARY KEY,
    name     text NOT NULL UNIQUE
);

CREATE TABLE users (
    user_id    integer PRIMARY KEY,
    full_name  text NOT NULL,
    email      text NOT NULL UNIQUE,
    role       text NOT NULL CHECK (role IN
                 ('presales', 'sales', 'site_desk', 'manager', 'admin')),
    team_id    smallint REFERENCES teams,
    is_active  boolean NOT NULL DEFAULT true,
    joined_on  date NOT NULL
);

-- ---------------------------------------------------------------------------
-- Inventory
-- ---------------------------------------------------------------------------

CREATE TABLE projects (
    project_id    smallint PRIMARY KEY,
    name          text NOT NULL UNIQUE,
    city          text NOT NULL,
    micro_market  text NOT NULL,
    launch_date   date NOT NULL
);

CREATE TABLE units (
    unit_id           integer PRIMARY KEY,
    project_id        smallint NOT NULL REFERENCES projects,
    tower             text NOT NULL,
    floor             smallint NOT NULL CHECK (floor >= 0),
    unit_no           text NOT NULL,
    configuration     text NOT NULL CHECK (configuration IN ('2BHK', '3BHK', '4BHK')),
    carpet_area_sqft  integer NOT NULL CHECK (carpet_area_sqft > 0),
    base_price_inr    bigint NOT NULL CHECK (base_price_inr > 0),
    is_blocked        boolean NOT NULL DEFAULT false,  -- held back by management
    UNIQUE (project_id, tower, unit_no)
);

-- ---------------------------------------------------------------------------
-- Pre-sales: leads, activity, site visits
-- ---------------------------------------------------------------------------

CREATE TABLE leads (
    lead_id             integer PRIMARY KEY,
    created_at          timestamp NOT NULL,
    full_name           text NOT NULL,
    phone               text NOT NULL,          -- synthetic numbers only
    source_id           smallint NOT NULL REFERENCES lead_sources,
    campaign_id         integer REFERENCES campaigns,
    project_id          smallint REFERENCES projects,  -- project of interest
    configuration_pref  text CHECK (configuration_pref IN ('2BHK', '3BHK', '4BHK')),
    budget_max_inr      bigint CHECK (budget_max_inr > 0),
    owner_id            integer REFERENCES users,      -- current owner
    current_stage       text NOT NULL,
    lost_reason         text,
    CHECK ((current_stage = 'lost') = (lost_reason IS NOT NULL))
);

-- Allowed stages, in funnel order. Kept as a table so reports can sort by it.
CREATE TABLE lead_stages (
    stage       text PRIMARY KEY,
    sort_order  smallint NOT NULL UNIQUE,
    is_won      boolean NOT NULL DEFAULT false,
    is_closed   boolean NOT NULL DEFAULT false
);

ALTER TABLE leads
    ADD CONSTRAINT leads_current_stage_fk
    FOREIGN KEY (current_stage) REFERENCES lead_stages;

CREATE TABLE lead_stage_history (
    lead_id     integer NOT NULL REFERENCES leads,
    stage       text NOT NULL REFERENCES lead_stages,
    changed_at  timestamp NOT NULL,
    changed_by  integer REFERENCES users,
    PRIMARY KEY (lead_id, stage)   -- a lead reaches each stage at most once
);

CREATE TABLE lead_assignments (
    assignment_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    lead_id        integer NOT NULL REFERENCES leads,
    user_id        integer NOT NULL REFERENCES users,
    assigned_at    timestamp NOT NULL,
    method         text NOT NULL CHECK (method IN ('round_robin', 'manual', 'reassigned'))
);

CREATE TABLE activities (
    activity_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    lead_id        integer NOT NULL REFERENCES leads,
    user_id        integer NOT NULL REFERENCES users,
    activity_type  text NOT NULL CHECK (activity_type IN
                     ('call', 'whatsapp', 'email', 'meeting')),
    outcome        text NOT NULL CHECK (outcome IN
                     ('connected', 'not_reachable', 'busy', 'call_back', 'not_interested')),
    created_at     timestamp NOT NULL
);

CREATE TABLE follow_ups (
    follow_up_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    lead_id       integer NOT NULL REFERENCES leads,
    owner_id      integer NOT NULL REFERENCES users,
    due_at        timestamp NOT NULL,
    completed_at  timestamp
);

CREATE TABLE site_visits (
    site_visit_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    lead_id        integer NOT NULL REFERENCES leads,
    project_id     smallint NOT NULL REFERENCES projects,
    scheduled_for  timestamp NOT NULL,
    checked_in_at  timestamp,                   -- set by the site desk
    attended_by    integer REFERENCES users,
    outcome        text CHECK (outcome IN ('interested', 'thinking', 'not_interested'))
);

-- ---------------------------------------------------------------------------
-- Post-sales: bookings and collections
-- ---------------------------------------------------------------------------

CREATE TABLE bookings (
    booking_id           integer PRIMARY KEY,
    lead_id              integer NOT NULL REFERENCES leads,
    unit_id              integer NOT NULL REFERENCES units,
    booked_at            timestamp NOT NULL,
    booked_by            integer NOT NULL REFERENCES users,
    agreement_value_inr  bigint NOT NULL CHECK (agreement_value_inr > 0),
    status               text NOT NULL DEFAULT 'active'
                           CHECK (status IN ('active', 'cancelled')),
    cancelled_at         timestamp,
    CHECK ((status = 'cancelled') = (cancelled_at IS NOT NULL))
);

-- One active booking per unit.
CREATE UNIQUE INDEX bookings_one_active_per_unit
    ON bookings (unit_id) WHERE status = 'active';

CREATE TABLE installments (
    installment_id  integer PRIMARY KEY,
    booking_id      integer NOT NULL REFERENCES bookings,
    milestone       text NOT NULL,
    due_date        date NOT NULL,
    amount_due_inr  bigint NOT NULL CHECK (amount_due_inr > 0),
    UNIQUE (booking_id, milestone)
);

CREATE TABLE payments (
    payment_id      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    installment_id  integer NOT NULL REFERENCES installments,
    received_on     date NOT NULL,
    amount_inr      bigint NOT NULL CHECK (amount_inr > 0),
    mode            text NOT NULL CHECK (mode IN ('neft', 'rtgs', 'cheque', 'upi', 'home_loan'))
);

-- ---------------------------------------------------------------------------
-- Indexes for the report queries
-- ---------------------------------------------------------------------------

CREATE INDEX leads_created_at_idx      ON leads (created_at);
CREATE INDEX leads_source_idx          ON leads (source_id);
CREATE INDEX leads_owner_idx           ON leads (owner_id);
CREATE INDEX stage_history_stage_idx   ON lead_stage_history (stage, changed_at);
CREATE INDEX activities_lead_time_idx  ON activities (lead_id, created_at);
CREATE INDEX follow_ups_open_idx       ON follow_ups (owner_id, due_at) WHERE completed_at IS NULL;
CREATE INDEX site_visits_lead_idx      ON site_visits (lead_id);
CREATE INDEX installments_due_idx      ON installments (due_date);
CREATE INDEX payments_installment_idx  ON payments (installment_id);

INSERT INTO lead_stages (stage, sort_order, is_won, is_closed) VALUES
    ('new',                   1, false, false),
    ('contacted',             2, false, false),
    ('qualified',             3, false, false),
    ('site_visit_scheduled',  4, false, false),
    ('site_visit_done',       5, false, false),
    ('negotiation',           6, false, false),
    ('booked',                7, true,  true),
    ('lost',                  8, false, true);

COMMIT;
