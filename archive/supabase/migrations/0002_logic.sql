-- CardioReg 2.0 — automatic calculations, audit trail, access rules

-- ---------- Housekeeping triggers ----------
create or replace function public.touch_row() returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  new.updated_by := coalesce(auth.uid(), new.updated_by);
  return new;
end $$;

create or replace function public.write_audit() returns trigger language plpgsql security definer set search_path = public as $$
declare diff jsonb;
begin
  if tg_op = 'INSERT' then diff := to_jsonb(new);
  else
    select jsonb_object_agg(n.key, jsonb_build_object('old', o.value, 'new', n.value)) into diff
    from jsonb_each(to_jsonb(new)) n join jsonb_each(to_jsonb(old)) o using (key)
    where n.value is distinct from o.value and n.key not in ('updated_at','updated_by');
    if diff is null then return new; end if;
  end if;
  insert into public.audit_log(table_name, row_id, action, changed_fields, changed_by)
  values (tg_table_name, new.id, case when tg_op = 'UPDATE' and new.deleted_at is not null and old.deleted_at is null then 'DELETE' else tg_op end, diff, auth.uid());
  return new;
end $$;

do $$ declare t text; begin
  foreach t in array array['surgeons','patients','operations','grafts','inr_readings','syntax_lesions','followups'] loop
    execute format('create trigger %I before update on public.%I for each row execute function public.touch_row()', t||'_touch', t);
    execute format('create trigger %I after insert or update on public.%I for each row execute function public.write_audit()', t||'_audit', t);
  end loop;
end $$;

-- ---------- Clinical calculations (same formulas as the tested v1 app) ----------
create or replace function public.lv_grade(o public.operations) returns int language sql immutable as $$
  select case
    when o.lv_function like 'Moderate%' then 1 when o.lv_function like 'Poor%' then 2 when o.lv_function like 'Very%' then 3
    when o.lv_function is not null then 0
    when o.lvef is null then 0 when o.lvef > 50 then 0 when o.lvef > 30 then 1 when o.lvef > 20 then 2 else 3 end $$;

-- EuroSCORE II (Nashef et al. 2012). Returns % predicted mortality, or null if age/sex/urgency/weight missing.
create or replace function public.euroscore2(o public.operations, sex text) returns numeric language plpgsql immutable as $$
declare lp numeric := -5.324537;
begin
  if o.age is null or sex is null or o.urgency is null or o.intervention_weight is null then return null; end if;
  lp := lp + 0.0285181 * (case when o.age <= 60 then 1 else o.age - 59 end);
  if sex = 'Female' then lp := lp + 0.2196434; end if;
  if o.dialysis = 'Yes' then lp := lp + 0.6421508;
  elsif o.crcl is not null then lp := lp + case when o.crcl <= 50 then 0.8592256 when o.crcl <= 85 then 0.303553 else 0 end; end if;
  if o.pvd = 'Yes' then lp := lp + 0.5360268; end if;
  if o.poor_mobility = 'Yes' then lp := lp + 0.2407181; end if;
  if o.prior_cardiac_surgery = 'Yes' or o.redo = 'Yes' then lp := lp + 1.118599; end if;
  if o.copd = 'Yes' then lp := lp + 0.1886564; end if;
  if o.endocarditis = 'Yes' then lp := lp + 0.6194522; end if;
  if o.critical_preop = 'Yes' then lp := lp + 1.086517; end if;
  if o.diabetes = 'Insulin' then lp := lp + 0.3542749; end if;
  lp := lp + case o.nyha when 'II' then 0.1070545 when 'III' then 0.2958358 when 'IV' then 0.5597929 else 0 end;
  if o.ccs = '4' then lp := lp + 0.2226147; end if;
  lp := lp + (array[0, 0.3150652, 0.8084096, 0.9346919])[public.lv_grade(o) + 1];
  if o.prior_mi in ('≤21 days','22–90 days') then lp := lp + 0.1528943; end if;
  if o.pasp >= 55 then lp := lp + 0.3491475; elsif o.pasp >= 31 then lp := lp + 0.1788899; end if;
  lp := lp + case o.urgency when 'Urgent' then 0.3174673 when 'Emergency' then 0.7039121 when 'Salvage' then 1.362947 else 0 end;
  lp := lp + case o.intervention_weight when 'Single non-CABG' then 0.0062118 when 'Two procedures' then 0.5521478 when 'Three or more' then 0.9724533 else 0 end;
  if o.thoracic_aorta = 'Yes' then lp := lp + 0.6527205; end if;
  return round(100 / (1 + exp(-lp)), 2);
