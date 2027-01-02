-- Ensure each active activity has a branch and branch-bound operational resources.
create or replace function public.oday_set_master_activity_scope()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid;
begin
 if new.activity_type_id is null then
  v_activity:=public.oday_current_activity_id(new.organization_id);
  if v_activity is null then select o.activity_type_id into v_activity from public.organizations o where o.id=new.organization_id; end if;
  new.activity_type_id:=v_activity;
 end if;
 if new.activity_type_id is null or not exists(select 1 from public.organization_activities oa where oa.organization_id=new.organization_id and oa.activity_type_id=new.activity_type_id and oa.status='active') then
  raise exception 'السجل مرتبط بنشاط غير مفعّل للمؤسسة';
 end if;
 if auth.uid() is not null and not public.oday_is_platform_admin() and new.activity_type_id is distinct from public.oday_current_activity_id(new.organization_id) then
  raise exception 'لا يمكن إنشاء أو تعديل بيانات نشاط آخر من مساحة النشاط الحالية';
 end if;
 return new;
end;
$function$;

create or replace function public.oday_ensure_activity_default_branch()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_name text; v_code text; v_is_main boolean;
begin
 if new.status<>'active' then return new; end if;
 if exists(select 1 from public.branches b where b.organization_id=new.organization_id and b.activity_type_id=new.activity_type_id and b.is_active) then return new; end if;
 select a.name_ar into v_name from public.activity_types a where a.id=new.activity_type_id;
 v_code:='ACT-'||upper(substr(replace(new.activity_type_id::text,'-',''),1,8));
 select not exists(select 1 from public.branches b where b.organization_id=new.organization_id and b.is_main) into v_is_main;
 insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
 values(new.organization_id,coalesce(v_name,'الفرع الرئيسي'),v_code,v_is_main,true,new.activity_type_id)
 on conflict(organization_id,branch_code) do nothing;
 return new;
end;
$function$;
drop trigger if exists organization_activities_default_branch on public.organization_activities;
create trigger organization_activities_default_branch after insert or update of status on public.organization_activities
for each row execute function public.oday_ensure_activity_default_branch();

alter table public.warehouses drop constraint if exists warehouses_organization_id_code_key;
alter table public.warehouses add constraint warehouses_org_branch_code_key unique(organization_id,branch_id,code);
alter table public.cash_accounts drop constraint if exists cash_accounts_organization_id_code_key;
alter table public.cash_accounts add constraint cash_accounts_org_branch_code_key unique(organization_id,branch_id,code);

create or replace function public.oday_set_default_activity_branch()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid;
begin
 if new.branch_id is null then
  v_activity:=public.oday_current_activity_id(new.organization_id);
  if v_activity is null then select o.activity_type_id into v_activity from public.organizations o where o.id=new.organization_id; end if;
  select b.id into new.branch_id from public.branches b where b.organization_id=new.organization_id and b.activity_type_id=v_activity and b.is_active order by b.is_main desc,b.created_at limit 1;
 end if;
 if new.branch_id is null or not exists(select 1 from public.branches b where b.id=new.branch_id and b.organization_id=new.organization_id and b.is_active and (auth.uid() is null or public.oday_is_platform_admin() or b.activity_type_id=public.oday_current_activity_id(new.organization_id))) then
  raise exception 'يجب ربط السجل بفرع تابع للنشاط الحالي';
 end if;
 return new;
end;
$function$;
drop trigger if exists warehouses_set_default_activity_branch on public.warehouses;
create trigger warehouses_set_default_activity_branch before insert or update of organization_id,branch_id on public.warehouses for each row execute function public.oday_set_default_activity_branch();
drop trigger if exists cash_accounts_set_default_activity_branch on public.cash_accounts;
create trigger cash_accounts_set_default_activity_branch before insert or update of organization_id,branch_id on public.cash_accounts for each row execute function public.oday_set_default_activity_branch();

update public.warehouses w set branch_id=b.id from public.branches b where w.organization_id=b.organization_id and b.activity_type_id=(select o.activity_type_id from public.organizations o where o.id=w.organization_id) and w.branch_id is null and b.is_active;
update public.cash_accounts c set branch_id=b.id from public.branches b where c.organization_id=b.organization_id and b.activity_type_id=(select o.activity_type_id from public.organizations o where o.id=c.organization_id) and c.branch_id is null and b.is_active;
alter table public.warehouses alter column branch_id set not null;
alter table public.cash_accounts alter column branch_id set not null;

