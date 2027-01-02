create or replace function public.oday_reject_posted_document_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_status text;
begin
  v_status := to_jsonb(old)->>'status';
  if v_status = 'posted' then
    raise exception 'Posted documents are immutable; create a reversal or credit document instead';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$function$;

drop trigger if exists sales_invoices_posted_immutable on public.sales_invoices;
create trigger sales_invoices_posted_immutable
before update or delete on public.sales_invoices
for each row execute function public.oday_reject_posted_document_mutation();

drop trigger if exists purchase_bills_posted_immutable on public.purchase_bills;
create trigger purchase_bills_posted_immutable
before update or delete on public.purchase_bills
for each row execute function public.oday_reject_posted_document_mutation();

drop trigger if exists expenses_posted_immutable on public.expenses;
create trigger expenses_posted_immutable
before update or delete on public.expenses
for each row execute function public.oday_reject_posted_document_mutation();

create or replace function public.oday_reject_inventory_movement_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  raise exception 'Inventory movements are append-only; correct stock through a new reversal movement';
end;
$function$;

drop trigger if exists inventory_movements_append_only on public.inventory_movements;
create trigger inventory_movements_append_only
before update or delete on public.inventory_movements
for each row execute function public.oday_reject_inventory_movement_mutation();

create or replace function public.oday_set_fiscal_period_status(
  p_period_id uuid,
  p_status text
)
returns void
language plpgsql
set search_path = public
as $$
declare
  v_period public.fiscal_periods%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if p_status not in ('open','closed') then
    raise exception 'Invalid fiscal period status';
  end if;

  select * into v_period
  from public.fiscal_periods
  where id = p_period_id
  for update;

  if not found then
    raise exception 'Fiscal period not found';
  end if;

  if not (oday_is_platform_admin() or oday_has_org_role(v_period.organization_id, array['owner','admin','accountant'])) then
    raise exception 'Insufficient permissions to manage fiscal periods';
  end if;

  if p_status = 'closed' then
    if exists (
      select 1
      from public.journal_entries je
      where je.organization_id = v_period.organization_id
        and je.entry_date between v_period.starts_on and v_period.ends_on
        and je.status = 'draft'
    ) or exists (
      select 1 from public.sales_invoices si
      where si.organization_id = v_period.organization_id
        and si.invoice_date between v_period.starts_on and v_period.ends_on
        and si.status = 'draft'
    ) or exists (
      select 1 from public.purchase_bills pb
      where pb.organization_id = v_period.organization_id
        and pb.bill_date between v_period.starts_on and v_period.ends_on
        and pb.status = 'draft'
    ) or exists (
      select 1 from public.expenses e
      where e.organization_id = v_period.organization_id
        and e.expense_date between v_period.starts_on and v_period.ends_on
        and e.status = 'draft'
    ) then
      raise exception 'Cannot close a fiscal period while draft financial documents exist';
    end if;
  end if;

  update public.fiscal_periods
  set status = p_status
  where id = p_period_id;
end;
$$;

revoke all on function public.oday_set_fiscal_period_status(uuid,text) from public, anon;
grant execute on function public.oday_set_fiscal_period_status(uuid,text) to authenticated;