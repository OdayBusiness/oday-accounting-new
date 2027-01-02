
create or replace function public.oday_guard_posted_source_document()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_old_status text;
  v_new_status text;
begin
  if tg_table_name in ('sales_invoices','purchase_bills','expenses') then
    if old.status<>'draft' then
      raise exception 'Posted or cancelled source documents are immutable; use a correcting document';
    end if;
    return old;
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

create or replace function public.oday_guard_used_currency_rate()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_org uuid;
  v_currency char(3);
  v_date date;
begin
  for v_org,v_currency,v_date in
    select old.organization_id,old.currency_code,old.rate_date
    union all
    select new.organization_id,new.currency_code,new.rate_date where tg_op='UPDATE'
  loop
    if exists (
      select 1 from public.sales_invoices
      where organization_id=v_org and currency_code=v_currency and invoice_date=v_date
        and status in ('posted','partially_paid','paid')
    ) or exists (
      select 1 from public.purchase_bills
      where organization_id=v_org and currency_code=v_currency and bill_date=v_date
        and status in ('posted','partially_paid','paid')
    ) or exists (
      select 1 from public.expenses
      where organization_id=v_org and currency_code=v_currency and expense_date=v_date and status='posted'
    ) or exists (
      select 1 from public.cash_transactions
      where organization_id=v_org and currency_code=v_currency and transaction_date=v_date and status='posted'
    ) or exists (
      select 1 from public.sales_returns
      where organization_id=v_org and currency_code=v_currency and return_date=v_date and status='posted'
    ) or exists (
      select 1 from public.purchase_returns
      where organization_id=v_org and currency_code=v_currency and return_date=v_date and status='posted'
    ) then
      raise exception 'An exchange rate used by a posted document cannot be changed or deleted';
    end if;
  end loop;
  if tg_op='DELETE' then return old; end if;
  return new;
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
      or exists (select 1 from public.cash_transactions
      where organization_id=v_year.organization_id and transaction_date between v_year.starts_on and v_year.ends_on and status='draft')
      or exists (select 1 from public.payroll_runs
      where organization_id=v_year.organization_id and period_start<=v_year.ends_on and period_end>=v_year.starts_on and status='draft')
      or exists (select 1 from public.sales_returns
      where organization_id=v_year.organization_id and return_date between v_year.starts_on and v_year.ends_on and status='draft')
      or exists (select 1 from public.purchase_returns
      where organization_id=v_year.organization_id and return_date between v_year.starts_on and v_year.ends_on and status='draft')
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
