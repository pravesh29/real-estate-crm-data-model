#!/usr/bin/env bash
# Build the database from scratch, load the synthetic data and run every report.
#
#   ./run_all.sh                 # uses database "crm_demo" on the default server
#   PGDATABASE=mydb ./run_all.sh # or any libpq connection settings
set -euo pipefail

cd "$(dirname "$0")"
export PGDATABASE="${PGDATABASE:-crm_demo}"
PSQL=(psql -X -q -v ON_ERROR_STOP=1 -P pager=off)

echo "Creating schema..."
"${PSQL[@]}" -f schema/01_schema.sql

echo "Loading synthetic data..."
python3 data/generate_seed.py | "${PSQL[@]}"

for report in queries/*.sql; do
    echo
    echo "=== ${report}"
    "${PSQL[@]}" -f "${report}"
done
