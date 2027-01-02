-- Enforce activity-module entitlements at the database layer.
-- Existing permissive organization/role policies remain in place; this
-- restrictive policy adds the required module entitlement as an AND condition.

create or replace function public.oday_has_module_access(
  p_organization_id uuid,
  p_module_code text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    coalesce(public.oday_is_platform_admin(), false)
    or exists (
      select 1
      from public.organizations o
      join public.activity_types a
        on a.id = o.activity_type_id
       and a.is_active = true
      join public.organization_members m
        on m.organization_id = o.id
       and m.user_id = (select auth.uid())
       and m.status = 'active'
      join public.activity_modules am
        on am.activity_type_id = o.activity_type_id
       and am.module_code = p_module_code
       and am.is_enabled = true
      where o.id = p_organization_id
        and o.status = 'active'
        and public.oday_has_valid_subscription(o.id)
    );
$function$;

revoke all on function public.oday_has_module_access(uuid, text) from public, anon;
grant execute on function public.oday_has_module_access(uuid, text) to authenticated;

do $migration$
declare
  r record;
begin
  for r in
    select *
    from (values
      ('cash_accounts', 'cash'),
      ('cash_transaction_allocations', 'cash'),
      ('cash_transactions', 'cash'),
      ('chart_of_accounts', 'chart_of_accounts'),
      ('employees', 'employees'),
      ('expenses', 'expenses'),
      ('fiscal_periods', 'fiscal_periods'),
      ('fiscal_years', 'fiscal_periods'),
      ('inventory_adjustment_lines', 'inventory'),
      ('inventory_adjustments', 'inventory'),
      ('inventory_movements', 'inventory'),
      ('inventory_transfer_lines', 'inventory'),
      ('inventory_transfers', 'inventory'),
      ('journal_entries', 'journal_entries'),
      ('journal_lines', 'journal_entries'),
      ('opening_balance_batches', 'opening_balances'),
      ('opening_balance_lines', 'opening_balances'),
      ('organization_currency_rates', 'exchange_rates'),
      ('payroll_items', 'payroll'),
      ('payroll_run_payments', 'payroll'),
      ('payroll_runs', 'payroll'),
      ('payroll_work_inputs', 'payroll'),
      ('product_bom_lines', 'production'),
      ('product_boms', 'production'),
      ('production_order_lines', 'production'),
      ('production_orders', 'production'),
      ('products', 'products'),
      ('purchase_bill_lines', 'purchases'),
      ('purchase_bills', 'purchases'),
      ('purchase_return_lines', 'purchase_returns'),
      ('purchase_returns', 'purchase_returns'),
      ('sales_invoice_lines', 'sales'),
      ('sales_invoices', 'sales'),
      ('sales_return_lines', 'sales_returns'),
      ('sales_returns', 'sales_returns'),
      ('tax_codes', 'tax_codes'),
      ('warehouses', 'inventory')
    ) as mapping(table_name, module_code)
  loop
    execute format(
      'drop policy if exists %I on public.%I',
      'module_entitlement_' || r.table_name,
      r.table_name
    );
    execute format(
      'create policy %I on public.%I as restrictive for all to authenticated using (public.oday_has_module_access(organization_id, %L)) with check (public.oday_has_module_access(organization_id, %L))',
      'module_entitlement_' || r.table_name,
      r.table_name,
      r.module_code,
      r.module_code
    );
  end loop;
end;
$migration$;

-- A party can be accessed through either enabled customer or supplier module.
drop policy if exists module_entitlement_parties on public.parties;
create policy module_entitlement_parties
on public.parties
as restrictive
for all
to authenticated
using (
  (party_type in ('customer', 'both')
    and public.oday_has_module_access(organization_id, 'customers'))
  or
  (party_type in ('supplier', 'both')
    and public.oday_has_module_access(organization_id, 'suppliers'))
)
with check (
  (party_type in ('customer', 'both')
    and public.oday_has_module_access(organization_id, 'customers'))
  or
  (party_type in ('supplier', 'both')
    and public.oday_has_module_access(organization_id, 'suppliers'))
);
