-- Provision accounting defaults when an additional activity is approved,
-- and make activity-change approval update the primary activity coherently.
create or replace function public.oday_clone_activity_accounting_setup(
 p_organization_id uuid,p_source_activity_id uuid,p_target_activity_id uuid
) returns void language plpgsql security definer set search_path=''
as $function$
declare v_source_settings public.organization_settings%rowtype;
begin
 if not public.oday_is_platform_admin() then raise exception 'هذه العملية متاحة لمالك المنصة فقط'; end if;
 if p_source_activity_id=p_target_activity_id then return; end if;
 if not exists(select 1 from public.organization_activities where organization_id=p_organization_id and activity_type_id=p_target_activity_id and status='active') then
  raise exception 'النشاط المستهدف غير مفعّل للمؤسسة';
 end if;
 create temporary table if not exists pg_temp.oday_activity_account_map(old_id uuid primary key,new_id uuid not null) on commit drop;
 truncate table pg_temp.oday_activity_account_map;
 if not exists(select 1 from public.chart_of_accounts where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  insert into pg_temp.oday_activity_account_map(old_id,new_id)
  select id,gen_random_uuid() from public.chart_of_accounts where organization_id=p_organization_id and activity_type_id=p_source_activity_id;
  insert into public.chart_of_accounts(id,organization_id,activity_type_id,parent_id,account_code,name_ar,name_en,account_type,normal_balance,is_group,is_system,is_active,allow_manual_entries,created_at,updated_at)
  select m.new_id,a.organization_id,p_target_activity_id,null,a.account_code,a.name_ar,a.name_en,a.account_type,a.normal_balance,a.is_group,a.is_system,a.is_active,a.allow_manual_entries,now(),now()
  from public.chart_of_accounts a join pg_temp.oday_activity_account_map m on m.old_id=a.id
  where a.organization_id=p_organization_id and a.activity_type_id=p_source_activity_id;
  update public.chart_of_accounts target set parent_id=parent_map.new_id
  from pg_temp.oday_activity_account_map self_map
  join public.chart_of_accounts source on source.id=self_map.old_id
  join pg_temp.oday_activity_account_map parent_map on parent_map.old_id=source.parent_id
  where target.id=self_map.new_id and target.organization_id=p_organization_id and target.activity_type_id=p_target_activity_id;
 end if;
 if not exists(select 1 from public.tax_codes where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  insert into public.tax_codes(organization_id,activity_type_id,code,name_ar,name_en,rate,tax_kind,is_recoverable,is_inclusive,effective_from,effective_to,is_active,tax_account_id,sales_tax_account_id,purchase_tax_account_id)
  select t.organization_id,p_target_activity_id,t.code,t.name_ar,t.name_en,t.rate,t.tax_kind,t.is_recoverable,t.is_inclusive,t.effective_from,t.effective_to,t.is_active,tm.new_id,sm.new_id,pm.new_id
  from public.tax_codes t
  left join pg_temp.oday_activity_account_map tm on tm.old_id=t.tax_account_id
  left join pg_temp.oday_activity_account_map sm on sm.old_id=t.sales_tax_account_id
  left join pg_temp.oday_activity_account_map pm on pm.old_id=t.purchase_tax_account_id
  where t.organization_id=p_organization_id and t.activity_type_id=p_source_activity_id;
 end if;
 if not exists(select 1 from public.fiscal_years where organization_id=p_organization_id and activity_type_id=p_target_activity_id) then
  create temporary table if not exists pg_temp.oday_activity_year_map(old_id uuid primary key,new_id uuid not null) on commit drop;
  truncate table pg_temp.oday_activity_year_map;
  insert into pg_temp.oday_activity_year_map(old_id,new_id) select id,gen_random_uuid() from public.fiscal_years where organization_id=p_organization_id and activity_type_id=p_source_activity_id;
  insert into public.fiscal_years(id,organization_id,activity_type_id,name,starts_on,ends_on,status,created_at,closed_at,closed_by,reopened_at,reopened_by)
  select ym.new_id,y.organization_id,p_target_activity_id,y.name,y.starts_on,y.ends_on,y.status,now(),y.closed_at,y.closed_by,y.reopened_at,y.reopened_by from public.fiscal_years y join pg_temp.oday_activity_year_map ym on ym.old_id=y.id where y.organization_id=p_organization_id and y.activity_type_id=p_source_activity_id;
  insert into public.fiscal_periods(organization_id,activity_type_id,fiscal_year_id,name,starts_on,ends_on,status,closed_at,closed_by,reopened_at,reopened_by)
  select p.organization_id,p_target_activity_id,ym.new_id,p.name,p.starts_on,p.ends_on,p.status,p.closed_at,p.closed_by,p.reopened_at,p.reopened_by from public.fiscal_periods p join pg_temp.oday_activity_year_map ym on ym.old_id=p.fiscal_year_id where p.organization_id=p_organization_id and p.activity_type_id=p_source_activity_id;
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

create or replace function public.oday_review_activity_addition_request(p_request_id uuid,p_decision text,p_review_notes text default null)
returns uuid language plpgsql security definer set search_path=''
as $function$
declare v_req public.organization_activity_addition_requests%rowtype; v_activity_name text; v_branch_id uuid; v_source_activity_id uuid;
begin
 if not public.oday_is_platform_admin() then raise exception 'هذه العملية متاحة لمالك المنصة فقط'; end if;
 if p_decision not in ('approved','rejected') then raise exception 'قرار المراجعة غير صالح'; end if;
 select * into v_req from public.organization_activity_addition_requests where id=p_request_id for update;
 if not found or v_req.status<>'pending' then raise exception 'طلب إضافة النشاط غير موجود أو تمت مراجعته مسبقاً'; end if;
 if p_decision='approved' then
  if not exists(select 1 from public.organizations o where o.id=v_req.organization_id and o.status='active' and public.oday_has_valid_subscription(o.id)) then raise exception 'لا يمكن إضافة نشاط لمؤسسة موقوفة أو اشتراكها غير صالح'; end if;
  select a.name_ar into v_activity_name from public.activity_types a where a.id=v_req.requested_activity_type_id and a.is_active=true;
  if v_activity_name is null then raise exception 'النشاط المطلوب لم يعد متاحاً'; end if;
  select oa.activity_type_id into v_source_activity_id from public.organization_activities oa where oa.organization_id=v_req.organization_id and oa.status='active' and oa.is_primary=true limit 1;
  if v_source_activity_id is null then select activity_type_id into v_source_activity_id from public.organizations where id=v_req.organization_id; end if;
  insert into public.organization_activities(organization_id,activity_type_id,status,is_primary) values(v_req.organization_id,v_req.requested_activity_type_id,'active',false)
  on conflict(organization_id,activity_type_id) do update set status='active',is_primary=false,activated_at=now();
  select b.id into v_branch_id from public.branches b where b.organization_id=v_req.organization_id and b.activity_type_id=v_req.requested_activity_type_id and b.is_active=true order by b.is_main desc,b.created_at limit 1;
  if v_branch_id is null then
   insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
   values(v_req.organization_id,v_activity_name,'ACT-'||upper(substr(v_req.requested_activity_type_id::text,1,8)),false,true,v_req.requested_activity_type_id) returning id into v_branch_id;
  end if;
  perform public.oday_clone_activity_accounting_setup(v_req.organization_id,v_source_activity_id,v_req.requested_activity_type_id);
 end if;
 update public.organization_activity_addition_requests set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),review_notes=nullif(trim(coalesce(p_review_notes,'')),''),updated_at=now() where id=p_request_id;
 insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
 values(v_req.organization_id,auth.uid(),'activity_addition_'||p_decision,'organization_activity_addition_request',p_request_id::text,
 jsonb_build_object('requested_activity_type_id',v_req.requested_activity_type_id,'branch_id',v_branch_id,'review_notes',p_review_notes));
 return p_request_id;
end;
$function$;
revoke all on function public.oday_review_activity_addition_request(uuid,text,text) from public,anon;
grant execute on function public.oday_review_activity_addition_request(uuid,text,text) to authenticated;

create or replace function public.oday_review_activity_change_request(p_request_id uuid,p_decision text,p_review_notes text default null)
returns void language plpgsql security definer set search_path=''
as $function$
declare v_request public.organization_activity_requests%rowtype; v_old_activity_id uuid; v_activity_name text; v_branch_id uuid;
begin
 if not public.oday_is_platform_admin() then raise exception 'Access denied'; end if;
 if p_decision not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
 select * into v_request from public.organization_activity_requests where id=p_request_id for update;
 if not found or v_request.status<>'pending' then raise exception 'Pending activity change request not found'; end if;
 if p_decision='approved' then
  if not exists(select 1 from public.organizations o where o.id=v_request.organization_id and o.status='active' and public.oday_has_valid_subscription(o.id)) then raise exception 'Cannot change activity for a suspended organization or invalid subscription'; end if;
  select a.name_ar into v_activity_name from public.activity_types a where a.id=v_request.requested_activity_type_id and a.is_active=true;
  if v_activity_name is null then raise exception 'Requested activity is no longer active'; end if;
  select oa.activity_type_id into v_old_activity_id from public.organization_activities oa where oa.organization_id=v_request.organization_id and oa.is_primary=true limit 1;
  if v_old_activity_id is null then select activity_type_id into v_old_activity_id from public.organizations where id=v_request.organization_id; end if;
  update public.organization_activities set is_primary=false,status='inactive' where organization_id=v_request.organization_id and activity_type_id=v_old_activity_id;
  insert into public.organization_activities(organization_id,activity_type_id,status,is_primary) values(v_request.organization_id,v_request.requested_activity_type_id,'active',true)
  on conflict(organization_id,activity_type_id) do update set status='active',is_primary=true,activated_at=now();
  update public.organizations set activity_type_id=v_request.requested_activity_type_id,updated_at=now() where id=v_request.organization_id and status='active';
  if not found then raise exception 'Organization is not active'; end if;
  select b.id into v_branch_id from public.branches b where b.organization_id=v_request.organization_id and b.activity_type_id=v_request.requested_activity_type_id and b.is_active=true order by b.is_main desc,b.created_at limit 1;
  if v_branch_id is null then
   insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
   values(v_request.organization_id,v_activity_name,'ACT-'||upper(substr(v_request.requested_activity_type_id::text,1,8)),false,true,v_request.requested_activity_type_id) returning id into v_branch_id;
  end if;
  perform public.oday_clone_activity_accounting_setup(v_request.organization_id,v_old_activity_id,v_request.requested_activity_type_id);
 end if;
 update public.organization_activity_requests set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),review_notes=nullif(trim(coalesce(p_review_notes,'')),''),updated_at=now() where id=p_request_id;
 insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
 values(v_request.organization_id,auth.uid(),case when p_decision='approved' then 'activity_change_approved' else 'activity_change_rejected' end,
 'organization_activity_request',p_request_id::text,jsonb_build_object('current_activity_type_id',v_request.current_activity_type_id,'requested_activity_type_id',v_request.requested_activity_type_id,'new_branch_id',v_branch_id,'review_notes',p_review_notes));
end;
$function$;
revoke all on function public.oday_review_activity_change_request(uuid,text,text) from public,anon;
grant execute on function public.oday_review_activity_change_request(uuid,text,text) to authenticated;
