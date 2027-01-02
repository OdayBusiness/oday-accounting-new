
alter table public.fiscal_years
  add column if not exists closed_at timestamptz,
  add column if not exists closed_by uuid references auth.users(id) on delete set null,
  add column if not exists reopened_at timestamptz,
  add column if not exists reopened_by uuid references auth.users(id) on delete set null;

alter table public.fiscal_periods
  add column if not exists closed_at timestamptz,
  add column if not exists closed_by uuid references auth.users(id) on delete set null,
  add column if not exists reopened_at timestamptz,
  add column if not exists reopened_by uuid references auth.users(id) on delete set null;

create or replace function public.oday_guard_posted_source_document()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_status text;
begin
  if tg_table_name in ('sales_invoices','purchase_bills','expenses') then
    if tg_op='DELETE' then
      if old.status<>'draft' then
        raise exception 'Posted or cancelled source documents are immutable; use a correcting document';
      end if;
      return old;
    end if;
    if old.status<>'draft' then
      raise exception 'Posted or cancelled source documents are immutable; use a correcting document';
    end if;
    return new;
  elsif tg_table_name='sales_invoice_lines' then
    select status into v_status from public.sales_invoices
      where organization_id=coalesce(new.organization_id,old.organization_id)
        and id=coalesce(new.invoice_id,old.invoice_id);
  elsif tg_table_name='purchase_bill_lines' then
    select status into v_status from public.purchase_bills
      where organization_id=coalesce(new.organization_id,old.organization_id)
        and id=coalesce(new.bill_id,old.bill_id);
  elsif tg_table_name='inventory_movements' then
    raise exception 'Inventory movements are immutable; use a reversing movement';
  end if;

  if tg_table_name in ('sales_invoice_lines','purchase_bill_lines')
    and v_status is distinct from 'draft' then
    raise exception 'Document lines can only be changed while the parent document is draft';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

drop trigger if exists sales_invoices_immutable on public.sales_invoices;
create trigger sales_invoices_immutable before update or delete on public.sales_invoices
for each row execute function public.oday_guard_posted_source_document();

drop trigger if exists purchase_bills_immutable on public.purchase_bills;
create trigger purchase_bills_immutable before update or delete on public.purchase_bills
for each row execute function public.oday_guard_posted_source_document();

drop trigger if exists expenses_immutable on public.expenses;
create trigger expenses_immutable before update or delete on public.expenses
for each row execute function public.oday_guard_posted_source_document();

drop trigger if exists sales_invoice_lines_draft_only on public.sales_invoice_lines;
create trigger sales_invoice_lines_draft_only before insert or update or delete on public.sales_invoice_lines
for each row execute function public.oday_guard_posted_source_document();

drop trigger if exists purchase_bill_lines_draft_only on public.purchase_bill_lines;
create trigger purchase_bill_lines_draft_only before insert or update or delete on public.purchase_bill_lines
for each row execute function public.oday_guard_posted_source_document();

drop trigger if exists inventory_movements_immutable on public.inventory_movements;
create trigger inventory_movements_immutable before update or delete on public.inventory_movements
for each row execute function public.oday_guard_posted_source_document();

create or replace function public.oday_guard_used_currency_rate()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if exists (
    select 1 from public.sales_invoices
    where organization_id=old.organization_id and currency_code=old.currency_code
      and invoice_date=old.rate_date and status in ('posted','partially_paid','paid')
  ) or exists (
    select 1 from public.purchase_bills
    where organization_id=old.organization_id and currency_code=old.currency_code
      and bill_date=old.rate_date and status in ('posted','partially_paid','paid')
  ) or exists (
    select 1 from public.expenses
    where organization_id=old.organization_id and currency_code=old.currency_code
      and expense_date=old.rate_date and status='posted'
  ) or exists (
    select 1 from public.sales_returns
    where organization_id=old.organization_id and currency_code=old.currency_code
      and return_date=old.rate_date and status='posted'
  ) or exists (
    select 1 from public.purchase_returns
    where organization_id=old.organization_id and currency_code=old.currency_code
      and return_date=old.rate_date and status='posted'
  ) then
    raise exception 'An exchange rate used by a posted document cannot be changed or deleted';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

drop trigger if exists organization_currency_rates_used_immutable on public.organization_currency_rates;
create trigger organization_currency_rates_used_immutable
before update or delete on public.organization_currency_rates
for each row execute function public.oday_guard_used_currency_rate();

