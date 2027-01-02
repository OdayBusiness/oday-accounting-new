create or replace function public.oday_reverse_journal_entry(
  p_entry_id uuid,
  p_reversal_date date,
  p_description text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_original public.journal_entries%rowtype;
  v_period_id uuid;
  v_base_currency char(3);
  v_rate numeric(20,10);
  v_reversal_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into v_original
  from public.journal_entries
  where id = p_entry_id
  for update;

  if not found then
    raise exception 'Original journal entry not found';
  end if;

  if not public.oday_has_org_role(v_original.organization_id, array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;

  if v_original.status <> 'posted' then
    raise exception 'Only posted journal entries can be reversed';
  end if;

  if exists (
    select 1 from public.journal_entries
    where organization_id = v_original.organization_id
      and source_module = 'journal_reversal'
      and source_id = v_original.id
      and status = 'posted'
  ) then
    raise exception 'This journal entry has already been reversed';
  end if;

  select id into v_period_id
  from public.fiscal_periods
  where organization_id = v_original.organization_id
    and p_reversal_date between starts_on and ends_on
    and status = 'open'
  limit 1;

  if v_period_id is null then
    raise exception 'No open fiscal period exists for the reversal date';
  end if;

  select base_currency into v_base_currency
  from public.organization_settings
  where organization_id = v_original.organization_id;

  if btrim(v_original.currency_code::text) = btrim(v_base_currency::text) then
    v_rate := 1;
  else
    select rate_to_base into v_rate
    from public.organization_currency_rates
    where organization_id = v_original.organization_id
      and currency_code = v_original.currency_code
      and rate_date = p_reversal_date;

    if v_rate is null then
      raise exception 'No exchange rate configured for the reversal date';
    end if;
  end if;

  insert into public.journal_entries(
    organization_id, branch_id, fiscal_period_id, entry_date,
    reference, source_module, source_id, description,
    currency_code, exchange_rate, status, created_by
  )
  values (
    v_original.organization_id, v_original.branch_id, v_period_id, p_reversal_date,
    'REV-' || v_original.entry_number::text, 'journal_reversal', v_original.id,
    coalesce(nullif(btrim(p_description),''), 'Reversal of journal entry ' || coalesce(v_original.entry_number::text,v_original.id::text)),
    v_original.currency_code, v_rate, 'draft', auth.uid()
  )
  returning id into v_reversal_id;

  insert into public.journal_lines(
    organization_id, journal_entry_id, line_number, account_id,
    description, debit, credit, party_id
  )
  select
    jl.organization_id, v_reversal_id, jl.line_number, jl.account_id,
    coalesce(jl.description,'') || ' (reversal)',
    jl.credit, jl.debit, jl.party_id
  from public.journal_lines jl
  where jl.organization_id = v_original.organization_id
    and jl.journal_entry_id = v_original.id
  order by jl.line_number;

  perform public.oday_post_journal_entry(v_reversal_id);

  return v_reversal_id;
end;
$function$;

revoke all on function public.oday_reverse_journal_entry(uuid,date,text) from public, anon;
grant execute on function public.oday_reverse_journal_entry(uuid,date,text) to authenticated;