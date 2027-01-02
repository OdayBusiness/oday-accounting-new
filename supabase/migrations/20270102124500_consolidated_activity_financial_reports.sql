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
  join public.activity_types at on at.id=oa.activity_type_id and at.is_active
  join public.chart_of_accounts ca on ca.organization_id=oa.organization_id and ca.activity_type_id=oa.activity_type_id and not ca.is_group
   and ca.account_type in ('asset','liability','equity')
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id and je.status='posted' and je.entry_date<=p_as_of
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=oa.activity_type_id)
  where oa.organization_id=p_organization_id and oa.status='active'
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
  join public.activity_types at on at.id=oa.activity_type_id and at.is_active
  join public.chart_of_accounts ca on ca.organization_id=oa.organization_id and ca.activity_type_id=oa.activity_type_id and not ca.is_group
   and ca.account_type in ('revenue','expense')
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id and je.status='posted' and je.entry_date between p_from and p_to
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=oa.activity_type_id)
  where oa.organization_id=p_organization_id and oa.status='active'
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
  join public.activity_types at on at.id=oa.activity_type_id and at.is_active
  join public.chart_of_accounts ca on ca.organization_id=oa.organization_id and ca.activity_type_id=oa.activity_type_id and not ca.is_group
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id and je.status='posted' and je.entry_date<=p_to
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=oa.activity_type_id)
  where oa.organization_id=p_organization_id and oa.status='active'
  group by oa.activity_type_id,at.name_ar,ca.account_code,ca.name_ar,ca.account_type
 )
 select d.activity_type_id,d.activity_name,false,d.account_code,d.account_name,d.account_type,d.opening_debit,d.opening_credit,d.period_debit,d.period_credit,d.closing_debit,d.closing_credit
 from activity_data d
 union all
 select null::uuid,'إجمالي المؤسسة',true,d.account_code,d.account_name,d.account_type,
  sum(d.opening_debit),sum(d.opening_credit),sum(d.period_debit),sum(d.period_credit),sum(d.closing_debit),sum(d.closing_credit)
 from activity_data d group by d.account_code,d.account_name,d.account_type
 order by is_consolidated_total,account_code,activity_name;
end;
$function$
;

revoke all on function public.oday_report_consolidated_trial_balance(uuid,date,date) from public,anon;
revoke all on function public.oday_report_consolidated_income_statement(uuid,date,date) from public,anon;
revoke all on function public.oday_report_consolidated_balance_sheet(uuid,date) from public,anon;
grant execute on function public.oday_report_consolidated_trial_balance(uuid,date,date) to authenticated;
grant execute on function public.oday_report_consolidated_income_statement(uuid,date,date) to authenticated;
grant execute on function public.oday_report_consolidated_balance_sheet(uuid,date) to authenticated;