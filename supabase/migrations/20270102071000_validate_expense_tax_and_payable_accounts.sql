create or replace function public.oday_post_expense(p_expense_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_exp public.expenses%rowtype;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
  v_period_id uuid;
  v_credit_account uuid;
  v_cash_account uuid;
  v_entry_id uuid;
  v_amount numeric(20,6);
  v_tax numeric(20,6);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_exp from public.expenses where id=p_expense_id for update;
  if not found then raise exception 'Expense not found'; end if;
  if not public.oday_has_org_role(v_exp.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_exp.status<>'draft' then raise exception 'Only draft expenses can be posted'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id=v_exp.organization_id;
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;
  if btrim(v_exp.currency_code::text)=btrim(v_base_currency::text) then
    if v_exp.exchange_rate<>1 then raise exception 'Base currency expense must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_exp.organization_id and currency_code=v_exp.currency_code and rate_date=v_exp.expense_date;
    if v_expected_rate is null or v_expected_rate<>v_exp.exchange_rate then raise exception 'Expense exchange rate is missing or not approved'; end if;
  end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_exp.organization_id and status='open'
    and v_exp.expense_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for expense date'; end if;

  if not exists (
    select 1 from public.chart_of_accounts ca where ca.id=v_exp.expense_account_id
      and ca.organization_id=v_exp.organization_id and ca.account_type='expense' and ca.is_active and not ca.is_group
  ) then raise exception 'Expense account must be an active posting expense account'; end if;

  if v_exp.tax_amount>0 and (v_exp.tax_account_id is null or not exists (
    select 1 from public.chart_of_accounts ca where ca.id=v_exp.tax_account_id
      and ca.organization_id=v_exp.organization_id and ca.account_type='asset' and ca.normal_balance='debit' and ca.is_active and not ca.is_group
  )) then raise exception 'Tax amount requires an active input-tax asset account'; end if;

  if v_exp.cash_account_id is not null then
    select ca.account_id into v_cash_account from public.cash_accounts ca
    where ca.id=v_exp.cash_account_id and ca.organization_id=v_exp.organization_id and ca.is_active;
    if v_cash_account is null then raise exception 'Expense cash account is inactive or missing'; end if;
    v_credit_account:=v_cash_account;
  else
    if v_exp.party_id is null then raise exception 'Credit expense requires a supplier'; end if;
    select p.payable_account_id into v_credit_account from public.parties p
    where p.id=v_exp.party_id and p.organization_id=v_exp.organization_id and p.is_active
      and p.party_type in ('supplier','both');
    if v_credit_account is null then
      select id into v_credit_account from public.chart_of_accounts
      where organization_id=v_exp.organization_id and account_code='2110' and is_active and not is_group;
    end if;
    if v_credit_account is null then raise exception 'Supplier payable account is not configured'; end if;
  end if;

  v_amount:=round(v_exp.amount*v_exp.exchange_rate,6);
  v_tax:=round(v_exp.tax_amount*v_exp.exchange_rate,6);
  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_exp.organization_id,v_exp.branch_id,v_period_id,v_exp.expense_date,
    'EXP-'||v_exp.expense_number::text,'expense',v_exp.id,v_exp.description,
    v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
  values(v_exp.organization_id,v_entry_id,1,v_exp.expense_account_id,v_exp.description,v_amount,0,v_exp.party_id);

  if v_tax>0 then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_exp.organization_id,v_entry_id,2,v_exp.tax_account_id,'Recoverable tax on expense',v_tax,0,v_exp.party_id);
  end if;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
  values(v_exp.organization_id,v_entry_id,case when v_tax>0 then 3 else 2 end,v_credit_account,
    v_exp.description,0,v_amount+v_tax,v_exp.party_id);

  perform public.oday_post_journal_entry(v_entry_id);

  if v_exp.cash_account_id is not null then
    insert into public.cash_transactions(
      organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
      party_id,reference,description,journal_entry_id,created_by,counter_account_id,
      currency_code,exchange_rate,status
    ) values (
      v_exp.organization_id,v_exp.branch_id,v_exp.cash_account_id,v_exp.expense_date,'payment',
      v_exp.amount+v_exp.tax_amount,v_exp.party_id,'EXP-'||v_exp.expense_number::text,
      v_exp.description,v_entry_id,auth.uid(),v_exp.expense_account_id,
      v_exp.currency_code,v_exp.exchange_rate,'posted'
    );
  end if;

  update public.expenses set status='posted',journal_entry_id=v_entry_id where id=v_exp.id;
  return v_entry_id;
end;
$function$;

