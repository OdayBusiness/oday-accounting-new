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
    ca.id,
    ca.account_code,
    ca.name_ar,
    ca.account_type,
    greatest(coalesce(sum(case when je.entry_date<p_from then jl.debit-jl.credit else 0 end),0),0),
    greatest(coalesce(sum(case when je.entry_date<p_from then jl.credit-jl.debit else 0 end),0),0),
    coalesce(sum(case when je.entry_date between p_from and p_to then jl.debit else 0 end),0),
    coalesce(sum(case when je.entry_date between p_from and p_to then jl.credit else 0 end),0),
    greatest(coalesce(sum(case when je.entry_date<=p_to then jl.debit-jl.credit else 0 end),0),0),
    greatest(coalesce(sum(case when je.entry_date<=p_to then jl.credit-jl.debit else 0 end),0),0)
  from public.chart_of_accounts ca
  left join public.journal_lines jl
    on jl.organization_id=ca.organization_id
   and jl.account_id=ca.id
  left join public.journal_entries je
    on je.organization_id=jl.organization_id
   and je.id=jl.journal_entry_id
   and je.status='posted'
   and je.entry_date<=p_to
  where ca.organization_id=p_organization_id
    and ca.is_group=false
  group by ca.id,ca.account_code,ca.name_ar,ca.account_type
  order by ca.account_code;
end;
$function$;

revoke all on function public.oday_report_trial_balance(uuid,date,date) from public,anon;
grant execute on function public.oday_report_trial_balance(uuid,date,date) to authenticated;
