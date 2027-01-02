-- Activity-scope BOMs and opening balance child rows, including their referenced master records.
alter table public.product_boms add column if not exists activity_type_id uuid;
update public.product_boms b set activity_type_id=o.activity_type_id from public.organizations o where o.id=b.organization_id and b.activity_type_id is null;
alter table public.product_boms alter column activity_type_id set not null;
alter table public.product_boms add constraint product_boms_org_activity_id_key unique(organization_id,activity_type_id,id);
alter table public.product_boms drop constraint if exists product_boms_organization_id_finished_product_id_fkey;
alter table public.product_boms add constraint product_boms_finished_product_activity_fk foreign key(organization_id,activity_type_id,finished_product_id) references public.products(organization_id,activity_type_id,id) on delete restrict;
drop trigger if exists product_boms_set_activity_scope on public.product_boms;
create trigger product_boms_set_activity_scope before insert or update of organization_id,activity_type_id on public.product_boms for each row execute function public.oday_set_master_activity_scope();
drop policy if exists product_boms_selected_activity_scope on public.product_boms;
create policy product_boms_selected_activity_scope on public.product_boms as restrictive for all to authenticated using(oday_is_platform_admin() or activity_type_id=oday_current_activity_id(organization_id)) with check(oday_is_platform_admin() or activity_type_id=oday_current_activity_id(organization_id));

create or replace function public.oday_validate_activity_child_scope()
returns trigger language plpgsql set search_path=''
as $function$
declare
 j jsonb:=to_jsonb(new); v_org uuid; v_parent_id uuid; v_branch_id uuid; v_activity uuid; v_ref uuid;
 v_parent_table text:=tg_argv[0]; v_parent_column text:=tg_argv[1];
 v_product_column text:=nullif(tg_argv[2],''); v_account_column text:=nullif(tg_argv[3],'');
 v_party_column text:=nullif(tg_argv[4],''); v_warehouse_column text:=nullif(tg_argv[5],'');
 v_employee_column text:=nullif(tg_argv[6],''); v_tax_column text:=nullif(tg_argv[7],'');
 v_cash_column text:=case when tg_nargs>8 then nullif(tg_argv[8],'') else null end;
