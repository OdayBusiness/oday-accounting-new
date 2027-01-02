-- The shared activity-reference guard already covers these child tables; remove duplicate validators.
drop trigger if exists activity_scope_guard on public.sales_invoice_lines;
drop trigger if exists activity_scope_guard on public.purchase_bill_lines;
drop trigger if exists activity_scope_guard on public.sales_return_lines;
drop trigger if exists activity_scope_guard on public.purchase_return_lines;
drop trigger if exists activity_scope_guard on public.inventory_adjustment_lines;
drop trigger if exists activity_scope_guard on public.inventory_transfer_lines;
drop trigger if exists activity_scope_guard on public.production_order_lines;
drop trigger if exists activity_scope_guard on public.journal_lines;
drop trigger if exists activity_scope_guard on public.payroll_items;
drop trigger if exists activity_scope_guard on public.payroll_work_inputs;
drop trigger if exists activity_scope_guard on public.opening_balance_lines;
drop trigger if exists product_bom_lines_activity_guard on public.product_bom_lines;
