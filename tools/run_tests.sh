#!/bin/sh
# Rebuilds a scratch database from the migrations and runs tools/test.sql against it.
P="psql -h /tmp/pgsock -p 5433 -U postgres -v ON_ERROR_STOP=1 -q"
$P -c "drop database if exists cr2" && $P -c "create database cr2" || exit 1
for f in tools/supabase_stub.sql supabase/migrations/000*.sql; do $P -d cr2 -f "$f" || { echo "FAIL $f"; exit 1; }; done
psql -h /tmp/pgsock -p 5433 -U postgres -d cr2 -q -x -f tools/test.sql
