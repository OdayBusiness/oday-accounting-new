
create or replace function public.oday_guard_posted_source_document()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_old_status text;
  v_new_status text;
  v_expected_source text;
begin
  if tg_table_name in ('sales_invoices','purchase_bills','expenses') then
    if old.status<>'draft' then
      raise exception 'Posted or cancelled source documents are immutable; use a correcting document';
    end if;
    if new.status<>'draft' then
      v_expected_source:=case tg_table_name
        when 'sales_invoices' then 'sales_invoice'
        when 'purchase_bills' then 'purchase_bill'
        else 'expense' end;
      if new.journal_entry_id is null or not exists (
        select 1 from public.journal_entries j
        where j.id=new.journal_entry_id and j.organization_id=new.organization_id
          and j.status='posted' and j.source_module=v_expected_source and j.source_id=new.id
      ) then
        raise exception 'A source document can only be marked posted by its completed accounting entry';
      end if;
    end if;
    return new;
  elsif tg_table_name='sales_invoice_lines' then
    if tg_op<>'INSERT' then
      select status into v_old_status from public.sales_invoices
      where organization_id=old.organization_id and id=old.invoice_id;
      if v_old_status is distinct from 'draft' then
        raise exception 'Lines of a posted sales invoice are immutable';
      end if;
    end if;
    if tg_op<>'DELETE' then
      select status into v_new_status from public.sales_invoices
      where organization_id=new.organization_id and id=new.invoice_id;
      if v_new_status is distinct from 'draft' then
        raise exception 'Sales invoice lines can only be added to a draft invoice';
      end if;
    end if;
  elsif tg_table_name='purchase_bill_lines' then
    if tg_op<>'INSERT' then
      select status into v_old_status from public.purchase_bills
      where organization_id=old.organization_id and id=old.bill_id;
      if v_old_status is distinct from 'draft' then
        raise exception 'Lines of a posted purchase bill are immutable';
      end if;
    end if;
    if tg_op<>'DELETE' then
      select status into v_new_status from public.purchase_bills
      where organization_id=new.organization_id and id=new.bill_id;
      if v_new_status is distinct from 'draft' then
        raise exception 'Purchase bill lines can only be added to a draft bill';
      end if;
    end if;
  elsif tg_table_name='inventory_movements' then
    raise exception 'Inventory movements are immutable; use a reversing movement';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create or replace function public.oday_guard_return_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_status text;
  v_org uuid;
  v_parent uuid;
  v_source text;
begin
  if tg_table_name in ('sales_returns','purchase_returns') then
    if tg_op='DELETE' then
      if old.status='posted' then raise exception 'Posted returns are immutable'; end if;
      return old;
    end if;
    if old.status='posted' then raise exception 'Posted returns are immutable'; end if;
    if new.status='posted' then
      v_source:=case when tg_table_name='sales_returns' then 'sales_return' else 'purchase_return' end;
      if new.journal_entry_id is null or not exists (
        select 1 from public.journal_entries j
        where j.id=new.journal_entry_id and j.organization_id=new.organization_id
          and j.status='posted' and j.source_module=v_source and j.source_id=new.id
      ) then
        raise exception 'A return can only be marked posted by its completed accounting entry';
      end if;
    end if;
    return new;
  elsif tg_table_name='sales_return_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.sales_return_id else new.sales_return_id end;
    select status into v_status from public.sales_returns where organization_id=v_org and id=v_parent;
    if v_status is distinct from 'draft' then raise exception 'Sales return lines can only be changed while the return is draft'; end if;
  elsif tg_table_name='purchase_return_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.purchase_return_id else new.purchase_return_id end;
    select status into v_status from public.purchase_returns where organization_id=v_org and id=v_parent;
    if v_status is distinct from 'draft' then raise exception 'Purchase return lines can only be changed while the return is draft'; end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create or replace function public.oday_validate_posted_cash_transaction()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.status='posted' then
    if new.journal_entry_id is null or not exists (
      select 1 from public.journal_entries j
      where j.id=new.journal_entry_id and j.organization_id=new.organization_id and j.status='posted'
    ) then
      raise exception 'A cash transaction cannot be posted without a completed journal entry';
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists cash_transaction_requires_journal on public.cash_transactions;
create trigger cash_transaction_requires_journal
before insert or update on public.cash_transactions
for each row execute function public.oday_validate_posted_cash_transaction();

revoke update,delete on public.fiscal_years,public.fiscal_periods from authenticated;
revoke all on function public.oday_validate_posted_cash_transaction() from public,anon,authenticated;
