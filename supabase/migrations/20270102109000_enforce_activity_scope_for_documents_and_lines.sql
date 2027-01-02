-- Enforce activity consistency across document headers and their dependent lines.
create or replace function public.oday_validate_activity_document_scope()
returns trigger language plpgsql set search_path=''
as $function$
declare j jsonb:=to_jsonb(new); v_org uuid; v_branch uuid; v_activity uuid; v_ref uuid; v_col text;
begin
 v_org:=nullif(j->>'organization_id','')::uuid; v_branch:=nullif(j->>'branch_id','')::uuid;
 if v_org is null or v_branch is null then raise exception 'يجب ربط المستند بفرع تابع للنشاط الحالي'; end if;
 select b.activity_type_id into v_activity from public.branches b where b.id=v_branch and b.organization_id=v_org and b.is_active=true;
 if v_activity is null or v_activity is distinct from public.oday_current_activity_id(v_org) then raise exception 'الفرع لا يتبع النشاط المحدد حالياً'; end if;
 foreach v_col in array array['party_id','customer_id','supplier_id'] loop
  v_ref:=nullif(j->>v_col,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.parties p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الطرف المحدد لا يتبع النشاط الحالي'; end if;
 end loop;
 foreach v_col in array array['expense_account_id','tax_account_id','counter_account_id','overhead_account_id'] loop
  v_ref:=nullif(j->>v_col,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.chart_of_accounts a where a.id=v_ref and a.organization_id=v_org and a.activity_type_id=v_activity) then raise exception 'الحساب المحدد لا يتبع النشاط الحالي'; end if;
 end loop;
 v_ref:=nullif(j->>'cash_account_id','')::uuid;
 if v_ref is not null and not exists(select 1 from public.cash_accounts c join public.branches b on b.id=c.branch_id where c.id=v_ref and c.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'الصندوق أو البنك لا يتبع النشاط الحالي'; end if;
 v_ref:=nullif(j->>'fiscal_period_id','')::uuid;
 if v_ref is not null and not exists(select 1 from public.fiscal_periods p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الفترة المالية لا تتبع النشاط الحالي'; end if;
 foreach v_col in array array['warehouse_id','source_warehouse_id','destination_warehouse_id','finished_warehouse_id'] loop
  v_ref:=nullif(j->>v_col,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.warehouses w join public.branches b on b.id=w.branch_id where w.id=v_ref and w.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'المستودع المحدد لا يتبع النشاط الحالي'; end if;
 end loop;
 v_ref:=nullif(j->>'original_invoice_id','')::uuid;
 if v_ref is not null and not exists(select 1 from public.sales_invoices i join public.branches b on b.id=i.branch_id where i.id=v_ref and i.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'الفاتورة الأصلية لا تتبع النشاط الحالي'; end if;
 v_ref:=nullif(j->>'original_bill_id','')::uuid;
 if v_ref is not null and not exists(select 1 from public.purchase_bills i join public.branches b on b.id=i.branch_id where i.id=v_ref and i.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'فاتورة الشراء الأصلية لا تتبع النشاط الحالي'; end if;
 return new;
end;
$function$;

do $block$
declare t text;
begin
 foreach t in array array['sales_invoices','purchase_bills','sales_returns','purchase_returns','expenses','cash_transactions','journal_entries','inventory_adjustments','inventory_transfers','opening_balance_batches','production_orders','payroll_runs'] loop
  execute format('drop trigger if exists activity_document_scope_guard on public.%I',t);
  execute format('create trigger activity_document_scope_guard before insert or update on public.%I for each row execute function public.oday_validate_activity_document_scope()',t);
 end loop;
end;
$block$;

create or replace function public.oday_validate_activity_child_scope()
returns trigger language plpgsql set search_path=''
as $function$
declare
 j jsonb:=to_jsonb(new); v_org uuid; v_parent_id uuid; v_branch_id uuid; v_activity uuid; v_ref uuid;
 v_parent_table text:=tg_argv[0]; v_parent_column text:=tg_argv[1];
 v_product_column text:=nullif(tg_argv[2],''); v_account_column text:=nullif(tg_argv[3],'');
 v_party_column text:=nullif(tg_argv[4],''); v_warehouse_column text:=nullif(tg_argv[5],'');
 v_employee_column text:=nullif(tg_argv[6],''); v_tax_column text:=nullif(tg_argv[7],'');
begin
 v_org:=nullif(j->>'organization_id','')::uuid; v_parent_id:=nullif(j->>v_parent_column,'')::uuid;
 execute format('select p.branch_id from public.%I p where p.id=$1 and p.organization_id=$2',v_parent_table) into v_branch_id using v_parent_id,v_org;
 if v_branch_id is null then raise exception 'المستند الرئيسي غير موجود أو غير مرتبط بفرع'; end if;
 select b.activity_type_id into v_activity from public.branches b where b.id=v_branch_id and b.organization_id=v_org and b.is_active=true;
 if v_activity is null or v_activity is distinct from public.oday_current_activity_id(v_org) then raise exception 'المستند الرئيسي لا يتبع النشاط الحالي'; end if;
 if v_product_column is not null then
  v_ref:=nullif(j->>v_product_column,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.products p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الصنف لا يتبع النشاط الحالي'; end if;
 end if;
 if v_account_column is not null then
  v_ref:=nullif(j->>v_account_column,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.chart_of_accounts a where a.id=v_ref and a.organization_id=v_org and a.activity_type_id=v_activity) then raise exception 'الحساب لا يتبع النشاط الحالي'; end if;
 end if;
 if v_party_column is not null then
  v_ref:=nullif(j->>v_party_column,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.parties p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الطرف لا يتبع النشاط الحالي'; end if;
 end if;
 if v_warehouse_column is not null then
  v_ref:=nullif(j->>v_warehouse_column,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.warehouses w join public.branches b on b.id=w.branch_id where w.id=v_ref and w.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'المستودع لا يتبع النشاط الحالي'; end if;
 end if;
 if v_employee_column is not null then
  v_ref:=nullif(j->>v_employee_column,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.employees e join public.branches b on b.id=e.branch_id where e.id=v_ref and e.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'الموظف لا يتبع النشاط الحالي'; end if;
 end if;
 if v_tax_column is not null then
  v_ref:=nullif(j->>v_tax_column,'')::uuid;
  if v_ref is not null and not exists(select 1 from public.tax_codes t where t.id=v_ref and t.organization_id=v_org and t.activity_type_id=v_activity) then raise exception 'الرمز الضريبي لا يتبع النشاط الحالي'; end if;
 end if;
 return new;
end;
$function$;

drop trigger if exists activity_scope_guard on public.sales_invoice_lines;
create trigger activity_scope_guard before insert or update on public.sales_invoice_lines for each row execute function public.oday_validate_activity_child_scope('sales_invoices','invoice_id','product_id','','','warehouse_id','','tax_code_id');
drop trigger if exists activity_scope_guard on public.purchase_bill_lines;
create trigger activity_scope_guard before insert or update on public.purchase_bill_lines for each row execute function public.oday_validate_activity_child_scope('purchase_bills','bill_id','product_id','','','warehouse_id','','tax_code_id');
drop trigger if exists activity_scope_guard on public.sales_return_lines;
create trigger activity_scope_guard before insert or update on public.sales_return_lines for each row execute function public.oday_validate_activity_child_scope('sales_returns','sales_return_id','product_id','','','warehouse_id','','tax_code_id');
drop trigger if exists activity_scope_guard on public.purchase_return_lines;
create trigger activity_scope_guard before insert or update on public.purchase_return_lines for each row execute function public.oday_validate_activity_child_scope('purchase_returns','purchase_return_id','product_id','','','warehouse_id','','tax_code_id');
drop trigger if exists activity_scope_guard on public.inventory_adjustment_lines;
create trigger activity_scope_guard before insert or update on public.inventory_adjustment_lines for each row execute function public.oday_validate_activity_child_scope('inventory_adjustments','adjustment_id','product_id','','','','','');
drop trigger if exists activity_scope_guard on public.inventory_transfer_lines;
create trigger activity_scope_guard before insert or update on public.inventory_transfer_lines for each row execute function public.oday_validate_activity_child_scope('inventory_transfers','transfer_id','product_id','','','','','');
drop trigger if exists activity_scope_guard on public.production_order_lines;
create trigger activity_scope_guard before insert or update on public.production_order_lines for each row execute function public.oday_validate_activity_child_scope('production_orders','production_order_id','material_product_id','','','warehouse_id','','');
drop trigger if exists activity_scope_guard on public.journal_lines;
create trigger activity_scope_guard before insert or update on public.journal_lines for each row execute function public.oday_validate_activity_child_scope('journal_entries','journal_entry_id','','account_id','party_id','','','');
drop trigger if exists activity_scope_guard on public.payroll_items;
create trigger activity_scope_guard before insert or update on public.payroll_items for each row execute function public.oday_validate_activity_child_scope('payroll_runs','payroll_run_id','','','','','employee_id','');
drop trigger if exists activity_scope_guard on public.payroll_work_inputs;
create trigger activity_scope_guard before insert or update on public.payroll_work_inputs for each row execute function public.oday_validate_activity_child_scope('payroll_runs','payroll_run_id','','','','','employee_id','');

create or replace function public.oday_validate_cash_account_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid;
begin
 select b.activity_type_id into v_activity from public.branches b where b.id=new.branch_id and b.organization_id=new.organization_id and b.is_active=true;
 if v_activity is null then raise exception 'يجب ربط الصندوق بفرع نشط'; end if;
 if not exists(select 1 from public.chart_of_accounts a where a.id=new.account_id and a.organization_id=new.organization_id and a.activity_type_id=v_activity) then raise exception 'الحساب المرتبط بالصندوق لا يتبع نشاط الفرع'; end if;
 return new;
end;
$function$;
drop trigger if exists cash_accounts_activity_guard on public.cash_accounts;
create trigger cash_accounts_activity_guard before insert or update on public.cash_accounts for each row execute function public.oday_validate_cash_account_activity();
