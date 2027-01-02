create or replace function public.oday_post_journal_entry(p_entry_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_entry public.journal_entries%rowtype;
  v_debit numeric(20,6);
  v_credit numeric(20,6);
  v_lines integer;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into v_entry
  from public.journal_entries
  where id = p_entry_id
  for update;

  if not found then
    raise exception 'Journal entry not found';
  end if;

  if not public.oday_has_org_role(v_entry.organization_id, array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;

  if v_entry.status <> 'draft' then
    raise exception 'Only draft entries can be posted';
  end if;

  select os.base_currency into v_base_currency
  from public.organization_settings os
  where os.organization_id = v_entry.organization_id;

  if v_base_currency is null then
    raise exception 'Organization base currency is not configured';
  end if;

  if v_entry.exchange_rate <= 0 then
    raise exception 'Exchange rate must be greater than zero';
  end if;

  if btrim(v_entry.currency_code::text) = btrim(v_base_currency::text) then
    if v_entry.exchange_rate <> 1 then
      raise exception 'Base-currency journal entries must use exchange rate 1';
    end if;
  else
    select cr.rate_to_base into v_expected_rate
    from public.organization_currency_rates cr
    where cr.organization_id = v_entry.organization_id
      and cr.currency_code = v_entry.currency_code
      and cr.rate_date = v_entry.entry_date;

    if v_expected_rate is null then
      raise exception 'No exchange rate configured for this currency and journal date';
    end if;

    if v_entry.exchange_rate <> v_expected_rate then
      raise exception 'Journal exchange rate does not match the approved daily rate';
    end if;
  end if;

  if v_entry.fiscal_period_id is null then
    raise exception 'A fiscal period is required before posting';
  end if;

  if not exists (
    select 1 from public.fiscal_periods fp
    where fp.id = v_entry.fiscal_period_id
      and fp.organization_id = v_entry.organization_id
      and fp.status = 'open'
      and v_entry.entry_date between fp.starts_on and fp.ends_on
  ) then
    raise exception 'Fiscal period is closed or date is outside the period';
  end if;

  select count(*), coalesce(sum(debit),0), coalesce(sum(credit),0)
  into v_lines, v_debit, v_credit
  from public.journal_lines
  where organization_id = v_entry.organization_id
    and journal_entry_id = v_entry.id;

  if v_lines < 2 then
    raise exception 'A journal entry requires at least two lines';
  end if;

  if v_debit <= 0 or v_debit <> v_credit then
    raise exception 'Journal entry is not balanced';
  end if;

  if exists (
    select 1
    from public.journal_lines jl
    join public.chart_of_accounts ca
      on ca.organization_id = jl.organization_id and ca.id = jl.account_id
    where jl.organization_id = v_entry.organization_id
      and jl.journal_entry_id = v_entry.id
      and (ca.is_active = false or ca.is_group = true or ca.allow_manual_entries = false)
  ) then
    raise exception 'Entry contains an inactive or non-postable account';
  end if;

  update public.journal_entries
  set status = 'posted',
      total_debit = v_debit,
      total_credit = v_credit,
      posted_by = auth.uid(),
      posted_at = now()
  where id = v_entry.id;

  insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
  values (
    v_entry.organization_id,
    auth.uid(),
    'journal_entry_posted',
    'journal_entry',
    v_entry.id::text,
    jsonb_build_object(
      'debit',v_debit,
      'credit',v_credit,
      'entry_date',v_entry.entry_date,
      'currency_code',v_entry.currency_code,
      'exchange_rate',v_entry.exchange_rate
    )
  );

  return v_entry.id;
end;
$function$;

revoke all on function public.oday_post_journal_entry(uuid) from public, anon;
grant execute on function public.oday_post_journal_entry(uuid) to authenticated;

revoke all on function public.oday_post_opening_balance(uuid) from public, anon;
grant execute on function public.oday_post_opening_balance(uuid) to authenticated;