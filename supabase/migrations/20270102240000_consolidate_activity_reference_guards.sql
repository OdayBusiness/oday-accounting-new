-- Use the shared reference guard for journal fiscal periods and remove duplicate header validators.
do $block$
declare v_def text; v_new text;
begin
 select pg_get_functiondef('public.oday_activity_reference_valid(uuid,text,uuid)'::regprocedure) into v_def;
 v_new:=replace(v_def,
  '    when ''fiscal_year'' then',
  '    when ''fiscal_period'' then exists(select 1 from public.fiscal_periods x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))' || chr(10) ||
  '    when ''fiscal_year'' then');
 if v_new is distinct from v_def then execute v_new; end if;

 select pg_get_functiondef('public.oday_validate_activity_references_trigger()'::regprocedure) into v_def;
 v_new:=replace(v_def,
  ' when ''sales_invoices'' then',
  ' when ''journal_entries'' then' || chr(10) ||
  '  if not public.oday_activity_reference_valid(o,''fiscal_period'',(v->>''fiscal_period_id'')::uuid) then raise exception ''Journal entry fiscal period must belong to the selected activity''; end if;' || chr(10) ||
  ' when ''sales_invoices'' then');
 if v_new is distinct from v_def then execute v_new; end if;
end;
$block$;

drop trigger if exists activity_document_scope_guard on public.sales_invoices;
drop trigger if exists activity_document_scope_guard on public.purchase_bills;
drop trigger if exists activity_document_scope_guard on public.sales_returns;
drop trigger if exists activity_document_scope_guard on public.purchase_returns;
drop trigger if exists activity_document_scope_guard on public.expenses;
drop trigger if exists activity_document_scope_guard on public.cash_transactions;
drop trigger if exists activity_document_scope_guard on public.journal_entries;
drop trigger if exists activity_document_scope_guard on public.inventory_adjustments;
drop trigger if exists activity_document_scope_guard on public.inventory_transfers;
drop trigger if exists activity_document_scope_guard on public.opening_balance_batches;
drop trigger if exists activity_document_scope_guard on public.production_orders;
drop trigger if exists activity_document_scope_guard on public.payroll_runs;

drop trigger if exists journal_entries_activity_reference_guard on public.journal_entries;
create trigger journal_entries_activity_reference_guard before insert or update on public.journal_entries
for each row execute function public.oday_validate_activity_references_trigger();
