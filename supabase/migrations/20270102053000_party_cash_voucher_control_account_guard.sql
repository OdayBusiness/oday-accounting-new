create or replace function public.oday_post_cash_transaction(p_transaction_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_tx public.cash_transactions%rowtype;
  v_cash_account uuid;
  v_counter_account uuid;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
  v_period_id uuid;
  v_entry_id uuid;
  v_amount numeric(20,6);
  v_party_account uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_tx from public.cash_transactions where id=p_transaction_id for update;
  if not found then raise exception 'Cash transaction not found'; end if;
  if not public.oday_has_org_role(v_tx.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_tx.status<>'draft' then raise exception 'Only draft cash transactions can be posted'; end if;
  if v_tx.transaction_type not in ('receipt','payment') then raise exception 'Use the dedicated transfer workflow for cash transfers'; end if;

  select ca.account_id into v_cash_account from public.cash_accounts ca
  where ca.id=v_tx.cash_account_id and ca.organization_id=v_tx.organization_id and ca.is_active;
  if v_cash_account is null then raise exception 'Cash or bank account is inactive or missing'; end if;

  v_counter_account:=v_tx.counter_account_id;
  if v_tx.party_id is not null then
    select case when v_tx.transaction_type='receipt' then p.receivable_account_id else p.payable_account_id end
    into v_party_account from public.parties p
    where p.id=v_tx.party_id and p.organization_id=v_tx.organization_id and p.is_active
      and ((v_tx.transaction_type='receipt' and p.party_type in ('customer','both'))
        or (v_tx.transaction_type='payment' and p.party_type in ('supplier','both')));
    if v_party_account is null then raise exception 'Party does not have the required customer or supplier control account'; end if;
    if v_counter_account is null then
      v_counter_account:=v_party_account;
    elsif v_counter_account<>v_party_account then
      raise exception 'Party settlement must use the party control account';
    end if;
  end if;
  if v_counter_account is null or not exists (
    select 1 from public.chart_of_accounts ca where ca.id=v_counter_account
      and ca.organization_id=v_tx.organization_id and ca.is_active and not ca.is_group
  ) then raise exception 'A valid counter account or linked party account is required'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id=v_tx.organization_id;
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;
  if btrim(v_tx.currency_code::text)=btrim(v_base_currency::text) then
    if v_tx.exchange_rate<>1 then raise exception 'Base currency transaction must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_tx.organization_id and currency_code=v_tx.currency_code and rate_date=v_tx.transaction_date;
    if v_expected_rate is null or v_expected_rate<>v_tx.exchange_rate then raise exception 'Cash transaction exchange rate is missing or not approved'; end if;
  end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_tx.organization_id and status='open'
    and v_tx.transaction_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for cash transaction date'; end if;

  v_amount:=round(v_tx.amount*v_tx.exchange_rate,6);
  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_tx.organization_id,v_tx.branch_id,v_period_id,v_tx.transaction_date,
    coalesce(v_tx.reference,'CASH-'||v_tx.id::text),'cash_transaction',v_tx.id,
    v_tx.description,v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  if v_tx.transaction_type='receipt' then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,1,v_cash_account,v_tx.description,v_amount,0,v_tx.party_id);
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,2,v_counter_account,v_tx.description,0,v_amount,v_tx.party_id);
  else
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,1,v_counter_account,v_tx.description,v_amount,0,v_tx.party_id);
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,2,v_cash_account,v_tx.description,0,v_amount,v_tx.party_id);
  end if;

  perform public.oday_post_journal_entry(v_entry_id);
  update public.cash_transactions set status='posted',journal_entry_id=v_entry_id,counter_account_id=v_counter_account where id=v_tx.id;
  return v_entry_id;
end;
$function$;

