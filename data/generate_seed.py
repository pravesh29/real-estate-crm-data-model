#!/usr/bin/env python3
"""Generate realistic, fully synthetic data for the CRM schema.

Writes PostgreSQL COPY statements to stdout:

    python3 data/generate_seed.py | psql -d crm_demo

Everything here is fictional: sources, projects, places, people, contact
details and amounts. Nothing refers to a real company, portal or person.
The run is deterministic (fixed random seed), so reports are reproducible.
Only the Python standard library is used.
"""

from __future__ import annotations

import argparse
import random
import sys
from datetime import date, datetime, timedelta

START = date(2025, 4, 1)
AS_OF = date(2026, 11, 30)


# name, channel_type, is_paid, share of leads, lead quality (0-1)
SOURCES = [
    ("Website",          "website",         False, 0.12, 0.70),
    ("Portal A",         "portal",          True,  0.18, 0.40),
    ("Portal B",         "portal",          True,  0.12, 0.38),
    ("Portal C",         "portal",          True,  0.08, 0.35),
    ("Search Ads",       "paid_search",     True,  0.16, 0.50),
    ("Social Ads",       "paid_social",     True,  0.20, 0.25),
    ("Referral",         "referral",        False, 0.05, 0.90),
    ("Walk-in",          "walk_in",         False, 0.03, 0.95),
    ("Channel Partner",  "channel_partner", False, 0.06, 0.75),
]
# average daily spend per paid source, INR
DAILY_SPEND = {"Portal A": 9000, "Portal B": 6500, "Portal C": 4500,
               "Search Ads": 14000, "Social Ads": 11000}

PROJECTS = [
    (1, "Aster Heights",    "Rivermark City", "Lakeside",      date(2025, 3, 15)),
    (2, "Banyan Greens",    "Rivermark City", "Hillcrest",     date(2025, 6, 1)),
    (3, "Cedar Residency",  "Northfield",     "Orchard Park",  date(2025, 9, 10)),
]
# configuration: (carpet area range sqft, price per sqft range INR)
CONFIGS = {
    "2BHK": ((850, 1050), (13500, 15500)),
    "3BHK": ((1250, 1550), (13500, 16000)),
    "4BHK": ((1900, 2300), (14500, 17000)),
}
LOST_REASONS = ["budget", "location", "bought elsewhere", "not reachable",
                "postponed purchase", "loan not approved", "fake enquiry"]
MILESTONES = [  # (name, share of agreement value, days after booking)
    ("Booking amount", 0.10, 0),
    ("Within 45 days", 0.15, 45),
    ("On foundation",  0.25, 180),
    ("On structure",   0.25, 360),
    ("On possession",  0.25, 720),
]


def esc(value) -> str:
    """Format one value for COPY text format."""
    if value is None:
        return r"\N"
    if isinstance(value, bool):
        return "t" if value else "f"
    text = str(value)
    return (text.replace("\\", "\\\\").replace("\t", "\\t")
                .replace("\n", "\\n").replace("\r", "\\r"))


class Copy:
    """Collect rows per table and write them as COPY blocks."""

    def __init__(self) -> None:
        self.tables: dict[str, tuple[list[str], list[list]]] = {}

    def add(self, table: str, columns: list[str], row: list) -> None:
        self.tables.setdefault(table, (columns, []))[1].append(row)

    def write(self, out) -> None:
        out.write("BEGIN;\nSET search_path TO crm;\n")
        for table, (columns, rows) in self.tables.items():
            out.write(f"COPY {table} ({', '.join(columns)}) FROM stdin;\n")
            for row in rows:
                out.write("\t".join(esc(v) for v in row) + "\n")
            out.write("\\.\n")
        out.write("COMMIT;\nANALYZE;\n")


def rand_ts(day: date, rng: random.Random, start_hour=9, end_hour=21) -> datetime:
    seconds = rng.randint(start_hour * 3600, end_hour * 3600 - 1)
    return datetime.combine(day, datetime.min.time()) + timedelta(seconds=seconds)


def phone(lead_id: int) -> str:
    # not a phone number at all, so it can never belong to a real person
    return f"TEST-{lead_id:07d}"