do $block$
declare r record; v_def text; v_new text;
begin
 for r in select p.oid,p.proname,pg_get_functiondef(p.oid) definition from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('oday_initialize_org_accounting','oday_initialize_org_accounting_extensions','oday_initialize_org_inventory_accounts','oday_initialize_org_payroll_accounts') loop
  v_def:=r.definition;
  v_new:=replace(v_def,'on conflict (organization_id,account_code)','on conflict (organization_id,activity_type_id,account_code)');
  v_new:=replace(v_new,'on conflict (organization_id) do nothing','on conflict (organization_id,activity_type_id) do nothing');
  v_new:=replace(v_new,'on conflict (organization_id,name) do nothing','on conflict (organization_id,activity_type_id,name) do nothing');
  v_new:=replace(v_new,'on conflict (organization_id,fiscal_year_id,name) do nothing','on conflict (organization_id,activity_type_id,fiscal_year_id,name) do nothing');
  v_new:=replace(v_new,'on conflict (organization_id,code) do nothing','on conflict (organization_id,branch_id,code) do nothing');
  if v_new is distinct from v_def then execute v_new; end if;
 end loop;
end;
$block$;

create or replace function public.oday_validate_cash_account_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid;
begin
 if new.branch_id is null then
  v_activity:=public.oday_current_activity_id(new.organization_id);
  if v_activity is null then select o.activity_type_id into v_activity from public.organizations o where o.id=new.organization_id; end if;
  select b.id into new.branch_id from public.branches b where b.organization_id=new.organization_id and b.activity_type_id=v_activity and b.is_active order by b.is_main desc,b.created_at limit 1;
 end if;
 select b.activity_type_id into v_activity from public.branches b where b.id=new.branch_id and b.organization_id=new.organization_id and b.is_active=true;
 if v_activity is null then raise exception 'يجب ربط الصندوق بفرع نشط'; end if;
 if not exists(select 1 from public.chart_of_accounts a where a.id=new.account_id and a.organization_id=new.organization_id and a.activity_type_id=v_activity) then raise exception 'الحساب المرتبط بالصندوق لا يتبع نشاط الفرع'; end if;
 return new;
end;
$function$;