create or replace function public.oday_set_fiscal_period_status(
  p_period_id uuid,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_period public.fiscal_periods%rowtype;
  v_year_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_status not in ('open','closed') then raise exception 'Fiscal period status must be open or closed'; end if;

  select * into v_period from public.fiscal_periods where id=p_period_id for update;
  if not found then raise exception 'Fiscal period not found'; end if;
  if not public.oday_has_org_role(v_period.organization_id,array['owner','admin']::text[]) then
    raise exception 'Only organization owners or admins can change fiscal period status';
  end if;

  select status into v_year_status from public.fiscal_years
  where organization_id=v_period.organization_id and id=v_period.fiscal_year_id for update;
  if p_status='open' and v_year_status<>'open' then
    raise exception 'Reopen the fiscal year before reopening one of its periods';
  end if;

  if p_status='closed' then
    if exists (select 1 from public.journal_entries
      where organization_id=v_period.organization_id and fiscal_period_id=v_period.id and status='draft')
      or exists (select 1 from public.sales_invoices
      where organization_id=v_period.organization_id and invoice_date between v_period.starts_on and v_period.ends_on and status='draft')
      or exists (select 1 from public.purchase_bills
      where organization_id=v_period.organization_id and bill_date between v_period.starts_on and v_period.ends_on and status='draft')
      or exists (select 1 from public.expenses
      where organization_id=v_period.organization_id and expense_date between v_period.starts_on and v_period.ends_on and status='draft')
      or exists (select 1 from public.cash_transactions
      where organization_id=v_period.organization_id and transaction_date between v_period.starts_on and v_period.ends_on and status='draft')
      or exists (select 1 from public.payroll_runs
      where organization_id=v_period.organization_id and period_start<=v_period.ends_on and period_end>=v_period.starts_on and status='draft')
      or exists (select 1 from public.sales_returns
      where organization_id=v_period.organization_id and return_date between v_period.starts_on and v_period.ends_on and status='draft')
      or exists (select 1 from public.purchase_returns
      where organization_id=v_period.organization_id and return_date between v_period.starts_on and v_period.ends_on and status='draft')
      then raise exception 'Cannot close a fiscal period while draft documents or entries remain in its date range';
    end if;
    update public.fiscal_periods set status='closed',closed_at=now(),closed_by=auth.uid()
    where id=v_period.id;
  else
    update public.fiscal_periods set status='open',reopened_at=now(),reopened_by=auth.uid()
    where id=v_period.id;
  end if;
end;
$function$;

create or replace function public.oday_set_fiscal_year_status(
  p_fiscal_year_id uuid,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_year public.fiscal_years%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_status not in ('open','closed') then raise exception 'Fiscal year status must be open or closed'; end if;

  select * into v_year from public.fiscal_years where id=p_fiscal_year_id for update;
  if not found then raise exception 'Fiscal year not found'; end if;
  if not public.oday_has_org_role(v_year.organization_id,array['owner','admin']::text[]) then
    raise exception 'Only organization owners or admins can change fiscal year status';
  end if;

  if p_status='closed' then
    if exists (select 1 from public.fiscal_periods
      where organization_id=v_year.organization_id and fiscal_year_id=v_year.id and status<>'closed') then
      raise exception 'All fiscal periods must be closed before closing the fiscal year';
    end if;
    if exists (select 1 from public.journal_entries
      where organization_id=v_year.organization_id and entry_date between v_year.starts_on and v_year.ends_on and status='draft')
      or exists (select 1 from public.sales_invoices
      where organization_id=v_year.organization_id and invoice_date between v_year.starts_on and v_year.ends_on and status='draft')
      or exists (select 1 from public.purchase_bills
      where organization_id=v_year.organization_id and bill_date between v_year.starts_on and v_year.ends_on and status='draft')
      or exists (select 1 from public.expenses
      where organization_id=v_year.organization_id and expense_date between v_year.starts_on and v_year.ends_on and status='draft')
      or exists (select 1 from public.payroll_runs
      where organization_id=v_year.organization_id and period_start<=v_year.ends_on and period_end>=v_year.starts_on and status='draft')
      then raise exception 'Cannot close a fiscal year while draft documents or entries remain';
    end if;
    update public.fiscal_years set status='closed',closed_at=now(),closed_by=auth.uid()
    where id=v_year.id;
  else
    update public.fiscal_years set status='open',reopened_at=now(),reopened_by=auth.uid()
    where id=v_year.id;
  end if;
end;
$function$;

revoke all on function public.oday_guard_posted_source_document() from public,anon,authenticated;
revoke all on function public.oday_guard_used_currency_rate() from public,anon,authenticated;
revoke all on function public.oday_set_fiscal_period_status(uuid,text) from public,anon;
revoke all on function public.oday_set_fiscal_year_status(uuid,text) from public,anon;
grant execute on function public.oday_set_fiscal_period_status(uuid,text) to authenticated;
grant execute on function public.oday_set_fiscal_year_status(uuid,text) to authenticated;