def generate(n_leads: int, seed: int) -> Copy:
    rng = random.Random(seed)
    c = Copy()

    c.add("report_settings", ["as_of_date"], [AS_OF])

    # --- sources and campaigns --------------------------------------------
    source_ids = {}
    for i, (name, channel, paid, _, _) in enumerate(SOURCES, start=1):
        source_ids[name] = i
        c.add("lead_sources", ["source_id", "name", "channel_type", "is_paid"],
              [i, name, channel, paid])

    campaigns = {}  # (source name, year, month) -> campaign_id
    campaign_id = 0
    month = START.replace(day=1)
    while month <= AS_OF:
        nxt = (month.replace(day=28) + timedelta(days=4)).replace(day=1)
        last = min(nxt - timedelta(days=1), AS_OF)
        for name, daily in DAILY_SPEND.items():
            campaign_id += 1
            campaigns[(name, month.year, month.month)] = campaign_id
            c.add("campaigns", ["campaign_id", "source_id", "name", "start_date", "end_date"],
                  [campaign_id, source_ids[name], f"{name} {month:%b %Y}", month, last])
            day = month
            while day <= last:
                amount = int(daily * rng.uniform(0.6, 1.4))
                if day.weekday() >= 5:
                    amount = int(amount * 1.3)  # weekend push
                c.add("campaign_spend", ["campaign_id", "spend_date", "amount_inr"],
                      [campaign_id, day, amount])
                day += timedelta(days=1)
        month = nxt

    # --- people --------------------------------------------------------------
    for team_id, name in [(1, "Pre-sales"), (2, "Sales"), (3, "Site desk"), (4, "Management")]:
        c.add("teams", ["team_id", "name"], [team_id, name])

    users = []  # (user_id, role)
    roles = (["presales"] * 5) + (["sales"] * 6) + (["site_desk"] * 2) + (["manager"] * 2)
    team_of = {"presales": 1, "sales": 2, "site_desk": 3, "manager": 4}
    label = {"presales": "Pre-sales Rep", "sales": "Sales Exec",
             "site_desk": "Site Desk", "manager": "Manager"}
    counter: dict[str, int] = {}
    for uid, role in enumerate(roles, start=1):
        counter[role] = counter.get(role, 0) + 1
        name = f"{label[role]} {counter[role]}"
        c.add("users", ["user_id", "full_name", "email", "role", "team_id", "is_active", "joined_on"],
              [uid, name, f"{name.lower().replace(' ', '.').replace('-', '')}@example.com",
               role, team_of[role], True, START - timedelta(days=rng.randint(30, 900))])
        users.append((uid, role))
    presales = [u for u, r in users if r == "presales"]
    sales = [u for u, r in users if r == "sales"]
    site_desk = [u for u, r in users if r == "site_desk"]
    # some reps respond faster than others
    speed = {u: rng.uniform(0.4, 1.8) for u in presales}

    # --- inventory -------------------------------------------------------------
    available: dict[tuple[int, str], list[tuple[int, int]]] = {}
    unit_id = 0
    for pid, name, city, market, launch in PROJECTS:
        c.add("projects", ["project_id", "name", "city", "micro_market", "launch_date"],
              [pid, name, city, market, launch])
        for tower in "ABC":
            for floor in range(1, 16):
                for pos, config in enumerate(["2BHK", "2BHK", "3BHK", "4BHK"], start=1):
                    unit_id += 1
                    (a_lo, a_hi), (p_lo, p_hi) = CONFIGS[config]
                    area = rng.randint(a_lo, a_hi)
                    price = area * rng.randint(p_lo, p_hi) + floor * 75_000
                    price = int(round(price, -4))
                    blocked = rng.random() < 0.03
                    c.add("units", ["unit_id", "project_id", "tower", "floor", "unit_no",
                                    "configuration", "carpet_area_sqft", "base_price_inr", "is_blocked"],
                          [unit_id, pid, tower, floor, f"{tower}-{floor:02d}{pos:02d}",
                           config, area, price, blocked])
                    if not blocked:
                        available.setdefault((pid, config), []).append((unit_id, price))
    for units in available.values():
        rng.shuffle(units)

    # --- leads -------------------------------------------------------------------
    weights = [s[3] for s in SOURCES]
    quality = {s[0]: s[4] for s in SOURCES}
    days = (AS_OF - START).days + 1
    rr = 0  # round-robin pointer
    booking_id = installment_id = 0
    stage_cols = ["lead_id", "stage", "changed_at", "changed_by"]

    for lead_id in range(1, n_leads + 1):
        src = rng.choices(SOURCES, weights=weights)[0][0]
        day = START + timedelta(days=min(days - 1, int(rng.random() ** 0.8 * days)))
        created = rand_ts(day, rng, 7, 23)
        launched = [p for p in PROJECTS if p[4] <= day]
        project_id = rng.choice(launched)[0]
        config = rng.choices(["2BHK", "3BHK", "4BHK"], weights=[0.45, 0.4, 0.15])[0]
        (a_lo, a_hi), (p_lo, p_hi) = CONFIGS[config]
        budget = int(round(a_hi * p_hi * rng.uniform(0.75, 1.25), -5))
        camp = campaigns.get((src, day.year, day.month))
        q = quality[src]

        owner = presales[rr % len(presales)]
        rr += 1
        history = [("new", created, None)]
        stage, lost_reason, t = "new", None, created

        c.add("lead_assignments", ["lead_id", "user_id", "assigned_at", "method"],
              [lead_id, owner, created + timedelta(seconds=rng.randint(5, 60)), "round_robin"])

        # first contact: response time depends on the rep and time of day
        delay = timedelta(minutes=rng.expovariate(1 / (12 * speed[owner])))
        if created.hour >= 21:
            delay += timedelta(hours=11)
        first_touch = created + delay
        reachable = rng.random() < 0.55 + 0.4 * q

        def advance(new_stage: str, at: datetime, by: int | None) -> None:
            nonlocal stage, t
            stage, t = new_stage, at
            history.append((new_stage, at, by))

        n_calls = rng.randint(1, 3) if not reachable else rng.randint(2, 7)
        call_t = first_touch
        for k in range(n_calls):
            if call_t.date() > AS_OF:
                break
            connected = reachable and (k > 0 or rng.random() < 0.7)
            outcome = "connected" if connected else rng.choice(["not_reachable", "busy", "call_back"])
            c.add("activities", ["lead_id", "user_id", "activity_type", "outcome", "created_at"],
                  [lead_id, owner, "call" if k % 3 != 2 else "whatsapp", outcome, call_t])
            call_t += timedelta(hours=rng.uniform(4, 60))

        if first_touch.date() <= AS_OF and reachable:
            advance("contacted", first_touch, owner)
            # slow first calls lose leads to competing brokers
            minutes = (first_touch - created).total_seconds() / 60
            speed_factor = 1.0 if minutes <= 5 else 0.9 if minutes <= 30 else 0.75 if minutes <= 120 else 0.6
            if rng.random() < (0.35 + 0.55 * q) * speed_factor:
                advance("qualified", t + timedelta(hours=rng.uniform(1, 48)), owner)
                if rng.random() < 0.30 + 0.5 * q:
                    sched_at = t + timedelta(hours=rng.uniform(2, 72))
                    visit_at = rand_ts((sched_at + timedelta(days=rng.randint(1, 10))).date(), rng, 10, 18)
                    advance("site_visit_scheduled", sched_at, owner)
                    showed_up = rng.random() < 0.55 + 0.35 * q and visit_at.date() <= AS_OF
                    attendee = rng.choice(sales)
                    c.add("site_visits", ["lead_id", "project_id", "scheduled_for", "checked_in_at",
                                          "attended_by", "outcome"],
                          [lead_id, project_id, visit_at,
                           visit_at + timedelta(minutes=rng.randint(-20, 40)) if showed_up else None,
                           rng.choice(site_desk) if showed_up else None,
                           rng.choice(["interested", "thinking", "not_interested"]) if showed_up else None])
                    if showed_up:
                        advance("site_visit_done", visit_at, attendee)
                        if rng.random() < 0.25 + 0.4 * q:
                            advance("negotiation", t + timedelta(days=rng.uniform(1, 12)), attendee)
                            pool = available.get((project_id, config), [])
                            book_at = t + timedelta(days=rng.uniform(1, 20))
                            if pool and rng.random() < 0.45 and book_at.date() <= AS_OF:
                                unit, price = pool.pop()
                                advance("booked", book_at, attendee)
                                booking_id += 1
                                value = int(round(price * rng.uniform(0.94, 1.0), -4))
                                cancelled = rng.random() < 0.05
                                cancel_at = book_at + timedelta(days=rng.randint(10, 60)) if cancelled else None
                                if cancel_at and cancel_at.date() > AS_OF:
                                    cancelled, cancel_at = False, None
                                if cancelled:
                                    pool.append((unit, price))  # unit goes back on sale
                                c.add("bookings", ["booking_id", "lead_id", "unit_id", "booked_at", "booked_by",
                                                   "agreement_value_inr", "status", "cancelled_at"],
                                      [booking_id, lead_id, unit, book_at, attendee, value,
                                       "cancelled" if cancelled else "active", cancel_at])
                                if not cancelled:
                                    payer_quality = rng.random()
                                    for milestone, share, offset in MILESTONES:
                                        installment_id += 1
                                        due = book_at.date() + timedelta(days=offset)
                                        amount = int(round(value * share, -2))
                                        c.add("installments", ["installment_id", "booking_id", "milestone",
                                                               "due_date", "amount_due_inr"],
                                              [installment_id, booking_id, milestone, due, amount])
                                        if due > AS_OF:
                                            continue
                                        if offset == 0 or rng.random() < 0.55 + 0.45 * payer_quality:
                                            paid_on = due + timedelta(days=max(0, int(rng.gauss(6, 15))))
                                            if paid_on > AS_OF:
                                                continue
                                            part = 1.0 if rng.random() < 0.85 else rng.uniform(0.4, 0.9)
                                            c.add("payments", ["installment_id", "received_on", "amount_inr", "mode"],
                                                  [installment_id, paid_on, int(round(amount * part, -2)),
                                                   rng.choice(["neft", "rtgs", "cheque", "upi", "home_loan"])])

        # leads that stall: open, or closed as lost after a while
        age_days = (AS_OF - t.date()).days
        if stage != "booked" and age_days > 21 and rng.random() < 0.75:
            lost_reason = "not reachable" if stage == "new" else rng.choice(LOST_REASONS)
            lost_at = t + timedelta(days=rng.uniform(7, min(age_days, 45)))
            history.append(("lost", lost_at, owner))
            stage = "lost"
        elif stage != "booked" and age_days <= 21:
            # open lead: a follow-up is pending, some of them overdue
            due = rand_ts(AS_OF + timedelta(days=rng.randint(-6, 5)), rng)
            c.add("follow_ups", ["lead_id", "owner_id", "due_at", "completed_at"],
                  [lead_id, owner, due, None])

        # completed follow-ups along the way
        for _ in range(rng.randint(0, 3)):
            due = created + timedelta(hours=rng.uniform(6, 240))
            if due.date() < AS_OF:
                c.add("follow_ups", ["lead_id", "owner_id", "due_at", "completed_at"],
                      [lead_id, owner, due, due + timedelta(hours=rng.expovariate(1 / 6))])

        c.add("leads", ["lead_id", "created_at", "full_name", "phone", "source_id", "campaign_id",
                        "project_id", "configuration_pref", "budget_max_inr", "owner_id",
                        "current_stage", "lost_reason"],
              [lead_id, created, f"Customer {lead_id:05d}", phone(lead_id), source_ids[src], camp,
               project_id, config, budget, owner, stage, lost_reason])
        for h_stage, h_at, h_by in history:
            c.add("lead_stage_history", stage_cols, [lead_id, h_stage, h_at, h_by])

    # leads must exist before rows that reference them
    order = ["report_settings", "lead_sources", "campaigns", "campaign_spend", "teams", "users",
             "projects", "units", "leads", "lead_stage_history", "lead_assignments", "activities",
             "follow_ups", "site_visits", "bookings", "installments", "payments"]
    c.tables = {name: c.tables[name] for name in order if name in c.tables}
    return c


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--leads", type=int, default=8000, help="number of leads (default 8000)")
    parser.add_argument("--seed", type=int, default=42, help="random seed (default 42)")
    args = parser.parse_args()
    generate(args.leads, args.seed).write(sys.stdout)


if __name__ == "__main__":
    main()
