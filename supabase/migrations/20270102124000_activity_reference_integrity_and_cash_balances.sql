-- Enforce activity ownership on every cross-activity reference used by accounting documents.
create or replace function public.oday_activity_reference_valid(p_organization_id uuid,p_reference_kind text,p_reference_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
 select auth.uid() is not null and (public.oday_is_platform_admin() or p_reference_id is null or case p_reference_kind
 when 'account' then exists(select 1 from public.chart_of_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
 when 'party' then exists(select 1 from public.parties x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
 when 'product' then exists(select 1 from public.products x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
 when 'tax_code' then exists(select 1 from public.tax_codes x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
 when 'cash_account' then exists(select 1 from public.cash_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
 when 'warehouse' then exists(select 1 from public.warehouses x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
 when 'employee' then exists(select 1 from public.employees x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
 when 'journal_entry' then exists(select 1 from public.journal_entries x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
 when 'sales_invoice' then exists(select 1 from public.sales_invoices x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
 when 'purchase_bill' then exists(select 1 from public.purchase_bills x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
 when 'bom' then exists(select 1 from public.product_boms x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
 else false end);
$function$;
revoke all on function public.oday_activity_reference_valid(uuid,text,uuid) from public,anon;
grant execute on function public.oday_activity_reference_valid(uuid,text,uuid) to authenticated;

create or replace view public.oday_cash_account_balances with (security_invoker=true) as
select ca.organization_id,ca.id as cash_account_id,ca.code,ca.name,ca.account_kind,ca.account_id,
 coalesce(sum(jl.debit-jl.credit),0)::numeric(20,6) as balance
from public.cash_accounts ca
left join (select l.organization_id,l.account_id,e.branch_id,l.debit,l.credit
 from public.journal_lines l join public.journal_entries e
 on e.organization_id=l.organization_id and e.id=l.journal_entry_id and e.status='posted') jl
 on jl.organization_id=ca.organization_id and jl.account_id=ca.account_id and jl.branch_id=ca.branch_id
where ca.is_active group by ca.organization_id,ca.id,ca.code,ca.name,ca.account_kind,ca.account_id;

-- Cash accounts and stock movements must reference resources belonging to this activity.
drop policy if exists cash_accounts_activity_references_enforced on public.cash_accounts;
create policy cash_accounts_activity_references_enforced on public.cash_accounts as restrictive for all to authenticated
using(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'account',account_id))
with check(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'account',account_id));

drop policy if exists inventory_movements_activity_references_enforced on public.inventory_movements;
create policy inventory_movements_activity_references_enforced on public.inventory_movements as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'product',product_id) and public.oday_activity_reference_valid(organization_id,'warehouse',warehouse_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'product',product_id) and public.oday_activity_reference_valid(organization_id,'warehouse',warehouse_id)));

-- Sales, purchasing, returns and expenses.
drop policy if exists sales_invoices_activity_references_enforced on public.sales_invoices;
create policy sales_invoices_activity_references_enforced on public.sales_invoices as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',customer_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',customer_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id)));

drop policy if exists purchase_bills_activity_references_enforced on public.purchase_bills;
create policy purchase_bills_activity_references_enforced on public.purchase_bills as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',supplier_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',supplier_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id)));

drop policy if exists sales_returns_activity_references_enforced on public.sales_returns;
create policy sales_returns_activity_references_enforced on public.sales_returns as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',customer_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'sales_invoice',original_invoice_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',customer_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'sales_invoice',original_invoice_id)));

drop policy if exists purchase_returns_activity_references_enforced on public.purchase_returns;
create policy purchase_returns_activity_references_enforced on public.purchase_returns as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',supplier_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'purchase_bill',original_bill_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'party',supplier_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'purchase_bill',original_bill_id)));

drop policy if exists expenses_activity_references_enforced on public.expenses;
create policy expenses_activity_references_enforced on public.expenses as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'account',expense_account_id) and public.oday_activity_reference_valid(organization_id,'account',tax_account_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'party',party_id) and public.oday_activity_reference_valid(organization_id,'journal_entry',journal_entry_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'account',expense_account_id) and public.oday_activity_reference_valid(organization_id,'account',tax_account_id) and public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'party',party_id) and public.oday_activity_reference_valid(organization_id,'journal_entry',journal_entry_id)));

drop policy if exists cash_transactions_activity_references_enforced on public.cash_transactions;
create policy cash_transactions_activity_references_enforced on public.cash_transactions as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'party',party_id) and public.oday_activity_reference_valid(organization_id,'account',counter_account_id) and public.oday_activity_reference_valid(organization_id,'journal_entry',journal_entry_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id) and public.oday_activity_reference_valid(organization_id,'party',party_id) and public.oday_activity_reference_valid(organization_id,'account',counter_account_id) and public.oday_activity_reference_valid(organization_id,'journal_entry',journal_entry_id)));

