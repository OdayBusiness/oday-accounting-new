-- Enforce activity ownership on secondary records and allocation links.
drop policy if exists payroll_items_selected_activity_enforced on public.payroll_items;
create policy payroll_items_selected_activity_enforced on public.payroll_items as restrictive for all to authenticated
using (public.oday_is_platform_admin() or exists(select 1 from public.payroll_runs r where r.id=payroll_items.payroll_run_id and r.organization_id=payroll_items.organization_id and public.oday_branch_matches_current_activity(r.organization_id,r.branch_id)))
with check (public.oday_is_platform_admin() or exists(select 1 from public.payroll_runs r where r.id=payroll_items.payroll_run_id and r.organization_id=payroll_items.organization_id and public.oday_branch_matches_current_activity(r.organization_id,r.branch_id)));

drop policy if exists payroll_work_inputs_selected_activity_enforced on public.payroll_work_inputs;
create policy payroll_work_inputs_selected_activity_enforced on public.payroll_work_inputs as restrictive for all to authenticated
using (public.oday_is_platform_admin() or exists(select 1 from public.payroll_runs r where r.id=payroll_work_inputs.payroll_run_id and r.organization_id=payroll_work_inputs.organization_id and public.oday_branch_matches_current_activity(r.organization_id,r.branch_id)))
with check (public.oday_is_platform_admin() or exists(select 1 from public.payroll_runs r where r.id=payroll_work_inputs.payroll_run_id and r.organization_id=payroll_work_inputs.organization_id and public.oday_branch_matches_current_activity(r.organization_id,r.branch_id)));

drop policy if exists payroll_run_payments_selected_activity_enforced on public.payroll_run_payments;
create policy payroll_run_payments_selected_activity_enforced on public.payroll_run_payments as restrictive for all to authenticated
using (public.oday_is_platform_admin() or (
 exists(select 1 from public.payroll_runs r where r.id=payroll_run_payments.payroll_run_id and r.organization_id=payroll_run_payments.organization_id and public.oday_branch_matches_current_activity(r.organization_id,r.branch_id))
 and exists(select 1 from public.cash_transactions ct where ct.id=payroll_run_payments.cash_transaction_id and ct.organization_id=payroll_run_payments.organization_id and public.oday_branch_matches_current_activity(ct.organization_id,ct.branch_id))
))
with check (public.oday_is_platform_admin() or (
 exists(select 1 from public.payroll_runs r where r.id=payroll_run_payments.payroll_run_id and r.organization_id=payroll_run_payments.organization_id and public.oday_branch_matches_current_activity(r.organization_id,r.branch_id))
 and exists(select 1 from public.cash_transactions ct where ct.id=payroll_run_payments.cash_transaction_id and ct.organization_id=payroll_run_payments.organization_id and public.oday_branch_matches_current_activity(ct.organization_id,ct.branch_id))
));

