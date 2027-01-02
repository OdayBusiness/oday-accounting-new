
create or replace function public.oday_validate_branch_organization()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.branch_id is not null and not exists (
    select 1 from public.branches b
    where b.id=new.branch_id and b.organization_id=new.organization_id
  ) then
    raise exception 'Selected branch does not belong to this organization';
  end if;
  return new;
end;
$function$;

create trigger warehouses_branch_org_guard
before insert or update of organization_id,branch_id on public.warehouses
for each row execute function public.oday_validate_branch_organization();

create trigger journal_entries_branch_org_guard
before insert or update of organization_id,branch_id on public.journal_entries
for each row execute function public.oday_validate_branch_organization();

create trigger inventory_movements_branch_org_guard
before insert or update of organization_id,branch_id on public.inventory_movements
for each row execute function public.oday_validate_branch_organization();

create trigger sales_invoices_branch_org_guard
before insert or update of organization_id,branch_id on public.sales_invoices
for each row execute function public.oday_validate_branch_organization();

create trigger purchase_bills_branch_org_guard
before insert or update of organization_id,branch_id on public.purchase_bills
for each row execute function public.oday_validate_branch_organization();

create trigger cash_accounts_branch_org_guard
before insert or update of organization_id,branch_id on public.cash_accounts
for each row execute function public.oday_validate_branch_organization();

create trigger cash_transactions_branch_org_guard
before insert or update of organization_id,branch_id on public.cash_transactions
for each row execute function public.oday_validate_branch_organization();

create trigger expenses_branch_org_guard
before insert or update of organization_id,branch_id on public.expenses
for each row execute function public.oday_validate_branch_organization();

create trigger employees_branch_org_guard
before insert or update of organization_id,branch_id on public.employees
for each row execute function public.oday_validate_branch_organization();

create trigger payroll_runs_branch_org_guard
before insert or update of organization_id,branch_id on public.payroll_runs
for each row execute function public.oday_validate_branch_organization();

create trigger opening_balance_batches_branch_org_guard
before insert or update of organization_id,branch_id on public.opening_balance_batches
for each row execute function public.oday_validate_branch_organization();

create trigger sales_returns_branch_org_guard
before insert or update of organization_id,branch_id on public.sales_returns
for each row execute function public.oday_validate_branch_organization();

create trigger purchase_returns_branch_org_guard
before insert or update of organization_id,branch_id on public.purchase_returns
for each row execute function public.oday_validate_branch_organization();

create trigger inventory_adjustments_branch_org_guard
before insert or update of organization_id,branch_id on public.inventory_adjustments
for each row execute function public.oday_validate_branch_organization();

create trigger inventory_transfers_branch_org_guard
before insert or update of organization_id,branch_id on public.inventory_transfers
for each row execute function public.oday_validate_branch_organization();

create trigger production_orders_branch_org_guard
before insert or update of organization_id,branch_id on public.production_orders
for each row execute function public.oday_validate_branch_organization();

revoke all on function public.oday_validate_branch_organization() from public,anon,authenticated;
