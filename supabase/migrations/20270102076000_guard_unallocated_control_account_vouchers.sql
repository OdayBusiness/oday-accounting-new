
create or replace function public.oday_validate_posted_cash_transaction()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_source_module text;
  v_source_id uuid;
  v_requires_allocation boolean:=false;
begin
  if new.status='posted' then
    if new.journal_entry_id is null then
      raise exception 'A cash transaction cannot be posted without a completed journal entry';
    end if;
    select source_module,source_id into v_source_module,v_source_id
    from public.journal_entries
    where id=new.journal_entry_id and organization_id=new.organization_id and status='posted';
    if not found then raise exception 'A cash transaction cannot be posted without a completed journal entry'; end if;

    if exists (select 1 from public.cash_transaction_allocations
      where organization_id=new.organization_id and cash_transaction_id=new.id) then
      if v_source_module<>'party_settlement' or v_source_id is distinct from new.id then
        raise exception 'Allocated party settlements must use the dedicated allocation posting workflow';
      end if;
    elsif v_source_module='party_settlement' then
      raise exception 'Party settlement journal entries require at least one source allocation';
    end if;

    if v_source_module='cash_transaction' then
      v_requires_allocation:=new.party_id is not null
        or exists (
          select 1 from public.parties p
          where p.organization_id=new.organization_id
            and new.counter_account_id in (p.receivable_account_id,p.payable_account_id)
        )
        or exists (
          select 1 from public.chart_of_accounts a
          where a.organization_id=new.organization_id and a.id=new.counter_account_id
            and a.account_code in ('1200','2110')
        );
      if v_requires_allocation then
        raise exception 'Customer receipts and supplier payments must be allocated to their source invoices or bills';
      end if;
    end if;
  end if;
  return new;
end;
$function$;