end $$;

-- Time in therapeutic range, Rosendaal linear interpolation (gaps > 120 days skipped).
create or replace function public.ttr_for(op_id uuid, target text) returns numeric language plpgsql stable as $$
declare lo numeric; hi numeric; m text[]; prev record; cur record; d int; j int; v numeric; tot int := 0; n_in int := 0;
begin
  m := regexp_match(coalesce(target,''), '(\d+(?:\.\d+)?)\D+(\d+(?:\.\d+)?)');
  if m is null then return null; end if;
  lo := m[1]::numeric; hi := m[2]::numeric; prev := null;
  for cur in select date, inr as val from public.inr_readings where operation_id = op_id and deleted_at is null order by date loop
    if prev is not null then
      d := cur.date - prev.date;
      if d > 0 and d <= 120 then
        for j in 0 .. d - 1 loop
          v := prev.val + (cur.val - prev.val) * j / d; tot := tot + 1;
          if v >= lo and v <= hi then n_in := n_in + 1; end if;
        end loop;
      end if;
    end if;
    prev := cur;
  end loop;
  return case when tot = 0 then null else round(100.0 * n_in / tot) end;
end $$;

-- SYNTAX segment weights (right / left dominance), per the published SYNTAX table.
create table public.syntax_segments (seg text primary key, name text not null, w_right numeric, w_left numeric);
insert into public.syntax_segments values
 ('1','RCA proximal',1,0),('2','RCA mid',1,0),('3','RCA distal',1,0),('4','PDA (from RCA)',1,null),
 ('16','PLB from RCA',0.5,null),('16a','PLB 1st',0.5,null),('16b','PLB 2nd',0.5,null),('16c','PLB 3rd',0.5,null),
 ('5','Left main',5,6),('6','LAD proximal',3.5,3.5),('7','LAD mid',2.5,2.5),('8','LAD apical',1,1),
 ('9','1st diagonal',1,1),('9a','1st diagonal a',1,1),('10','2nd diagonal',0.5,0.5),('10a','2nd diagonal a',0.5,0.5),
 ('11','LCx proximal',1.5,2.5),('12','Intermediate / ramus',1,1),('12a','1st OM',1,1),('12b','2nd OM',1,1),
 ('13','LCx distal',0.5,1.5),('14','L posterolateral',0.5,1),('14a','L posterolateral a',0.5,1),('14b','L posterolateral b',0.5,1),
 ('15','PDA (from LCx)',null,1);

create or replace function public.syntax_lesion_points(l public.syntax_lesions, dom text) returns numeric language sql stable as $$
  select coalesce((select sum(case when dom = 'L' then coalesce(w_left,0) else coalesce(w_right,0) end) from public.syntax_segments where seg = any(l.segments)),0)
           * (case when l.total_occlusion then 5 else 2 end)
       + (case when l.total_occlusion then (l.occlusion_over_3m::int + l.blunt_stump::int + l.bridging::int + greatest(l.nonvisible_beyond,0) + l.side_branch::int) else 0 end)
       + (case l.trifurcation when 1 then 3 when 2 then 4 when 3 then 5 when 4 then 6 else 0 end)
       + (case when l.bifurcation is null then 0 when l.bifurcation in ('A','B','C') then 1 else 2 end) + (case when l.bifurcation is not null and l.angle_under_70 then 1 else 0 end)
       + l.aorto_ostial::int + 2 * l.tortuosity::int + l.length_over_20::int + 2 * l.heavy_calcification::int + l.thrombus::int $$;

