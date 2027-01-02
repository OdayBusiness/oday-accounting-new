-- Make setup cloning idempotent and repair partial target activity setups.
create or replace function public.oday_clone_activity_accounting_setup(
 p_organization_id uuid,p_source_activity_id uuid,p_target_activity_id uuid
) returns void language plpgsql security definer set search_path=''
as $function$
declare v_source_settings public.organization_settings%rowtype;
begin
 if not public.oday_is_platform_admin() then raise exception 'هذه العملية متاحة لمالك المنصة فقط'; end if;
 if p_source_activity_id=p_target_activity_id then return; end if;
 if not exists(select 1 from public.organization_activities where organization_id=p_organization_id and activity_type_id=p_target_activity_id and status='active') then raise exception 'النشاط المستهدف غير مفعّل للمؤسسة'; end if;

 create temporary table if not exists pg_temp.oday_activity_account_map(old_id uuid primary key,new_id uuid not null) on commit drop;
 truncate table pg_temp.oday_activity_account_map;
 insert into pg_temp.oday_activity_account_map(old_id,new_id)
 select s.id,t.id from public.chart_of_accounts s join public.chart_of_accounts t
 on t.organization_id=s.organization_id and t.activity_type_id=p_target_activity_id and t.account_code=s.account_code
 where s.organization_id=p_organization_id and s.activity_type_id=p_source_activity_id;

 insert into public.chart_of_accounts(id,organization_id,activity_type_id,parent_id,account_code,name_ar,name_en,account_type,normal_balance,is_group,is_system,is_active,allow_manual_entries,created_at,updated_at)
 select gen_random_uuid(),s.organization_id,p_target_activity_id,null,s.account_code,s.name_ar,s.name_en,s.account_type,s.normal_balance,s.is_group,s.is_system,s.is_active,s.allow_manual_entries,now(),now()
 from public.chart_of_accounts s
 where s.organization_id=p_organization_id and s.activity_type_id=p_source_activity_id
 and not exists(select 1 from public.chart_of_accounts t where t.organization_id=s.organization_id and t.activity_type_id=p_target_activity_id and t.account_code=s.account_code);

 truncate table pg_temp.oday_activity_account_map;
 insert into pg_temp.oday_activity_account_map(old_id,new_id)
 select s.id,t.id from public.chart_of_accounts s join public.chart_of_accounts t
 on t.organization_id=s.organization_id and t.activity_type_id=p_target_activity_id and t.account_code=s.account_code
 where s.organization_id=p_organization_id and s.activity_type_id=p_source_activity_id;

 update public.chart_of_accounts target set parent_id=parent_map.new_id
 from pg_temp.oday_activity_account_map self_map
 join public.chart_of_accounts source on source.id=self_map.old_id
 join pg_temp.oday_activity_account_map parent_map on parent_map.old_id=source.parent_id
 where target.id=self_map.new_id and target.organization_id=p_organization_id and target.activity_type_id=p_target_activity_id;

 if not exists(select 1 from public.tax_codes where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  insert into public.tax_codes(organization_id,activity_type_id,code,name_ar,name_en,rate,tax_kind,is_recoverable,is_inclusive,effective_from,effective_to,is_active,tax_account_id,sales_tax_account_id,purchase_tax_account_id)
  select t.organization_id,p_target_activity_id,t.code,t.name_ar,t.name_en,t.rate,t.tax_kind,t.is_recoverable,t.is_inclusive,t.effective_from,t.effective_to,t.is_active,tm.new_id,sm.new_id,pm.new_id
  from public.tax_codes t left join pg_temp.oday_activity_account_map tm on tm.old_id=t.tax_account_id
  left join pg_temp.oday_activity_account_map sm on sm.old_id=t.sales_tax_account_id
  left join pg_temp.oday_activity_account_map pm on pm.old_id=t.purchase_tax_account_id
  where t.organization_id=p_organization_id and t.activity_type_id=p_source_activity_id;
 end if;

 if not exists(select 1 from public.fiscal_years where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  create temporary table if not exists pg_temp.oday_activity_year_map(old_id uuid primary key,new_id uuid not null) on commit drop;
  truncate table pg_temp.oday_activity_year_map;
  insert into pg_temp.oday_activity_year_map(old_id,new_id) select id,gen_random_uuid() from public.fiscal_years where organization_id=p_organization_id and activity_type_id=p_source_activity_id;
  insert into public.fiscal_years(id,organization_id,activity_type_id,name,starts_on,ends_on,status,created_at,closed_at,closed_by,reopened_at,reopened_by)
  select ym.new_id,y.organization_id,p_target_activity_id,y.name,y.starts_on,y.ends_on,y.status,now(),y.closed_at,y.closed_by,y.reopened_at,y.reopened_by
  from public.fiscal_years y join pg_temp.oday_activity_year_map ym on ym.old_id=y.id
  where y.organization_id=p_organization_id and y.activity_type_id=p_source_activity_id;
  insert into public.fiscal_periods(organization_id,activity_type_id,fiscal_year_id,name,starts_on,ends_on,status,closed_at,closed_by,reopened_at,reopened_by)
  select p.organization_id,p_target_activity_id,ym.new_id,p.name,p.starts_on,p.ends_on,p.status,p.closed_at,p.closed_by,p.reopened_at,p.reopened_by
  from public.fiscal_periods p join pg_temp.oday_activity_year_map ym on ym.old_id=p.fiscal_year_id
  where p.organization_id=p_organization_id and p.activity_type_id=p_source_activity_id;
 end if;

 if not exists(select 1 from public.organization_settings where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  select * into v_source_settings from public.organization_settings where organization_id=p_organization_id and activity_type_id=p_source_activity_id limit 1;
  if found then
   insert into public.organization_settings(organization_id,activity_type_id,base_currency,decimal_places,fiscal_year_start_month,costing_method,allow_negative_stock,payroll_expense_account_id,payroll_payable_account_id,payroll_deductions_account_id,sales_returns_account_id,purchase_returns_account_id,fx_gain_account_id,fx_loss_account_id,inventory_adjustment_account_id)
   values(p_organization_id,p_target_activity_id,v_source_settings.base_currency,v_source_settings.decimal_places,v_source_settings.fiscal_year_start_month,v_source_settings.costing_method,v_source_settings.allow_negative_stock,
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.payroll_expense_account_id),
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.payroll_payable_account_id),
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.payroll_deductions_account_id),
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.sales_returns_account_id),
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.purchase_returns_account_id),
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.fx_gain_account_id),
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.fx_loss_account_id),
    (select new_id from pg_temp.oday_activity_account_map where old_id=v_source_settings.inventory_adjustment_account_id));
  end if;
 end if;
end;
$function$;
revoke all on function public.oday_clone_activity_accounting_setup(uuid,uuid,uuid) from public,anon;
grant execute on function public.oday_clone_activity_accounting_setup(uuid,uuid,uuid) to authenticated;