create or replace function public.oday_clone_activity_accounting_setup(p_organization_id uuid,p_source_activity_id uuid,p_target_activity_id uuid)
returns void language plpgsql security definer set search_path=''
as $function$
declare v_source_settings public.organization_settings%rowtype; v_branch_id uuid; v_cash_account_id uuid; v_activity_name text;
begin
 if not public.oday_is_platform_admin() then raise exception 'هذه العملية متاحة لمالك المنصة فقط'; end if;
 if p_source_activity_id=p_target_activity_id then return; end if;
 if not exists(select 1 from public.organization_activities where organization_id=p_organization_id and activity_type_id=p_target_activity_id and status='active') then raise exception 'النشاط المستهدف غير مفعّل للمؤسسة'; end if;
 create temporary table if not exists pg_temp.oday_activity_account_map(old_id uuid primary key,new_id uuid not null) on commit drop;
 truncate table pg_temp.oday_activity_account_map;
 insert into pg_temp.oday_activity_account_map(old_id,new_id) select s.id,t.id from public.chart_of_accounts s join public.chart_of_accounts t on t.organization_id=s.organization_id and t.activity_type_id=p_target_activity_id and t.account_code=s.account_code where s.organization_id=p_organization_id and s.activity_type_id=p_source_activity_id;
 insert into public.chart_of_accounts(id,organization_id,activity_type_id,parent_id,account_code,name_ar,name_en,account_type,normal_balance,is_group,is_system,is_active,allow_manual_entries,created_at,updated_at)
 select gen_random_uuid(),s.organization_id,p_target_activity_id,null,s.account_code,s.name_ar,s.name_en,s.account_type,s.normal_balance,s.is_group,s.is_system,s.is_active,s.allow_manual_entries,now(),now()
 from public.chart_of_accounts s where s.organization_id=p_organization_id and s.activity_type_id=p_source_activity_id and not exists(select 1 from public.chart_of_accounts t where t.organization_id=s.organization_id and t.activity_type_id=p_target_activity_id and t.account_code=s.account_code);
 truncate table pg_temp.oday_activity_account_map;
 insert into pg_temp.oday_activity_account_map(old_id,new_id) select s.id,t.id from public.chart_of_accounts s join public.chart_of_accounts t on t.organization_id=s.organization_id and t.activity_type_id=p_target_activity_id and t.account_code=s.account_code where s.organization_id=p_organization_id and s.activity_type_id=p_source_activity_id;
 update public.chart_of_accounts target set parent_id=parent_map.new_id from pg_temp.oday_activity_account_map self_map join public.chart_of_accounts source on source.id=self_map.old_id join pg_temp.oday_activity_account_map parent_map on parent_map.old_id=source.parent_id where target.id=self_map.new_id and target.organization_id=p_organization_id and target.activity_type_id=p_target_activity_id;
 if not exists(select 1 from public.tax_codes where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  insert into public.tax_codes(organization_id,activity_type_id,code,name_ar,name_en,rate,tax_kind,is_recoverable,is_inclusive,effective_from,effective_to,is_active,tax_account_id,sales_tax_account_id,purchase_tax_account_id)
  select t.organization_id,p_target_activity_id,t.code,t.name_ar,t.name_en,t.rate,t.tax_kind,t.is_recoverable,t.is_inclusive,t.effective_from,t.effective_to,t.is_active,tm.new_id,sm.new_id,pm.new_id from public.tax_codes t left join pg_temp.oday_activity_account_map tm on tm.old_id=t.tax_account_id left join pg_temp.oday_activity_account_map sm on sm.old_id=t.sales_tax_account_id left join pg_temp.oday_activity_account_map pm on pm.old_id=t.purchase_tax_account_id where t.organization_id=p_organization_id and t.activity_type_id=p_source_activity_id;
 end if;
 if not exists(select 1 from public.fiscal_years where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  create temporary table if not exists pg_temp.oday_activity_year_map(old_id uuid primary key,new_id uuid not null) on commit drop;
  truncate table pg_temp.oday_activity_year_map;
  insert into pg_temp.oday_activity_year_map(old_id,new_id) select id,gen_random_uuid() from public.fiscal_years where organization_id=p_organization_id and activity_type_id=p_source_activity_id;
  insert into public.fiscal_years(id,organization_id,activity_type_id,name,starts_on,ends_on,status,created_at,closed_at,closed_by,reopened_at,reopened_by) select ym.new_id,y.organization_id,p_target_activity_id,y.name,y.starts_on,y.ends_on,y.status,now(),y.closed_at,y.closed_by,y.reopened_at,y.reopened_by from public.fiscal_years y join pg_temp.oday_activity_year_map ym on ym.old_id=y.id where y.organization_id=p_organization_id and y.activity_type_id=p_source_activity_id;
  insert into public.fiscal_periods(organization_id,activity_type_id,fiscal_year_id,name,starts_on,ends_on,status,closed_at,closed_by,reopened_at,reopened_by) select p.organization_id,p_target_activity_id,ym.new_id,p.name,p.starts_on,p.ends_on,p.status,p.closed_at,p.closed_by,p.reopened_at,p.reopened_by from public.fiscal_periods p join pg_temp.oday_activity_year_map ym on ym.old_id=p.fiscal_year_id where p.organization_id=p_organization_id and p.activity_type_id=p_source_activity_id;
 end if;
 if not exists(select 1 from public.organization_settings where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  select * into v_source_settings from public.organization_settings where organization_id=p_organization_id and activity_type_id=p_source_activity_id limit 1;
  if found then
   insert into public.organization_settings(organization_id,activity_type_id,base_currency,decimal_places,fiscal_year_start_month,costing_method,allow_negative_stock,payroll_expense_account_id,payroll_payable_account_id,payroll_deductions_account_id,sales_returns_account_id,purchase_returns_account_id,fx_gain_account_id,fx_loss_account_id,inventory_adjustment_account_id)
   values(p_organization_id,p_target_activity_id,v_source_settings.base_currency,v_source_settings.decimal_places,v_source_settings.fiscal_year_start_month,v_source_settings.costing_method,v_source_settings.allow_negative_stock,(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.payroll_expense_account_id),(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.payroll_payable_account_id),(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.payroll_deductions_account_id),(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.sales_returns_account_id),(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.purchase_returns_account_id),(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.fx_gain_account_id),(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.fx_loss_account_id),(select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.inventory_adjustment_account_id));
  end if;
 end if;
 select b.id into v_branch_id from public.branches b where b.organization_id=p_organization_id and b.activity_type_id=p_target_activity_id and b.is_active order by b.is_main desc,b.created_at limit 1;
 select a.name_ar into v_activity_name from public.activity_types a where a.id=p_target_activity_id;
 if exists(select 1 from public.activity_modules am where am.activity_type_id=p_target_activity_id and am.module_code='inventory' and am.is_enabled) then
  insert into public.warehouses(organization_id,branch_id,code,name,is_default,is_active) values(p_organization_id,v_branch_id,'MAIN',coalesce(v_activity_name,'المستودع')||' - المستودع الرئيسي',true,true) on conflict(organization_id,branch_id,code) do nothing;
 end if;
 if exists(select 1 from public.activity_modules am where am.activity_type_id=p_target_activity_id and am.module_code='cash' and am.is_enabled) then
  select id into v_cash_account_id from public.chart_of_accounts where organization_id=p_organization_id and activity_type_id=p_target_activity_id and account_code='1110' and is_active and not is_group;
  if v_cash_account_id is not null then insert into public.cash_accounts(organization_id,branch_id,account_id,code,name,account_kind,is_active) values(p_organization_id,v_branch_id,v_cash_account_id,'CASH-001','الصندوق الرئيسي','cash',true) on conflict(organization_id,branch_id,code) do nothing; end if;
 end if;
end;
$function$;
revoke all on function public.oday_clone_activity_accounting_setup(uuid,uuid,uuid) from public,anon;
grant execute on function public.oday_clone_activity_accounting_setup(uuid,uuid,uuid) to authenticated;