drop policy if exists opening_balance_lines_selected_activity_enforced on public.opening_balance_lines;
create policy opening_balance_lines_selected_activity_enforced on public.opening_balance_lines as restrictive for all to authenticated
using (public.oday_is_platform_admin() or (
 exists(select 1 from public.opening_balance_batches b where b.id=opening_balance_lines.batch_id and b.organization_id=opening_balance_lines.organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id))
 and (opening_balance_lines.account_id is null or exists(select 1 from public.chart_of_accounts a where a.id=opening_balance_lines.account_id and a.organization_id=opening_balance_lines.organization_id and a.activity_type_id=public.oday_current_activity_id(opening_balance_lines.organization_id)))
 and (opening_balance_lines.party_id is null or exists(select 1 from public.parties p where p.id=opening_balance_lines.party_id and p.organization_id=opening_balance_lines.organization_id and p.activity_type_id=public.oday_current_activity_id(opening_balance_lines.organization_id)))
 and (opening_balance_lines.product_id is null or exists(select 1 from public.products p where p.id=opening_balance_lines.product_id and p.organization_id=opening_balance_lines.organization_id and p.activity_type_id=public.oday_current_activity_id(opening_balance_lines.organization_id)))
 and (opening_balance_lines.warehouse_id is null or exists(select 1 from public.warehouses w where w.id=opening_balance_lines.warehouse_id and w.organization_id=opening_balance_lines.organization_id and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id)))
))
with check (public.oday_is_platform_admin() or (
 exists(select 1 from public.opening_balance_batches b where b.id=opening_balance_lines.batch_id and b.organization_id=opening_balance_lines.organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id))
 and (opening_balance_lines.account_id is null or exists(select 1 from public.chart_of_accounts a where a.id=opening_balance_lines.account_id and a.organization_id=opening_balance_lines.organization_id and a.activity_type_id=public.oday_current_activity_id(opening_balance_lines.organization_id)))
 and (opening_balance_lines.party_id is null or exists(select 1 from public.parties p where p.id=opening_balance_lines.party_id and p.organization_id=opening_balance_lines.organization_id and p.activity_type_id=public.oday_current_activity_id(opening_balance_lines.organization_id)))
 and (opening_balance_lines.product_id is null or exists(select 1 from public.products p where p.id=opening_balance_lines.product_id and p.organization_id=opening_balance_lines.organization_id and p.activity_type_id=public.oday_current_activity_id(opening_balance_lines.organization_id)))
 and (opening_balance_lines.warehouse_id is null or exists(select 1 from public.warehouses w where w.id=opening_balance_lines.warehouse_id and w.organization_id=opening_balance_lines.organization_id and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id)))
));

drop policy if exists cash_transaction_allocations_selected_activity_enforced on public.cash_transaction_allocations;
create policy cash_transaction_allocations_selected_activity_enforced on public.cash_transaction_allocations as restrictive for all to authenticated
using (public.oday_is_platform_admin() or (
 exists(select 1 from public.cash_transactions ct where ct.id=cash_transaction_allocations.cash_transaction_id and ct.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(ct.organization_id,ct.branch_id))
 and (cash_transaction_allocations.sales_invoice_id is null or exists(select 1 from public.sales_invoices i where i.id=cash_transaction_allocations.sales_invoice_id and i.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(i.organization_id,i.branch_id)))
 and (cash_transaction_allocations.purchase_bill_id is null or exists(select 1 from public.purchase_bills b where b.id=cash_transaction_allocations.purchase_bill_id and b.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id)))
 and (cash_transaction_allocations.expense_id is null or exists(select 1 from public.expenses e where e.id=cash_transaction_allocations.expense_id and e.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(e.organization_id,e.branch_id)))
 and (cash_transaction_allocations.opening_balance_line_id is null or exists(select 1 from public.opening_balance_lines l join public.opening_balance_batches b on b.id=l.batch_id and b.organization_id=l.organization_id where l.id=cash_transaction_allocations.opening_balance_line_id and l.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id)))
))
with check (public.oday_is_platform_admin() or (
 exists(select 1 from public.cash_transactions ct where ct.id=cash_transaction_allocations.cash_transaction_id and ct.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(ct.organization_id,ct.branch_id))
 and (cash_transaction_allocations.sales_invoice_id is null or exists(select 1 from public.sales_invoices i where i.id=cash_transaction_allocations.sales_invoice_id and i.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(i.organization_id,i.branch_id)))
 and (cash_transaction_allocations.purchase_bill_id is null or exists(select 1 from public.purchase_bills b where b.id=cash_transaction_allocations.purchase_bill_id and b.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id)))
 and (cash_transaction_allocations.expense_id is null or exists(select 1 from public.expenses e where e.id=cash_transaction_allocations.expense_id and e.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(e.organization_id,e.branch_id)))
 and (cash_transaction_allocations.opening_balance_line_id is null or exists(select 1 from public.opening_balance_lines l join public.opening_balance_batches b on b.id=l.batch_id and b.organization_id=l.organization_id where l.id=cash_transaction_allocations.opening_balance_line_id and l.organization_id=cash_transaction_allocations.organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id)))
));
