create or replace function public.oday_post_cash_transfer(
  p_organization_id uuid,
  p_branch_id uuid,
  p_from_cash_account_id uuid,
  p_to_cash_account_id uuid,
  p_transfer_date date,
  p_amount numeric,
  p_description text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_from_account uuid;
  v_to_account uuid;
  v_base_currency char(3);
  v_period_id uuid;
  v_entry_id uuid;
  v_transfer_ref text;
  v_out_id uuid;
  v_in_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.oday_has_org_role(p_organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'Transfer amount must be greater than zero'; end if;
  if p_from_cash_account_id=p_to_cash_account_id then raise exception 'Source and destination cash accounts must be different'; end if;
  if p_description is null or btrim(p_description)='' then raise exception 'Transfer description is required'; end if;

  select account_id into v_from_account from public.cash_accounts
  where id=p_from_cash_account_id and organization_id=p_organization_id and is_active;
  if v_from_account is null then raise exception 'Source cash account is inactive or missing'; end if;

  select account_id into v_to_account from public.cash_accounts
  where id=p_to_cash_account_id and organization_id=p_organization_id and is_active;
  if v_to_account is null then raise exception 'Destination cash account is inactive or missing'; end if;

  if p_branch_id is not null and not exists (
    select 1 from public.branches where id=p_branch_id and organization_id=p_organization_id and is_active
  ) then raise exception 'Branch does not belong to this organization or is inactive'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id=p_organization_id;
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=p_organization_id and status='open'
    and p_transfer_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for transfer date'; end if;

  v_transfer_ref:='TRF-'||gen_random_uuid()::text;
  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,description,
    currency_code,exchange_rate,status,created_by
  ) values (
    p_organization_id,p_branch_id,v_period_id,p_transfer_date,v_transfer_ref,'cash_transfer',
    p_description,v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values
    (p_organization_id,v_entry_id,1,v_to_account,p_description,p_amount,0),
    (p_organization_id,v_entry_id,2,v_from_account,p_description,0,p_amount);

  perform public.oday_post_journal_entry(v_entry_id);

  insert into public.cash_transactions(
    organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
    reference,description,journal_entry_id,created_by,counter_account_id,currency_code,exchange_rate,status
  ) values (
    p_organization_id,p_branch_id,p_from_cash_account_id,p_transfer_date,'transfer_out',p_amount,
    v_transfer_ref,p_description,v_entry_id,auth.uid(),v_to_account,v_base_currency,1,'posted'
  ) returning id into v_out_id;

  insert into public.cash_transactions(
    organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
    reference,description,journal_entry_id,created_by,counter_account_id,currency_code,exchange_rate,status
  ) values (
    p_organization_id,p_branch_id,p_to_cash_account_id,p_transfer_date,'transfer_in',p_amount,
    v_transfer_ref,p_description,v_entry_id,auth.uid(),v_from_account,v_base_currency,1,'posted'
  ) returning id into v_in_id;

  return v_entry_id;
end;
$function$;

create or replace view public.oday_general_ledger
with (security_invoker = true)
as
select
  jl.organization_id,
  je.branch_id,
  je.entry_date,
  je.entry_number,
  je.reference,
  je.source_module,
  je.source_id,
  je.description as entry_description,
  jl.line_number,
  jl.account_id,
  ca.account_code,
  ca.name_ar as account_name,
  jl.party_id,
  p.name as party_name,
  jl.description as line_description,
  jl.debit,
  jl.credit,
  je.currency_code,
  je.exchange_rate
from public.journal_lines jl
join public.journal_entries je
  on je.id=jl.journal_entry_id and je.organization_id=jl.organization_id
join public.chart_of_accounts ca
  on ca.id=jl.account_id and ca.organization_id=jl.organization_id
left join public.parties p
  on p.id=jl.party_id and p.organization_id=jl.organization_id
where je.status='posted';

create or replace view public.oday_trial_balance
with (security_invoker = true)
as
select
  jl.organization_id,
  ca.id as account_id,
  ca.account_code,
  ca.name_ar as account_name,
  ca.account_type,
  ca.normal_balance,
  sum(jl.debit) as total_debit,
  sum(jl.credit) as total_credit,
  sum(jl.debit)-sum(jl.credit) as net_debit_balance,
  case when ca.normal_balance='debit'
    then sum(jl.debit)-sum(jl.credit)
    else sum(jl.credit)-sum(jl.debit)
  end as balance
from public.journal_lines jl
join public.journal_entries je
  on je.id=jl.journal_entry_id and je.organization_id=jl.organization_id and je.status='posted'
join public.chart_of_accounts ca
  on ca.id=jl.account_id and ca.organization_id=jl.organization_id
group by jl.organization_id,ca.id,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance;

create or replace view public.oday_income_statement
with (security_invoker = true)
as
select
  jl.organization_id,
  ca.id as account_id,
  ca.account_code,
  ca.name_ar as account_name,
  ca.account_type,
  case when ca.account_type='revenue' then sum(jl.credit-jl.debit) else sum(jl.debit-jl.credit) end as net_amount
from public.journal_lines jl
join public.journal_entries je
  on je.id=jl.journal_entry_id and je.organization_id=jl.organization_id and je.status='posted'
join public.chart_of_accounts ca
  on ca.id=jl.account_id and ca.organization_id=jl.organization_id
where ca.account_type in ('revenue','expense')
group by jl.organization_id,ca.id,ca.account_code,ca.name_ar,ca.account_type;

create or replace view public.oday_balance_sheet
with (security_invoker = true)
as
select
  jl.organization_id,
  ca.id as account_id,
  ca.account_code,
  ca.name_ar as account_name,
  ca.account_type,
  case when ca.normal_balance='debit'
    then sum(jl.debit)-sum(jl.credit)
    else sum(jl.credit)-sum(jl.debit)
  end as balance
from public.journal_lines jl
join public.journal_entries je
  on je.id=jl.journal_entry_id and je.organization_id=jl.organization_id and je.status='posted'
join public.chart_of_accounts ca
  on ca.id=jl.account_id and ca.organization_id=jl.organization_id
where ca.account_type in ('asset','liability','equity')
group by jl.organization_id,ca.id,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance;

grant select on public.oday_general_ledger,public.oday_trial_balance,
  public.oday_income_statement,public.oday_balance_sheet to authenticated;

revoke all on function public.oday_post_cash_transfer(uuid,uuid,uuid,uuid,date,numeric,text) from public,anon;
grant execute on function public.oday_post_cash_transfer(uuid,uuid,uuid,uuid,date,numeric,text) to authenticated;