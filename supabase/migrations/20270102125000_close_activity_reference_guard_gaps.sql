CREATE OR REPLACE FUNCTION public.oday_activity_reference_valid(p_organization_id uuid, p_reference_kind text, p_reference_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(public.oday_is_platform_admin(),false)
  or (
   auth.uid() is not null
   and public.oday_is_org_member(p_organization_id)
   and public.oday_has_valid_subscription(p_organization_id)
   and public.oday_current_activity_id(p_organization_id) is not null
   and (
    p_reference_id is null
    or case p_reference_kind
    when 'account' then exists(select 1 from public.chart_of_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'party' then exists(select 1 from public.parties x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'product' then exists(select 1 from public.products x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'tax_code' then exists(select 1 from public.tax_codes x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'fiscal_period' then exists(select 1 from public.fiscal_periods x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'cash_account' then exists(select 1 from public.cash_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'warehouse' then exists(select 1 from public.warehouses x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'employee' then exists(select 1 from public.employees x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'journal_entry' then exists(select 1 from public.journal_entries x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'sales_invoice' then exists(select 1 from public.sales_invoices x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'purchase_bill' then exists(select 1 from public.purchase_bills x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'sales_return' then exists(select 1 from public.sales_returns x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'purchase_return' then exists(select 1 from public.purchase_returns x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'expense' then exists(select 1 from public.expenses x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'inventory_adjustment' then exists(select 1 from public.inventory_adjustments x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'inventory_transfer' then exists(select 1 from public.inventory_transfers x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'production_order' then exists(select 1 from public.production_orders x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'payroll_run' then exists(select 1 from public.payroll_runs x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'opening_balance_batch' then exists(select 1 from public.opening_balance_batches x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'cash_transaction' then exists(select 1 from public.cash_transactions x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'bom' then exists(select 1 from public.product_boms x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'fiscal_year' then exists(select 1 from public.fiscal_years x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'sales_invoice_line' then exists(select 1 from public.sales_invoice_lines l join public.sales_invoices h on h.id=l.invoice_id and h.organization_id=l.organization_id where l.id=p_reference_id and l.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id) and exists(select 1 from public.products p where p.id=l.product_id and p.organization_id=l.organization_id and p.activity_type_id=public.oday_current_activity_id(p_organization_id)))
    when 'purchase_bill_line' then exists(select 1 from public.purchase_bill_lines l join public.purchase_bills h on h.id=l.bill_id and h.organization_id=l.organization_id where l.id=p_reference_id and l.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id) and exists(select 1 from public.products p where p.id=l.product_id and p.organization_id=l.organization_id and p.activity_type_id=public.oday_current_activity_id(p_organization_id)))
    when 'opening_balance_line' then exists(select 1 from public.opening_balance_lines l join public.opening_balance_batches b on b.id=l.batch_id and b.organization_id=l.organization_id where l.id=p_reference_id and l.organization_id=p_organization_id and public.oday_branch_matches_current_activity(b.organization_id,b.branch_id))
    else false
    end
   )
  );
$function$
;

CREATE OR REPLACE FUNCTION public.oday_validate_activity_references_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v jsonb:=to_jsonb(new); o uuid:=(v->>'organization_id')::uuid;
begin
 if o is null then raise exception 'Organization is required for activity-scoped records'; end if;
 case tg_table_name
 when 'journal_entries' then
  if not public.oday_activity_reference_valid(o,'fiscal_period',(v->>'fiscal_period_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'reversal_of_entry_id')::uuid) then raise exception 'Journal entry references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'fiscal_period',(v->>'fiscal_period_id')::uuid) then raise exception 'Journal entry fiscal period must belong to the selected activity'; end if;
 when 'sales_invoices' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Sales invoice references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) then raise exception 'Sales invoice references must belong to the selected activity'; end if;
 when 'purchase_bills' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Purchase bill references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) then raise exception 'Purchase bill references must belong to the selected activity'; end if;
 when 'sales_returns' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'original_invoice_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Sales return references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'customer_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'original_invoice_id')::uuid) then raise exception 'Sales return references must belong to the selected activity'; end if;
 when 'purchase_returns' then
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'original_bill_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Purchase return references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'party',(v->>'supplier_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'original_bill_id')::uuid) then raise exception 'Purchase return references must belong to the selected activity'; end if;
 when 'expenses' then
  if not public.oday_activity_reference_valid(o,'account',(v->>'expense_account_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'tax_account_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Expense references must belong to the selected activity'; end if;
 when 'cash_transactions' then
  if not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'counter_account_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Cash transaction references must belong to the selected activity'; end if;
 when 'cash_accounts' then
  if not public.oday_activity_reference_valid(o,'account',(v->>'account_id')::uuid) then raise exception 'Cash account ledger must belong to the selected activity'; end if;
 when 'inventory_movements' then
  if not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'Inventory movement references must belong to the selected activity'; end if;
 when 'inventory_adjustments' then
  if not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Adjustment references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'Adjustment warehouse must belong to the selected activity'; end if;
 when 'inventory_transfers' then
  if not public.oday_activity_reference_valid(o,'warehouse',(v->>'source_warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'destination_warehouse_id')::uuid) then raise exception 'Transfer warehouses must belong to the selected activity'; end if;
 when 'production_orders' then
  if not public.oday_activity_reference_valid(o,'product',(v->>'finished_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'finished_warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'overhead_account_id')::uuid) or not public.oday_activity_reference_valid(o,'bom',(v->>'bom_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Production order references must belong to the selected activity'; end if;
  if not public.oday_activity_reference_valid(o,'product',(v->>'finished_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'finished_warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'overhead_account_id')::uuid) or not public.oday_activity_reference_valid(o,'bom',(v->>'bom_id')::uuid) then raise exception 'Production order references must belong to the selected activity'; end if;
 when 'sales_invoice_lines' then
  if not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'invoice_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Sales invoice line references must belong to the selected activity'; end if;
 when 'purchase_bill_lines' then
  if not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'bill_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Purchase bill line references must belong to the selected activity'; end if;
 when 'sales_return_lines' then
  if not public.oday_activity_reference_valid(o,'sales_return',(v->>'sales_return_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice_line',(v->>'original_invoice_line_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Sales return line references must belong to the selected activity'; end if;
 when 'purchase_return_lines' then
  if not public.oday_activity_reference_valid(o,'purchase_return',(v->>'purchase_return_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill_line',(v->>'original_bill_line_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) or not public.oday_activity_reference_valid(o,'tax_code',(v->>'tax_code_id')::uuid) then raise exception 'Purchase return line references must belong to the selected activity'; end if;
 when 'inventory_adjustment_lines' then
  if not public.oday_activity_reference_valid(o,'inventory_adjustment',(v->>'adjustment_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) then raise exception 'Adjustment line references must belong to the selected activity'; end if;
 when 'inventory_transfer_lines' then
  if not public.oday_activity_reference_valid(o,'inventory_transfer',(v->>'transfer_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) then raise exception 'Transfer line references must belong to the selected activity'; end if;
 when 'production_order_lines' then
  if not public.oday_activity_reference_valid(o,'production_order',(v->>'production_order_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'material_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'Production line references must belong to the selected activity'; end if;
 when 'product_bom_lines' then
  if not public.oday_activity_reference_valid(o,'bom',(v->>'bom_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'material_product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'BOM line references must belong to the selected activity'; end if;
 when 'journal_lines' then
  if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) then raise exception 'Journal line references must belong to the selected activity'; end if;
 when 'opening_balance_lines' then
  if not public.oday_activity_reference_valid(o,'opening_balance_batch',(v->>'batch_id')::uuid) or not public.oday_activity_reference_valid(o,'account',(v->>'account_id')::uuid) or not public.oday_activity_reference_valid(o,'party',(v->>'party_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_account',(v->>'cash_account_id')::uuid) or not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid) or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then raise exception 'Opening balance line references must belong to the selected activity'; end if;
 when 'payroll_items' then
  if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'payroll_run_id')::uuid) or not public.oday_activity_reference_valid(o,'employee',(v->>'employee_id')::uuid) then raise exception 'Payroll item references must belong to the selected activity'; end if;
 when 'payroll_work_inputs' then
  if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'payroll_run_id')::uuid) or not public.oday_activity_reference_valid(o,'employee',(v->>'employee_id')::uuid) then raise exception 'Payroll input references must belong to the selected activity'; end if;
 when 'payroll_runs' then
  if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Payroll journal entry must belong to the selected activity'; end if;
 when 'opening_balance_batches' then
  if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Opening balance journal entry must belong to the selected activity'; end if;
 when 'product_boms' then
  if (v->>'activity_type_id')::uuid is distinct from public.oday_current_activity_id(o) or not public.oday_activity_reference_valid(o,'product',(v->>'finished_product_id')::uuid) then raise exception 'Bill of materials must belong to the selected activity and product'; end if;
 when 'payroll_run_payments' then
  if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'payroll_run_id')::uuid) or not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'cash_transaction_id')::uuid) or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid) then raise exception 'Payroll payment references must belong to the selected activity'; end if;
 when 'cash_transaction_allocations' then
  if not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'cash_transaction_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'sales_invoice_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'purchase_bill_id')::uuid) or not public.oday_activity_reference_valid(o,'expense',(v->>'expense_id')::uuid) or not public.oday_activity_reference_valid(o,'opening_balance_line',(v->>'opening_balance_line_id')::uuid) then raise exception 'Cash allocation references must belong to the selected activity'; end if;
 else
  raise exception 'Unsupported activity reference trigger table: %',tg_table_name;
 end case;
 return new;
end;
$function$
;

drop trigger if exists product_boms_activity_reference_guard on public.product_boms;
create trigger product_boms_activity_reference_guard
before insert or update on public.product_boms
for each row execute function public.oday_validate_activity_references_trigger();