-- Recalculate every automatic field on an operation row.
create or replace function public.operations_calc() returns trigger language plpgsql as $$
declare psex text; n_les int;
begin
  select sex into psex from public.patients where id = new.patient_id;
  new.bmi := case when new.height_cm > 50 and new.weight_kg > 0 then round(new.weight_kg / (new.height_cm/100.0)^2, 1) end;
  new.bsa := case when new.height_cm > 50 and new.weight_kg > 0 then round(sqrt(new.height_cm * new.weight_kg / 3600.0), 2) end;
  new.crcl := case when new.age is not null and new.weight_kg > 0 and new.creatinine > 0 and psex is not null
                   then round((140 - new.age) * new.weight_kg * (case when psex = 'Female' then 0.85 else 1 end) / (72 * new.creatinine)) end;
  select count(*) into n_les from public.syntax_lesions where operation_id = new.id and deleted_at is null;
  if n_les > 0 or cardinality(new.syntax_diffuse) > 0 then
    new.syntax_score := coalesce((select sum(points) from public.syntax_lesions where operation_id = new.id and deleted_at is null),0) + cardinality(new.syntax_diffuse);
  end if;
  new.syntax_category := case when new.syntax_score is null then null when new.syntax_score <= 22 then 'Low (≤22)' when new.syntax_score <= 32 then 'Intermediate (23–32)' else 'High (≥33)' end;
  new.euroscore2 := public.euroscore2(new, psex);
  if tg_op = 'UPDATE' then new.ttr := public.ttr_for(new.id, new.target_inr); end if;
  return new;
end $$;
create trigger operations_calc before insert or update on public.operations for each row execute function public.operations_calc();

-- Child-table changes refresh the parent operation's scores.
create or replace function public.lesion_points() returns trigger language plpgsql as $$
begin
  new.points := public.syntax_lesion_points(new, (select coalesce(syntax_dominance,'R') from public.operations where id = new.operation_id));
  return new;
end $$;
create trigger syntax_points before insert or update on public.syntax_lesions for each row execute function public.lesion_points();

create or replace function public.refresh_parent_op() returns trigger language plpgsql as $$
begin
  update public.operations set updated_at = now() where id = coalesce(new.operation_id, old.operation_id);
  return null;
end $$;
create trigger syntax_refresh after insert or update or delete on public.syntax_lesions for each row execute function public.refresh_parent_op();
create trigger inr_refresh after insert or update or delete on public.inr_readings for each row execute function public.refresh_parent_op();

-- A change of sex on the patient re-scores their operations.
create or replace function public.patient_rescore() returns trigger language plpgsql as $$
begin
  if new.sex is distinct from old.sex then update public.operations set updated_at = now() where patient_id = new.id; end if;
  return null;
end $$;
create trigger patient_rescore after update on public.patients for each row execute function public.patient_rescore();

-- Changing dominance re-scores every lesion.
create or replace function public.dominance_rescore() returns trigger language plpgsql as $$
begin
  if new.syntax_dominance is distinct from old.syntax_dominance then
    update public.syntax_lesions set updated_at = now() where operation_id = new.id;
  end if;
  return null;
end $$;
create trigger dominance_rescore after update of syntax_dominance on public.operations for each row execute function public.dominance_rescore();

-- ---------- Logins: first person to sign up becomes the owner ----------
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''),
          case when not exists (select 1 from public.profiles) then 'owner'::public.app_role else 'data_entry'::public.app_role end);
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

create or replace function public.my_role() returns public.app_role language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid() $$;

-- ---------- Access rules (Row Level Security) ----------
-- clinical roles read/write records; only owner & surgeon delete; researchers see only the de-identified view.
do $$ declare t text; begin
  foreach t in array array['surgeons','patients','operations','grafts','inr_readings','syntax_lesions','followups','scans'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($p$create policy %I on public.%I for select to authenticated using (public.my_role() in ('owner','surgeon','resident','data_entry'))$p$, t||'_read', t);
    execute format($p$create policy %I on public.%I for insert to authenticated with check (public.my_role() in ('owner','surgeon','resident','data_entry'))$p$, t||'_insert', t);
    execute format($p$create policy %I on public.%I for update to authenticated using (public.my_role() in ('owner','surgeon','resident','data_entry'))$p$, t||'_update', t);
    execute format($p$create policy %I on public.%I for delete to authenticated using (public.my_role() in ('owner','surgeon'))$p$, t||'_delete', t);
  end loop;
end $$;

alter table public.profiles enable row level security;
create policy profiles_self on public.profiles for select to authenticated using (id = auth.uid() or public.my_role() = 'owner');
create policy profiles_owner on public.profiles for update to authenticated using (public.my_role() = 'owner');

alter table public.audit_log enable row level security;
create policy audit_owner on public.audit_log for select to authenticated using (public.my_role() in ('owner','surgeon'));

alter table public.syntax_segments enable row level security;
create policy segments_read on public.syntax_segments for select to authenticated using (true);