-- Journal, inventory, manufacturing and payroll child records.
drop policy if exists journal_lines_activity_references_enforced on public.journal_lines;
create policy journal_lines_activity_references_enforced on public.journal_lines as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'account',account_id) and public.oday_activity_reference_valid(organization_id,'party',party_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'account',account_id) and public.oday_activity_reference_valid(organization_id,'party',party_id)));

drop policy if exists inventory_adjustment_lines_activity_references_enforced on public.inventory_adjustment_lines;
create policy inventory_adjustment_lines_activity_references_enforced on public.inventory_adjustment_lines as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (exists(select 1 from public.inventory_adjustments h where h.id=adjustment_id and h.organization_id=inventory_adjustment_lines.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id)) and public.oday_activity_reference_valid(organization_id,'product',product_id)))
with check(public.oday_is_platform_admin() or (exists(select 1 from public.inventory_adjustments h where h.id=adjustment_id and h.organization_id=inventory_adjustment_lines.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id)) and public.oday_activity_reference_valid(organization_id,'product',product_id)));

drop policy if exists inventory_transfer_lines_activity_references_enforced on public.inventory_transfer_lines;
create policy inventory_transfer_lines_activity_references_enforced on public.inventory_transfer_lines as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (exists(select 1 from public.inventory_transfers h where h.id=transfer_id and h.organization_id=inventory_transfer_lines.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id)) and public.oday_activity_reference_valid(organization_id,'product',product_id)))
with check(public.oday_is_platform_admin() or (exists(select 1 from public.inventory_transfers h where h.id=transfer_id and h.organization_id=inventory_transfer_lines.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id)) and public.oday_activity_reference_valid(organization_id,'product',product_id)));

drop policy if exists production_orders_activity_references_enforced on public.production_orders;
create policy production_orders_activity_references_enforced on public.production_orders as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'product',finished_product_id) and public.oday_activity_reference_valid(organization_id,'warehouse',finished_warehouse_id) and public.oday_activity_reference_valid(organization_id,'account',overhead_account_id) and public.oday_activity_reference_valid(organization_id,'bom',bom_id)))
with check(public.oday_is_platform_admin() or (public.oday_activity_reference_valid(organization_id,'product',finished_product_id) and public.oday_activity_reference_valid(organization_id,'warehouse',finished_warehouse_id) and public.oday_activity_reference_valid(organization_id,'account',overhead_account_id) and public.oday_activity_reference_valid(organization_id,'bom',bom_id)));

drop policy if exists production_order_lines_activity_references_enforced on public.production_order_lines;
create policy production_order_lines_activity_references_enforced on public.production_order_lines as restrictive for all to authenticated
using(public.oday_is_platform_admin() or (exists(select 1 from public.production_orders h where h.id=production_order_id and h.organization_id=production_order_lines.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id)) and public.oday_activity_reference_valid(organization_id,'product',material_product_id) and public.oday_activity_reference_valid(organization_id,'warehouse',warehouse_id)))
with check(public.oday_is_platform_admin() or (exists(select 1 from public.production_orders h where h.id=production_order_id and h.organization_id=production_order_lines.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id)) and public.oday_activity_reference_valid(organization_id,'product',material_product_id) and public.oday_activity_reference_valid(organization_id,'warehouse',warehouse_id)));

drop policy if exists payroll_items_activity_references_enforced on public.payroll_items;
create policy payroll_items_activity_references_enforced on public.payroll_items as restrictive for all to authenticated
using(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'employee',employee_id))
with check(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'employee',employee_id));

drop policy if exists payroll_work_inputs_activity_references_enforced on public.payroll_work_inputs;
create policy payroll_work_inputs_activity_references_enforced on public.payroll_work_inputs as restrictive for all to authenticated
using(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'employee',employee_id))
with check(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'employee',employee_id));

drop policy if exists payroll_run_payments_activity_references_enforced on public.payroll_run_payments;
create policy payroll_run_payments_activity_references_enforced on public.payroll_run_payments as restrictive for all to authenticated
using(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'journal_entry',journal_entry_id))
with check(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'journal_entry',journal_entry_id));

drop policy if exists opening_balance_lines_activity_references_enforced on public.opening_balance_lines;
create policy opening_balance_lines_activity_references_enforced on public.opening_balance_lines as restrictive for all to authenticated
using(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id))
with check(public.oday_is_platform_admin() or public.oday_activity_reference_valid(organization_id,'cash_account',cash_account_id));
