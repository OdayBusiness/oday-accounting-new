CREATE OR REPLACE FUNCTION public.oday_activity_reference_valid(p_organization_id uuid, p_reference_kind text, p_reference_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(public.oday_is_platform_admin(),false)
  or (
   auth.uid() is not null
   and public.oday_is_org_member(p_organization_id)
   and public.oday_has_valid_subscription(p_organization_id)
   and public.oday_current_activity_id(p_organization_id) is not null
   and (
    p_reference_id is null
    or case p_reference_kind
    when 'account' then exists(select 1 from public.chart_of_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'party' then exists(select 1 from public.parties x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'product' then exists(select 1 from public.products x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'tax_code' then exists(select 1 from public.tax_codes x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'fiscal_period' then exists(select 1 from public.fiscal_periods x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'cash_account' then exists(select 1 from public.cash_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'warehouse' then exists(select 1 from public.warehouses x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'employee' then exists(select 1 from public.employees x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'journal_entry' then exists(select 1 from public.journal_entries x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'sales_invoice' then exists(select 1 from public.sales_invoices x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'purchase_bill' then exists(select 1 from public.purchase_bills x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'sales_return' then exists(select 1 from public.sales_returns x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'purchase_return' then exists(select 1 from public.purchase_returns x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'expense' then exists(select 1 from public.expenses x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'inventory_adjustment' then exists(select 1 from public.inventory_adjustments x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'inventory_transfer' then exists(select 1 from public.inventory_transfers x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'production_order' then exists(select 1 from public.production_orders x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'payroll_run' then exists(select 1 from public.payroll_runs x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'opening_balance_batch' then exists(select 1 from public.opening_balance_batches x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'cash_transaction' then exists(select 1 from public.cash_transactions x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'bom' then exists(select 1 from public.product_boms x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'fiscal_year' then exists(select 1 from public.fiscal_years x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'sales_invoice_line' then exists(select 1 from public.sales_invoice_lines l join public.sales_invoices h on h.id=l.invoice_id and h.organization_id=l.organization_id where l.id=p_reference_id and l.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id) and exists(select 1 from public.products p where p.id=l.product_id and p.organization_id=l.organization_id and p.activity_type_id=public.oday_current_activity_id(p_organization_id)))
    when 'purchase_bill_line' then exists(select 1 from public.purchase_bill_lines l join public.purchase_bills h on h.id=l.bill_id and h.organization_id=l.organization_id where l.id=p_reference_id and l.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id) and exists(select 1 from public.products p where p.id=l.product_id and p.organization_id=l.organization_id and p.activity_type_id=public.oday_current_activity_id(p_organization_id)))
    when 'opening_balance_line' then exists(select 1 from public.opening_balance_lines l join public.opening_balance_batches b on b.id=l.batch_id and b.organization_id=l.organization_id where l.id=p_reference_id and l.organization_id=p_organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id))
    else false
    end
   )
  );
$function$
;

CREATE OR REPLACE FUNCTION public.oday_branch_matches_current_activity(p_organization_id uuid, p_branch_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(public.oday_is_platform_admin(),false)
  or (
   auth.uid() is not null
   and public.oday_current_activity_id(p_organization_id) is not null
   and p_branch_id is not null
   and exists(
    select 1 from public.branches b
    where b.id=p_branch_id
     and b.organization_id=p_organization_id
     and b.is_active=true
     and b.activity_type_id=public.oday_current_activity_id(p_organization_id)
   )
  );
$function$
;

CREATE OR REPLACE FUNCTION public.oday_ensure_activity_default_branch()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_name text;
 v_code text;
 v_branch_id uuid;
begin
 if new.status<>'active' then return new; end if;

 update public.branches
 set is_main=false
 where organization_id=new.organization_id
  and activity_type_id=new.activity_type_id
  and is_main=true and not is_active;

 select b.id into v_branch_id
 from public.branches b
 where b.organization_id=new.organization_id
  and b.activity_type_id=new.activity_type_id
  and b.is_active=true and b.is_main=true
 order by b.created_at
 limit 1;
 if v_branch_id is not null then return new; end if;

 select b.id into v_branch_id
 from public.branches b
 where b.organization_id=new.organization_id
  and b.activity_type_id=new.activity_type_id
  and b.is_active=true
 order by b.created_at
 limit 1;
 if v_branch_id is not null then
  update public.branches set is_main=false
   where organization_id=new.organization_id and activity_type_id=new.activity_type_id and is_main=true;
  update public.branches set is_main=true where id=v_branch_id;
  return new;
 end if;

 select a.name_ar into v_name from public.activity_types a where a.id=new.activity_type_id;
 v_code:='ACT-'||upper(substr(replace(new.activity_type_id::text,'-',''),1,8))||'-'||upper(substr(md5(clock_timestamp()::text||new.organization_id::text),1,4));
 insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
 values(new.organization_id,coalesce(v_name,'الفرع الرئيسي'),v_code,true,true,new.activity_type_id);
 return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.oday_report_consolidated_balance_sheet(p_organization_id uuid, p_as_of date)
 RETURNS TABLE(activity_type_id uuid, activity_name text, is_consolidated_total boolean, account_code text, account_name text, account_type text, balance numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or (not public.oday_is_platform_admin() and (
  not public.oday_is_org_member(p_organization_id) or not public.oday_has_valid_subscription(p_organization_id)
  or not public.oday_has_org_role(p_organization_id,array['owner','admin']))) then raise exception 'Access denied'; end if;
 if p_as_of is null then raise exception 'Balance sheet date is required'; end if;
 return query
 with activity_data as (
  select oa.activity_type_id,at.name_ar as activity_name,ca.account_code,ca.name_ar as account_name,ca.account_type,
   case when ca.normal_balance='debit' then coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)
    else coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0) end as balance
  from public.organization_activities oa
  join public.activity_types at on at.id=oa.activity_type_id 
  join public.chart_of_accounts ca on ca.organization_id=oa.organization_id and ca.activity_type_id=oa.activity_type_id and not ca.is_group
   and ca.account_type in ('asset','liability','equity')
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id and je.status='posted' and je.entry_date<=p_as_of
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=oa.activity_type_id)
  where oa.organization_id=p_organization_id and oa.status in ('active','inactive','archived')
  group by oa.activity_type_id,at.name_ar,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance
 )
 select d.activity_type_id,d.activity_name,false,d.account_code,d.account_name,d.account_type,d.balance from activity_data d
 union all
 select null::uuid,'إجمالي المؤسسة',true,d.account_code,d.account_name,d.account_type,sum(d.balance)
 from activity_data d group by d.account_code,d.account_name,d.account_type
 order by is_consolidated_total,account_code,activity_name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.oday_report_consolidated_income_statement(p_organization_id uuid, p_from date, p_to date)
 RETURNS TABLE(activity_type_id uuid, activity_name text, is_consolidated_total boolean, account_code text, account_name text, account_type text, amount numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or (not public.oday_is_platform_admin() and (
  not public.oday_is_org_member(p_organization_id) or not public.oday_has_valid_subscription(p_organization_id)
  or not public.oday_has_org_role(p_organization_id,array['owner','admin']))) then raise exception 'Access denied'; end if;
 if p_from is null or p_to is null or p_to<p_from then raise exception 'Invalid report date range'; end if;
 return query
 with activity_data as (
  select oa.activity_type_id,at.name_ar as activity_name,ca.account_code,ca.name_ar as account_name,ca.account_type,
   case when ca.account_type='revenue' then coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0)
    else coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0) end as amount
  from public.organization_activities oa
  join public.activity_types at on at.id=oa.activity_type_id 
  join public.chart_of_accounts ca on ca.organization_id=oa.organization_id and ca.activity_type_id=oa.activity_type_id and not ca.is_group
   and ca.account_type in ('revenue','expense')
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id and je.status='posted' and je.entry_date between p_from and p_to
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=oa.activity_type_id)
  where oa.organization_id=p_organization_id and oa.status in ('active','inactive','archived')
  group by oa.activity_type_id,at.name_ar,ca.account_code,ca.name_ar,ca.account_type
 )
 select d.activity_type_id,d.activity_name,false,d.account_code,d.account_name,d.account_type,d.amount from activity_data d
 union all
 select null::uuid,'إجمالي المؤسسة',true,d.account_code,d.account_name,d.account_type,sum(d.amount)
 from activity_data d group by d.account_code,d.account_name,d.account_type
 order by is_consolidated_total,account_code,activity_name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.oday_report_consolidated_trial_balance(p_organization_id uuid, p_from date, p_to date)
 RETURNS TABLE(activity_type_id uuid, activity_name text, is_consolidated_total boolean, account_code text, account_name text, account_type text, opening_debit numeric, opening_credit numeric, period_debit numeric, period_credit numeric, closing_debit numeric, closing_credit numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or (not public.oday_is_platform_admin() and (
  not public.oday_is_org_member(p_organization_id) or not public.oday_has_valid_subscription(p_organization_id)
  or not public.oday_has_org_role(p_organization_id,array['owner','admin']))) then raise exception 'Access denied'; end if;
 if p_from is null or p_to is null or p_to<p_from then raise exception 'Invalid report date range'; end if;
 return query
 with activity_data as (
  select oa.activity_type_id,at.name_ar as activity_name,ca.account_code,ca.name_ar as account_name,ca.account_type,
   greatest(coalesce(sum(case when je.id is not null and je.entry_date<p_from then jl.debit-jl.credit else 0 end),0),0) as opening_debit,
   greatest(coalesce(sum(case when je.id is not null and je.entry_date<p_from then jl.credit-jl.debit else 0 end),0),0) as opening_credit,
   coalesce(sum(case when je.id is not null and je.entry_date between p_from and p_to then jl.debit else 0 end),0) as period_debit,
   coalesce(sum(case when je.id is not null and je.entry_date between p_from and p_to then jl.credit else 0 end),0) as period_credit,
   greatest(coalesce(sum(case when je.id is not null and je.entry_date<=p_to then jl.debit-jl.credit else 0 end),0),0) as closing_debit,
   greatest(coalesce(sum(case when je.id is not null and je.entry_date<=p_to then jl.credit-jl.debit else 0 end),0),0) as closing_credit
  from public.organization_activities oa
  join public.activity_types at on at.id=oa.activity_type_id 
  join public.chart_of_accounts ca on ca.organization_id=oa.organization_id and ca.activity_type_id=oa.activity_type_id and not ca.is_group
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id and je.status='posted' and je.entry_date<=p_to
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=oa.activity_type_id)
  where oa.organization_id=p_organization_id and oa.status in ('active','inactive','archived')
  group by oa.activity_type_id,at.name_ar,ca.account_code,ca.name_ar,ca.account_type
 )
 select d.activity_type_id,d.activity_name,false,d.account_code,d.account_name,d.account_type,d.opening_debit,d.opening_credit,d.period_debit,d.period_credit,d.closing_debit,d.closing_credit
 from activity_data d
 union all
 select null::uuid,'إجمالي المؤسسة',true,d.account_code,d.account_name,d.account_type,
  greatest(sum(d.opening_debit-d.opening_credit),0),greatest(sum(d.opening_credit-d.opening_debit),0),sum(d.period_debit),sum(d.period_credit),greatest(sum(d.closing_debit-d.closing_credit),0),greatest(sum(d.closing_credit-d.closing_debit),0)
 from activity_data d group by d.account_code,d.account_name,d.account_type
 order by is_consolidated_total,account_code,activity_name;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.oday_review_activity_change_request(p_request_id uuid, p_decision text, p_review_notes text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_request public.organization_activity_requests%rowtype;
 v_old_activity_id uuid;
 v_activity_name text;
 v_branch_id uuid;
begin
 if not public.oday_is_platform_admin() then raise exception 'Access denied'; end if;
 if p_decision not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
 select * into v_request from public.organization_activity_requests where id=p_request_id for update;
 if not found or v_request.status<>'pending' then raise exception 'Pending activity change request not found'; end if;

 if p_decision='approved' then
  if not exists(select 1 from public.organizations o where o.id=v_request.organization_id
   and o.status='active' and public.oday_has_valid_subscription(o.id)) then
   raise exception 'Cannot change activity for a suspended organization or invalid subscription';
  end if;
  select a.name_ar into v_activity_name from public.activity_types a
   where a.id=v_request.requested_activity_type_id and a.is_active=true;
  if v_activity_name is null then raise exception 'Requested activity is no longer active'; end if;

  select oa.activity_type_id into v_old_activity_id from public.organization_activities oa
   where oa.organization_id=v_request.organization_id and oa.is_primary=true limit 1;
  if v_old_activity_id is null then
   select activity_type_id into v_old_activity_id from public.organizations where id=v_request.organization_id;
  end if;
  if v_old_activity_id=v_request.requested_activity_type_id then
   raise exception 'Requested activity is already the primary activity';
  end if;

  update public.organization_activities set is_primary=false,status='inactive'
   where organization_id=v_request.organization_id and activity_type_id=v_old_activity_id;
  insert into public.organization_activities(organization_id,activity_type_id,status,is_primary)
   values(v_request.organization_id,v_request.requested_activity_type_id,'active',true)
   on conflict(organization_id,activity_type_id)
   do update set status='active',is_primary=true,activated_at=now();

  update public.organizations set activity_type_id=v_request.requested_activity_type_id,updated_at=now()
   where id=v_request.organization_id and status='active';
  if not found then raise exception 'Organization is not active'; end if;

  select b.id into v_branch_id from public.branches b
   where b.organization_id=v_request.organization_id and b.activity_type_id=v_request.requested_activity_type_id
    and b.is_active=true order by b.is_main desc,b.created_at limit 1;
  if v_branch_id is null then
   insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
   values(v_request.organization_id,v_activity_name,
    'ACT-'||upper(substr(v_request.requested_activity_type_id::text,1,8)),false,true,
    v_request.requested_activity_type_id) returning id into v_branch_id;
  end if;

  update public.branches set is_main=false
   where organization_id=v_request.organization_id
    and activity_type_id=v_request.requested_activity_type_id and is_main=true;
  update public.branches set is_main=true where id=v_branch_id;
  perform public.oday_clone_activity_accounting_setup(
   v_request.organization_id,v_old_activity_id,v_request.requested_activity_type_id
  );

  update public.organization_activity_contexts
   set activity_type_id=v_request.requested_activity_type_id,updated_at=now()
   where organization_id=v_request.organization_id and activity_type_id=v_old_activity_id;
 end if;

 update public.organization_activity_requests set status=p_decision,reviewed_by=auth.uid(),
  reviewed_at=now(),review_notes=nullif(trim(coalesce(p_review_notes,'')),''),updated_at=now()
 where id=p_request_id;
 insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
 values(v_request.organization_id,auth.uid(),
  case when p_decision='approved' then 'activity_change_approved' else 'activity_change_rejected' end,
  'organization_activity_request',p_request_id::text,
  jsonb_build_object('current_activity_type_id',v_request.current_activity_type_id,
   'requested_activity_type_id',v_request.requested_activity_type_id,
   'new_branch_id',v_branch_id,'review_notes',p_review_notes));
end;
$function$
;

CREATE OR REPLACE FUNCTION public.oday_validate_activity_references_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v jsonb:=to_jsonb(new); o uuid:=(v->>'organization_id')::uuid;
begin
 if o is null then raise exception 'Organization is required for activity-scoped records'; end if;
 case tg_table_name
 when 'journal_entries' then
  if not public.oday_activity_reference_valid(o,'fiscal_period',(v->>'fiscal_period_id')::uuid)
   or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'reversal_of_entry_id')::uuid) then
   raise exception 'Journal entry references must belong to the selected activity';
  end if;
  if v->>'source_id' is not null then
   case v->>'source_module'
    when 'sales_invoice' then if not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'purchase_bill' then if not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'expense' then if not public.oday_activity_reference_valid(o,'expense',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'cash_transaction' then if not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'party_settlement' then if not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'payroll' then if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'purchase_return' then if not public.oday_activity_reference_valid(o,'purchase_return',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'sales_return' then if not public.oday_activity_reference_valid(o,'sales_return',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'inventory_adjustment' then if not public.oday_activity_reference_valid(o,'inventory_adjustment',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'inventory_transfer' then if not public.oday_activity_reference_valid(o,'inventory_transfer',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'production_order' then if not public.oday_activity_reference_valid(o,'production_order',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'opening_balance' then if not public.oday_activity_reference_valid(o,'opening_balance_batch',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'journal_reversal' then if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'payroll_payment' then null;
    else raise exception 'Unsupported journal source module: %',v->>'source_module';
   end case;
  elsif v->>'source_module' not in ('manual_journal','cash_transfer') then
   raise exception 'Journal source id is required for this source module';
  end if;
 when 'sales_invoices' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Sales invoice references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) then raise exception 'Sales invoice references must belong to the selected activity'; end if;
 when 'purchase_bills' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Purchase bill references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) then raise exception 'Purchase bill references must belong to the selected activity'; end if;
 when 'sales_returns' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'original_invoice_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Sales return references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'original_invoice_id')::uuid) then raise exception 'Sales return references must belong to the selected activity'; end if;
 when 'purchase_returns' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'original_bill_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Purchase return references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'original_bill_id')::uuid) then raise exception 'Purchase return references must belong to the selected activity'; end if;
 when 'expenses' then
  if not public.oday_activity_reference_valid(o,'account',(v->>'expense_account_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'tax_account_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Expense references must belong to the selected activity'; end if;
 when 'cash_transactions' then
  if not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'counter_account_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Cash transaction references must belong to the selected activity'; end if;
 when 'cash_accounts' then
  if not public.oday_activity_reference_valid(o,'account',(v->>'account_id')::uuid) then raise exception 'Cash account ledger must belong to the selected activity'; end if;
 when 'inventory_movements' then
  if not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid)
   or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then
   raise exception 'Inventory movement references must belong to the selected activity';
  end if;
  if (v->>'source_module') is null and (v->>'source_id') is not null
   or (v->>'source_module') is not null and (v->>'source_id') is null then
   raise exception 'Inventory movement source module and source id must be supplied together';
  end if;
  if v->>'source_id' is not null then
   case v->>'source_module'
    when 'sales_invoice' then if not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'purchase_bill' then if not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'sales_return' then if not public.oday_activity_reference_valid(o,'sales_return',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'purchase_return' then if not public.oday_activity_reference_valid(o,'purchase_return',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'inventory_adjustment' then if not public.oday_activity_reference_valid(o,'inventory_adjustment',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'inventory_transfer' then if not public.oday_activity_reference_valid(o,'inventory_transfer',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'opening_balance' then if not public.oday_activity_reference_valid(o,'opening_balance_batch',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'production_order' then if not public.oday_activity_reference_valid(o,'production_order',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    else raise exception 'Unsupported inventory movement source module: %',v->>'source_module';
   end case;
  end if;
 when 'inventory_adjustments' then
  if not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Adjustment references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'Adjustment warehouse must belong to the selected activity'; end if;
 when 'inventory_transfers' then
  if not public.oday_activity_reference_valid(o,'warehouse',(v->>'source_warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'destination_warehouse_id')::uuid) then raise exception 'Transfer warehouses must belong to the selected activity'; end if;
 when 'production_orders' then
  if not public.oday_activity_reference_valid(o,'product',(v->>'finished_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'finished_warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'overhead_account_id')::uuid) or not public.oday_activity_reference_valid(o,'bom',(v->>'bom_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Production order references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'product',(v->>'finished_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'finished_warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'overhead_account_id')::uuid) or not public.oday_activity_reference_valid(o,'bom',(v->>'bom_id')::uuid) then raise exception 'Production order references must belong to the selected activity'; end if;
 when 'sales_invoice_lines' then
  if not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'invoice_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Sales invoice line references must belong to the selected activity'; end if;
 when 'purchase_bill_lines' then
  if not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'bill_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Purchase bill line references must belong to the selected activity'; end if;
 when 'sales_return_lines' then
  if not public.oday_activity_reference_valid(o,'sales_return',(v->>'sales_return_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice_line',(v->>'original_invoice_line_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Sales return line references must belong to the selected activity'; end if;
 when 'purchase_return_lines' then
  if not public.oday_activity_reference_valid(o,'purchase_return',(v->>'purchase_return_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill_line',(v->>'original_bill_line_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Purchase return line references must belong to the selected activity'; end if;
 when 'inventory_adjustment_lines' then
  if not public.oday_activity_reference_valid(o,'inventory_adjustment',(v->>'adjustment_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) then raise exception 'Adjustment line references must belong to the selected activity'; end if;
 when 'inventory_transfer_lines' then
  if not public.oday_activity_reference_valid(o,'inventory_transfer',(v->>'transfer_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) then raise exception 'Transfer line references must belong to the selected activity'; end if;
 when 'production_order_lines' then
  if not public.oday_activity_reference_valid(o,'production_order',(v->>'production_order_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'material_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'Production line references must belong to the selected activity'; end if;
 when 'product_bom_lines' then
  if not public.oday_activity_reference_valid(o,'bom',(v->>'bom_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'material_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'BOM line references must belong to the selected activity'; end if;
 when 'journal_lines' then
  if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) then raise exception 'Journal line references must belong to the selected activity'; end if;
 when 'opening_balance_lines' then
  if not public.oday_activity_reference_valid(o,'opening_balance_batch',(v->>'batch_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'Opening balance line references must belong to the selected activity'; end if;
 when 'payroll_items' then
  if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'payroll_run_id')::uuid) or not public.oday_activity_reference_valid(o,'employee',(v->>'employee_id')::uuid) then raise exception 'Payroll item references must belong to the selected activity'; end if;
 when 'payroll_work_inputs' then
  if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'payroll_run_id')::uuid) or not public.oday_activity_reference_valid(o,'employee',(v->>'employee_id')::uuid) then raise exception 'Payroll input references must belong to the selected activity'; end if;
 when 'payroll_runs' then
  if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Payroll journal entry must belong to the selected activity'; end if;
 when 'opening_balance_batches' then
  if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Opening balance journal entry must belong to the selected activity'; end if;
 when 'product_boms' then
  if (v->>'activity_type_id')::uuid is distinct from public.oday_current_activity_id(o) or not public.oday_activity_reference_valid(o,'product',(v->>'finished_product_id')::uuid) then raise exception 'Bill of materials must belong to the selected activity and product'; end if;
 when 'payroll_run_payments' then
  if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'payroll_run_id')::uuid)
   or not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'cash_transaction_id')::uuid)
   or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid)
   or not exists(select 1 from public.journal_entries j
     where j.id=(v->>'journal_entry_id')::uuid and j.organization_id=o
      and j.source_module='payroll_payment' and j.source_id=(v->>'id')::uuid) then
   raise exception 'Payroll payment references must belong to the selected activity and source payment';
  end if;
 when 'cash_transaction_allocations' then
  if not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'cash_transaction_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'sales_invoice_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'purchase_bill_id')::uuid) or not public.oday_activity_reference_valid(o,'expense',(v->>'expense_id')::uuid) or not public.oday_activity_reference_valid(o,'opening_balance_line',(v->>'opening_balance_line_id')::uuid) then raise exception 'Cash allocation references must belong to the selected activity'; end if;
 else
  raise exception 'Unsupported activity reference trigger table: %',tg_table_name;
 end case;
 return new;
end;
$function$
;

revoke all on function public.oday_has_valid_subscription(uuid) from public,anon,authenticated;
revoke all on function public.oday_clone_activity_accounting_setup(uuid,uuid,uuid) from public,anon,authenticated;
revoke all on function public.oday_submit_organization_application(text,text,text,text,uuid,text,text) from public,anon,authenticated;
create unique index if not exists branches_one_main_per_activity_uidx on public.branches(organization_id,activity_type_id) where is_main=true;
drop trigger if exists document_sequences_activity_branch_context_guard on public.document_sequences;
create trigger document_sequences_activity_branch_context_guard before insert or update on public.document_sequences for each row execute function public.oday_validate_branch_organization();