begin
 v_org:=nullif(j->>'organization_id','')::uuid; v_parent_id:=nullif(j->>v_parent_column,'')::uuid;
 execute format('select p.branch_id from public.%I p where p.id=$1 and p.organization_id=$2',v_parent_table) into v_branch_id using v_parent_id,v_org;
 if v_branch_id is null then raise exception 'المستند الرئيسي غير موجود أو غير مرتبط بفرع'; end if;
 select b.activity_type_id into v_activity from public.branches b where b.id=v_branch_id and b.organization_id=v_org and b.is_active;
 if v_activity is null or v_activity is distinct from public.oday_current_activity_id(v_org) then raise exception 'المستند الرئيسي لا يتبع النشاط الحالي'; end if;
 if v_product_column is not null then v_ref:=nullif(j->>v_product_column,'')::uuid; if v_ref is not null and not exists(select 1 from public.products p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الصنف لا يتبع النشاط الحالي'; end if; end if;
 if v_account_column is not null then v_ref:=nullif(j->>v_account_column,'')::uuid; if v_ref is not null and not exists(select 1 from public.chart_of_accounts a where a.id=v_ref and a.organization_id=v_org and a.activity_type_id=v_activity) then raise exception 'الحساب لا يتبع النشاط الحالي'; end if; end if;
 if v_party_column is not null then v_ref:=nullif(j->>v_party_column,'')::uuid; if v_ref is not null and not exists(select 1 from public.parties p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الطرف لا يتبع النشاط الحالي'; end if; end if;
 if v_warehouse_column is not null then v_ref:=nullif(j->>v_warehouse_column,'')::uuid; if v_ref is not null and not exists(select 1 from public.warehouses w join public.branches b on b.id=w.branch_id where w.id=v_ref and w.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'المستودع لا يتبع النشاط الحالي'; end if; end if;
 if v_employee_column is not null then v_ref:=nullif(j->>v_employee_column,'')::uuid; if v_ref is not null and not exists(select 1 from public.employees e join public.branches b on b.id=e.branch_id where e.id=v_ref and e.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'الموظف لا يتبع النشاط الحالي'; end if; end if;
 if v_tax_column is not null then v_ref:=nullif(j->>v_tax_column,'')::uuid; if v_ref is not null and not exists(select 1 from public.tax_codes t where t.id=v_ref and t.organization_id=v_org and t.activity_type_id=v_activity) then raise exception 'الرمز الضريبي لا يتبع النشاط الحالي'; end if; end if;
 if v_cash_column is not null then v_ref:=nullif(j->>v_cash_column,'')::uuid; if v_ref is not null and not exists(select 1 from public.cash_accounts c join public.branches b on b.id=c.branch_id where c.id=v_ref and c.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'الصندوق أو البنك لا يتبع النشاط الحالي'; end if; end if;
 return new;
end;
$function$;

drop trigger if exists activity_scope_guard on public.opening_balance_lines;
create trigger activity_scope_guard before insert or update on public.opening_balance_lines for each row execute function public.oday_validate_activity_child_scope('opening_balance_batches','batch_id','product_id','account_id','party_id','warehouse_id','','','cash_account_id');

create or replace function public.oday_validate_bom_line_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid;
begin
 select b.activity_type_id into v_activity from public.product_boms b where b.id=new.bom_id and b.organization_id=new.organization_id;
 if v_activity is null or v_activity is distinct from public.oday_current_activity_id(new.organization_id) then raise exception 'قائمة المواد لا تتبع النشاط الحالي'; end if;
 if not exists(select 1 from public.products p where p.id=new.material_product_id and p.organization_id=new.organization_id and p.activity_type_id=v_activity) then raise exception 'مادة التصنيع لا تتبع النشاط الحالي'; end if;
 if new.warehouse_id is not null and not exists(select 1 from public.warehouses w join public.branches br on br.id=w.branch_id where w.id=new.warehouse_id and w.organization_id=new.organization_id and br.activity_type_id=v_activity) then raise exception 'مستودع مادة التصنيع لا يتبع النشاط الحالي'; end if;
 return new;
end;
$function$;
drop trigger if exists product_bom_lines_activity_guard on public.product_bom_lines;
create trigger product_bom_lines_activity_guard before insert or update on public.product_bom_lines for each row execute function public.oday_validate_bom_line_activity();

create or replace function public.oday_validate_activity_document_scope()
returns trigger language plpgsql set search_path=''
as $function$
declare j jsonb:=to_jsonb(new); v_org uuid; v_branch uuid; v_activity uuid; v_ref uuid; v_col text;
begin
 v_org:=nullif(j->>'organization_id','')::uuid; v_branch:=nullif(j->>'branch_id','')::uuid;
 if v_org is null or v_branch is null then raise exception 'يجب ربط المستند بفرع تابع للنشاط الحالي'; end if;
 select b.activity_type_id into v_activity from public.branches b where b.id=v_branch and b.organization_id=v_org and b.is_active=true;
 if v_activity is null or v_activity is distinct from public.oday_current_activity_id(v_org) then raise exception 'الفرع لا يتبع النشاط المحدد حالياً'; end if;
 foreach v_col in array array['party_id','customer_id','supplier_id'] loop v_ref:=nullif(j->>v_col,'')::uuid; if v_ref is not null and not exists(select 1 from public.parties p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الطرف المحدد لا يتبع النشاط الحالي'; end if; end loop;
 foreach v_col in array array['expense_account_id','tax_account_id','counter_account_id','overhead_account_id'] loop v_ref:=nullif(j->>v_col,'')::uuid; if v_ref is not null and not exists(select 1 from public.chart_of_accounts a where a.id=v_ref and a.organization_id=v_org and a.activity_type_id=v_activity) then raise exception 'الحساب المحدد لا يتبع النشاط الحالي'; end if; end loop;
 v_ref:=nullif(j->>'cash_account_id','')::uuid; if v_ref is not null and not exists(select 1 from public.cash_accounts c join public.branches b on b.id=c.branch_id where c.id=v_ref and c.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'الصندوق أو البنك لا يتبع النشاط الحالي'; end if;
 v_ref:=nullif(j->>'fiscal_period_id','')::uuid; if v_ref is not null and not exists(select 1 from public.fiscal_periods p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'الفترة المالية لا تتبع النشاط الحالي'; end if;
 foreach v_col in array array['warehouse_id','source_warehouse_id','destination_warehouse_id','finished_warehouse_id'] loop v_ref:=nullif(j->>v_col,'')::uuid; if v_ref is not null and not exists(select 1 from public.warehouses w join public.branches b on b.id=w.branch_id where w.id=v_ref and w.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'المستودع المحدد لا يتبع النشاط الحالي'; end if; end loop;
 v_ref:=nullif(j->>'finished_product_id','')::uuid; if v_ref is not null and not exists(select 1 from public.products p where p.id=v_ref and p.organization_id=v_org and p.activity_type_id=v_activity) then raise exception 'المنتج التام لا يتبع النشاط الحالي'; end if;
 v_ref:=nullif(j->>'bom_id','')::uuid; if v_ref is not null and not exists(select 1 from public.product_boms b where b.id=v_ref and b.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'قائمة المواد لا تتبع النشاط الحالي'; end if;
 v_ref:=nullif(j->>'original_invoice_id','')::uuid; if v_ref is not null and not exists(select 1 from public.sales_invoices i join public.branches b on b.id=i.branch_id where i.id=v_ref and i.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'الفاتورة الأصلية لا تتبع النشاط الحالي'; end if;
 v_ref:=nullif(j->>'original_bill_id','')::uuid; if v_ref is not null and not exists(select 1 from public.purchase_bills i join public.branches b on b.id=i.branch_id where i.id=v_ref and i.organization_id=v_org and b.activity_type_id=v_activity) then raise exception 'فاتورة الشراء الأصلية لا تتبع النشاط الحالي'; end if;
 return new;
end;
$function$;
