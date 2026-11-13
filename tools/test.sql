\set ON_ERROR_STOP 1
\set backup `cat /tmp/v1backup.json`
-- users: first = owner, second = researcher (after promotion)
insert into auth.users(id,email,raw_user_meta_data) values ('11111111-1111-1111-1111-111111111111','dr@x.pk','{"full_name":"Dr Khan"}'),('22222222-2222-2222-2222-222222222222','res@x.pk','{}');
update public.profiles set role='researcher' where id='22222222-2222-2222-2222-222222222222';
select full_name, role from public.profiles order by role;

-- act as the owner through RLS
set role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
insert into public.patients(id,mrn,name,sex) values ('aaaaaaaa-0000-0000-0000-000000000001','CS-1','Test Patient','Female');
insert into public.operations(id,patient_id,age,urgency,intervention_weight,weight_kg,height_cm,creatinine,target_inr,surgery_date,procedure_category,aki,discharge_status)
 values ('bbbbbbbb-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001',68,'Urgent','Two procedures',60,155,1.4,'2.0–3.0','2026-03-10','CABG','Yes','Alive');
select 'calc' t, bmi, bsa, crcl, euroscore2 from public.operations;
insert into public.inr_readings(operation_id,date,inr) values ('bbbbbbbb-0000-0000-0000-000000000001','2026-04-01',1.5),('bbbbbbbb-0000-0000-0000-000000000001','2026-04-11',2.5),('bbbbbbbb-0000-0000-0000-000000000001','2026-04-21',3.5);
update public.operations set syntax_dominance='R', syntax_diffuse='{13}' where id='bbbbbbbb-0000-0000-0000-000000000001';
insert into public.syntax_lesions(operation_id,lesion_no,segments,heavy_calcification) values ('bbbbbbbb-0000-0000-0000-000000000001',1,'{6,7}',true);
insert into public.syntax_lesions(operation_id,lesion_no,segments,total_occlusion,occlusion_over_3m,blunt_stump) values ('bbbbbbbb-0000-0000-0000-000000000001',2,'{2}',true,true,true);
select 'right dom' t, ttr, syntax_score, syntax_category from public.operations;
update public.operations set syntax_dominance='L' where id='bbbbbbbb-0000-0000-0000-000000000001';
select 'left dom' t, syntax_score, syntax_category from public.operations;
update public.patients set sex='Male' where id='aaaaaaaa-0000-0000-0000-000000000001';
select 'sex->male' t, crcl, euroscore2 from public.operations;
select "MR No","Patient name","Procedure","Complications" from reporting.case_log;
-- import v1 backup twice
select public.import_v1(:'backup'::jsonb) as first_import;
select public.import_v1(:'backup'::jsonb)->>'skipped_already_imported' as second_import_skipped;
select p.mrn, o.legacy_id is not null legacy, o.euroscore2, o.crcl, o.ttr, o.syntax_score, o.prior_mi, o.ai_unverified, p.ai_unverified pai,
  (select count(*) from public.grafts g where g.operation_id=o.id) grafts, (select count(*) from public.followups f where f.operation_id=o.id) fu,
  (select name from public.surgeons s where s.id=o.surgeon_id) surgeon
 from public.operations o join public.patients p on p.id=o.patient_id where o.legacy_id is not null order by p.mrn;
select count(*) as audit_rows from public.audit_log;
reset role;
-- researcher: no base tables, only de-identified view
set role authenticated; select set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
select 'researcher sees patients' t, count(*) from public.patients;
select 'researcher sees case_log' t, count(*) from reporting.case_log;
select 'researcher sees research.dataset' t, count(*), min(case_id) like 'C%' from research.dataset;
reset role;
-- anonymous: nothing
set role anon; select set_config('request.jwt.claim.sub','',false);
-- anon is refused table access entirely (checked separately)
reset role;
set role anon; select 'anon ping works' t, public.ping() is not null ok;
reset role;
set role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
select 'owner stats' t, public.registry_stats();
