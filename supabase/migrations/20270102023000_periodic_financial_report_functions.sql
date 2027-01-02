create or replace function public.oday_report_trial_balance(
  p_organization_id uuid,
  p_from date,
  p_to date
)
returns table(
  account_id uuid,
  account_code text,
  account_name text,
  account_type text,
  opening_debit numeric,
  opening_credit numeric,
  period_debit numeric,
  period_credit numeric,
  closing_debit numeric,
  closing_credit numeric
)
language plpgsql
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then
    raise exception 'Access denied';
  end if;
  if p_from is null or p_to is null or p_to<p_from then
    raise exception 'Invalid report date range';
  end if;

  return query
  select
    ca.id,ca.account_code,ca.name_ar,ca.account_type,
    coalesce(sum(case when je.entry_date<p_from then jl.debit else 0 end),0),
    coalesce(sum(case when je.entry_date<p_from then jl.credit else 0 end),0),
    coalesce(sum(case when je.entry_date between p_from and p_to then jl.debit else 0 end),0),
    coalesce(sum(case when je.entry_date between p_from and p_to then jl.credit else 0 end),0),
    coalesce(sum(case when je.entry_date<=p_to then jl.debit else 0 end),0),
    coalesce(sum(case when je.entry_date<=p_to then jl.credit else 0 end),0)
  from public.chart_of_accounts ca
  left join public.journal_lines jl
    on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je
    on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
    and je.status='posted' and je.entry_date<=p_to
  where ca.organization_id=p_organization_id and ca.is_group=false
  group by ca.id,ca.account_code,ca.name_ar,ca.account_type
  order by ca.account_code;
end;
$function$;

create or replace function public.oday_report_income_statement(
  p_organization_id uuid,
  p_from date,
  p_to date
)
returns table(
  account_id uuid,
  account_code text,
  account_name text,
  account_type text,
  amount numeric
)
language plpgsql
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then
    raise exception 'Access denied';
  end if;
  if p_from is null or p_to is null or p_to<p_from then
    raise exception 'Invalid report date range';
  end if;

  return query
  select ca.id,ca.account_code,ca.name_ar,ca.account_type,
    case when ca.account_type='revenue' then coalesce(sum(jl.credit-jl.debit),0)
      else coalesce(sum(jl.debit-jl.credit),0) end
  from public.chart_of_accounts ca
  left join public.journal_lines jl
    on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je
    on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
    and je.status='posted' and je.entry_date between p_from and p_to
  where ca.organization_id=p_organization_id and ca.is_group=false
    and ca.account_type in ('revenue','expense')
  group by ca.id,ca.account_code,ca.name_ar,ca.account_type
  order by ca.account_type,ca.account_code;
end;
$function$;

create or replace function public.oday_report_balance_sheet(
  p_organization_id uuid,
  p_as_of date
)
returns table(
  account_id uuid,
  account_code text,
  account_name text,
  account_type text,
  balance numeric
)
language plpgsql
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then
    raise exception 'Access denied';
  end if;
  if p_as_of is null then raise exception 'Balance sheet date is required'; end if;

  return query
  select ca.id,ca.account_code,ca.name_ar,ca.account_type,
    case when ca.normal_balance='debit' then coalesce(sum(jl.debit-jl.credit),0)
      else coalesce(sum(jl.credit-jl.debit),0) end
  from public.chart_of_accounts ca
  left join public.journal_lines jl
    on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je
    on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
    and je.status='posted' and je.entry_date<=p_as_of
  where ca.organization_id=p_organization_id and ca.is_group=false
    and ca.account_type in ('asset','liability','equity')
  group by ca.id,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance
  order by ca.account_type,ca.account_code;
end;
$function$;

revoke all on function public.oday_report_trial_balance(uuid,date,date) from public,anon;
grant execute on function public.oday_report_trial_balance(uuid,date,date) to authenticated;
revoke all on function public.oday_report_income_statement(uuid,date,date) from public,anon;
grant execute on function public.oday_report_income_statement(uuid,date,date) to authenticated;
revoke all on function public.oday_report_balance_sheet(uuid,date) from public,anon;
grant execute on function public.oday_report_balance_sheet(uuid,date) to authenticated;