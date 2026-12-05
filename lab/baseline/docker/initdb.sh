#!/bin/sh
# Added in this repository: runs once when the Postgres container is first
# initialized. Creates the development and test databases and loads schema.sql
# into both.
set -eu

for db in rocket-rides-atomic rocket-rides-atomic-test; do
  createdb -U "$POSTGRES_USER" "$db"
  psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$db" -f /schema/schema.sql
done
