#!/bin/sh
# Runs database/create.sql at the first start of an empty Postgres volume,
# with the two role passwords from .env, so the trial's database has the same
# roles, owners and schema as a production install.
set -eu
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  -v foxtrail_password="$FOXTRAIL_DB_PASSWORD" \
  -v devlake_password="$DEVLAKE_DB_PASSWORD" \
  -f /foxtrail/create.sql
