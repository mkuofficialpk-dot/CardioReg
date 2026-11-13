-- Run once in Supabase SQL editor AFTER the migrations. Replace both passwords with long random ones.
-- excel_reader: Excel's live link (identifiable reports + de-identified data). ai_reader: Claude agent (de-identified only).
create role excel_reader login password 'REPLACE-WITH-LONG-RANDOM-PASSWORD-1' nosuperuser nocreatedb nocreaterole;
create role ai_reader login password 'REPLACE-WITH-LONG-RANDOM-PASSWORD-2' nosuperuser nocreatedb nocreaterole;
grant usage on schema reporting, research to excel_reader;
grant select on all tables in schema reporting, research to excel_reader;
grant usage on schema research to ai_reader;
grant select on all tables in schema research to ai_reader;
grant execute on function public.can_report(), public.can_research(), public.my_role() to excel_reader, ai_reader;
alter role excel_reader set statement_timeout = '60s';
alter role ai_reader set statement_timeout = '30s';
alter role ai_reader set default_transaction_read_only = on;
