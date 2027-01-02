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
  if not public.oday_activity_reference_valid(o,'fiscal_period',(v->>'fiscal_period_id')::uuid)
   or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'reversal_of_entry_id')::uuid) then
   raise exception 'Journal entry references must belong to the selected activity';
  end if;
  if v->>'source_id' is not null then
   case v->>'source_module'
    when 'sales_invoice' then if not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'purchase_bill' then if not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'expense' then if not public.oday_activity_reference_valid(o,'expense',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'cash_transaction' then if not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'party_settlement' then if not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'payroll' then if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'purchase_return' then if not public.oday_activity_reference_valid(o,'purchase_return',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'sales_return' then if not public.oday_activity_reference_valid(o,'sales_return',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'inventory_adjustment' then if not public.oday_activity_reference_valid(o,'inventory_adjustment',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'inventory_transfer' then if not public.oday_activity_reference_valid(o,'inventory_transfer',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'production_order' then if not public.oday_activity_reference_valid(o,'production_order',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'opening_balance' then if not public.oday_activity_reference_valid(o,'opening_balance_batch',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'journal_reversal' then if not public.oday_activity_reference_valid(o,'journal_entry',(v->>'source_id')::uuid) then raise exception 'Journal source belongs to another activity'; end if;
    when 'payroll_payment' then null;
    else raise exception 'Unsupported journal source module: %',v->>'source_module';
   end case;
  elsif v->>'source_module' not in ('manual_journal','cash_transfer') then
   raise exception 'Journal source id is required for this source module';
  end if;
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
  if not public.oday_activity_reference_valid(o,'product',(v->>'product_id')::uuid)
   or not public.oday_activity_reference_valid(o,'warehouse',(v->>'warehouse_id')::uuid) then
   raise exception 'Inventory movement references must belong to the selected activity';
  end if;
  if (v->>'source_module') is null and (v->>'source_id') is not null
   or (v->>'source_module') is not null and (v->>'source_id') is null then
   raise exception 'Inventory movement source module and source id must be supplied together';
  end if;
  if v->>'source_id' is not null then
   case v->>'source_module'
    when 'sales_invoice' then if not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'purchase_bill' then if not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'sales_return' then if not public.oday_activity_reference_valid(o,'sales_return',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'purchase_return' then if not public.oday_activity_reference_valid(o,'purchase_return',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'inventory_adjustment' then if not public.oday_activity_reference_valid(o,'inventory_adjustment',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'inventory_transfer' then if not public.oday_activity_reference_valid(o,'inventory_transfer',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'opening_balance' then if not public.oday_activity_reference_valid(o,'opening_balance_batch',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    when 'production_order' then if not public.oday_activity_reference_valid(o,'production_order',(v->>'source_id')::uuid) then raise exception 'Inventory movement source belongs to another activity'; end if;
    else raise exception 'Unsupported inventory movement source module: %',v->>'source_module';
   end case;
  end if;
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
  if not public.oday_activity_reference_valid(o,'payroll_run',(v->>'payroll_run_id')::uuid)
   or not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'cash_transaction_id')::uuid)
   or not public.oday_activity_reference_valid(o,'journal_entry',(v->>'journal_entry_id')::uuid)
   or not exists(select 1 from public.journal_entries j
     where j.id=(v->>'journal_entry_id')::uuid and j.organization_id=o
      and j.source_module='payroll_payment' and j.source_id=(v->>'id')::uuid) then
   raise exception 'Payroll payment references must belong to the selected activity and source payment';
  end if;
 when 'cash_transaction_allocations' then
  if not public.oday_activity_reference_valid(o,'cash_transaction',(v->>'cash_transaction_id')::uuid) or not public.oday_activity_reference_valid(o,'sales_invoice',(v->>'sales_invoice_id')::uuid) or not public.oday_activity_reference_valid(o,'purchase_bill',(v->>'purchase_bill_id')::uuid) or not public.oday_activity_reference_valid(o,'expense',(v->>'expense_id')::uuid) or not public.oday_activity_reference_valid(o,'opening_balance_line',(v->>'opening_balance_line_id')::uuid) then raise exception 'Cash allocation references must belong to the selected activity'; end if;
 else
  raise exception 'Unsupported activity reference trigger table: %',tg_table_name;
 end case;
 return new;
end;
$function$
;