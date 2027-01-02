create or replace function public.oday_report_balance_sheet(p_organization_id uuid, p_as_of date)
returns table(account_id uuid, account_code text, account_name text, account_type text, balance numeric)
language plpgsql
set search_path to ''
as $function$
declare
 v_activity_id uuid;
 v_start_month integer:=1;
 v_year_start date;
 v_net_income numeric(20,6):=0;
begin
 if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then raise exception 'Access denied'; end if;
 if p_as_of is null then raise exception 'Balance sheet date is required'; end if;
 v_activity_id:=coalesce(public.oday_current_activity_id(p_organization_id),(select o.activity_type_id from public.organizations o where o.id=p_organization_id));
 if v_activity_id is null then raise exception 'No active activity is selected'; end if;
 select coalesce(os.fiscal_year_start_month,1) into v_start_month
 from public.organization_settings os where os.organization_id=p_organization_id and os.activity_type_id=v_activity_id;
 if v_start_month is null or v_start_month not between 1 and 12 then v_start_month:=1; end if;
 v_year_start:=make_date(extract(year from p_as_of)::integer-case when extract(month from p_as_of)::integer<v_start_month then 1 else 0 end,v_start_month,1);

 select coalesce(sum(jl.credit-jl.debit),0) into v_net_income
 from public.chart_of_accounts ca
 join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
 join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
 where ca.organization_id=p_organization_id and ca.activity_type_id=v_activity_id
  and ca.account_type in ('revenue','expense') and ca.is_group=false
  and je.status='posted' and je.entry_date between v_year_start and p_as_of
  and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id);

 return query
 select ca.id,ca.account_code,ca.name_ar,ca.account_type,
  case when ca.normal_balance='debit'
   then coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)
   else coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0) end
 from public.chart_of_accounts ca
 left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
 left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
  and je.status='posted' and je.entry_date<=p_as_of
  and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
 where ca.organization_id=p_organization_id and ca.is_group=false
  and ca.account_type in ('asset','liability','equity') and ca.activity_type_id=v_activity_id
 group by ca.id,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance
 union all
 select null::uuid,'CURRENT_NET_INCOME'::text,'صافي ربح / (خسارة) السنة الحالية'::text,'equity'::text,v_net_income
 where abs(v_net_income)>0.000001
 order by account_type,account_code;
end;
$function$;

create or replace function public.oday_report_consolidated_balance_sheet(p_organization_id uuid, p_as_of date)
returns table(activity_type_id uuid, activity_name text, is_consolidated_total boolean, account_code text, account_name text, account_type text, balance numeric)
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
 if auth.uid() is null or (not public.oday_is_platform_admin() and (
  not public.oday_is_org_member(p_organization_id) or not public.oday_has_valid_subscription(p_organization_id)
  or not public.oday_has_org_role(p_organization_id,array['owner','admin']::text[])
 )) then raise exception 'Access denied'; end if;
 if p_as_of is null then raise exception 'Balance sheet date is required'; end if;

 return query
 with activity_settings as (
  select oa.organization_id,oa.activity_type_id,at.name_ar as activity_name,
   case when coalesce(os.fiscal_year_start_month,1) between 1 and 12 then coalesce(os.fiscal_year_start_month,1) else 1 end as start_month
  from public.organization_activities oa
  join public.activity_types at on at.id=oa.activity_type_id
  left join public.organization_settings os on os.organization_id=oa.organization_id and os.activity_type_id=oa.activity_type_id
  where oa.organization_id=p_organization_id and oa.status in ('active','inactive','archived')
 ),
 activity_data as (
  select s.activity_type_id,s.activity_name,ca.account_code,ca.name_ar as account_name,ca.account_type,
   case when ca.normal_balance='debit'
    then coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)
    else coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0) end as balance
  from activity_settings s
  join public.chart_of_accounts ca on ca.organization_id=s.organization_id and ca.activity_type_id=s.activity_type_id
   and not ca.is_group and ca.account_type in ('asset','liability','equity')
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
   and je.status='posted' and je.entry_date<=p_as_of
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=s.activity_type_id)
  group by s.activity_type_id,s.activity_name,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance
 ),
 activity_net_income as (
  select s.activity_type_id,s.activity_name,coalesce(sum(jl.credit-jl.debit),0) as balance
  from activity_settings s
  join public.chart_of_accounts ca on ca.organization_id=s.organization_id and ca.activity_type_id=s.activity_type_id
   and ca.is_group=false and ca.account_type in ('revenue','expense')
  join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
   and je.status='posted' and je.entry_date<=p_as_of
   and je.entry_date>=make_date(extract(year from p_as_of)::integer-case when extract(month from p_as_of)::integer<s.start_month then 1 else 0 end,s.start_month,1)
   and exists(select 1 from public.branches b where b.id=je.branch_id and b.organization_id=je.organization_id and b.activity_type_id=s.activity_type_id)
  group by s.activity_type_id,s.activity_name
 ),
 activity_rows as (
  select d.activity_type_id,d.activity_name,d.account_code,d.account_name,d.account_type,d.balance from activity_data d
  union all
  select n.activity_type_id,n.activity_name,'CURRENT_NET_INCOME'::text,'صافي ربح / (خسارة) السنة الحالية'::text,'equity'::text,n.balance
  from activity_net_income n where abs(n.balance)>0.000001
 )
 select d.activity_type_id,d.activity_name,false,d.account_code,d.account_name,d.account_type,d.balance from activity_rows d
 union all
 select null::uuid,'إجمالي المؤسسة',true,d.account_code,d.account_name,d.account_type,sum(d.balance)
 from activity_rows d group by d.account_code,d.account_name,d.account_type
 order by is_consolidated_total,account_code,activity_name;
end;
$function$;