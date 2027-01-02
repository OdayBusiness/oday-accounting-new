-- Enforce activity isolation at the database policy layer.
-- Restrictive policies are ANDed with existing permissive role policies,
-- so older organization-wide policies cannot bypass activity scoping.

do $$
declare t text;
begin
  foreach t in array array[
    'cash_accounts','cash_transactions','expenses','employees','inventory_adjustments',
    'inventory_movements','inventory_transfers','journal_entries','opening_balance_batches',
    'payroll_runs','production_orders','purchase_bills','purchase_returns',
    'sales_invoices','sales_returns','warehouses'
  ] loop
    if to_regclass('public.'||t) is not null then
      execute format('drop policy if exists %I on public.%I',t||'_selected_activity_enforced',t);
      execute format(
        'create policy %I on public.%I as restrictive for all to authenticated using (public.oday_branch_matches_current_activity(organization_id,branch_id)) with check (public.oday_branch_matches_current_activity(organization_id,branch_id))',
        t||'_selected_activity_enforced',t
      );
    end if;
  end loop;
  foreach t in array array[
    'chart_of_accounts','fiscal_periods','organization_settings','parties','products','tax_codes'
  ] loop
    if to_regclass('public.'||t) is not null then
      execute format('drop policy if exists %I on public.%I',t||'_selected_activity_enforced',t);
      execute format(
        'create policy %I on public.%I as restrictive for all to authenticated using (public.oday_is_platform_admin() or activity_type_id=public.oday_current_activity_id(organization_id)) with check (public.oday_is_platform_admin() or activity_type_id=public.oday_current_activity_id(organization_id))',
        t||'_selected_activity_enforced',t
      );
    end if;
  end loop;
end $$;

drop policy if exists journal_lines_selected_activity_enforced on public.journal_lines;
create policy journal_lines_selected_activity_enforced
on public.journal_lines as restrictive for all to authenticated
using (
 public.oday_is_platform_admin() or exists (
  select 1 from public.journal_entries je
  where je.id=journal_lines.journal_entry_id
   and je.organization_id=journal_lines.organization_id
   and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
 )
)
with check (
 public.oday_is_platform_admin() or exists (
  select 1 from public.journal_entries je
  where je.id=journal_lines.journal_entry_id
   and je.organization_id=journal_lines.organization_id
   and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
 )
);

do $$
declare t text;
begin
 foreach t in array array['sales_invoice_lines','purchase_bill_lines','sales_return_lines','purchase_return_lines'] loop
  execute format('drop policy if exists %I on public.%I',t||'_selected_activity_enforced',t);
  execute format(
   'create policy %I on public.%I as restrictive for all to authenticated using (public.oday_is_platform_admin() or exists (select 1 from public.%I h where h.id=%I.%I and h.organization_id=%I.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id))) with check (public.oday_is_platform_admin() or exists (select 1 from public.%I h where h.id=%I.%I and h.organization_id=%I.organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id)))',
   t||'_selected_activity_enforced',t,
   case t when 'sales_invoice_lines' then 'sales_invoices' when 'purchase_bill_lines' then 'purchase_bills' when 'sales_return_lines' then 'sales_returns' else 'purchase_returns' end,
   t,case t when 'sales_invoice_lines' then 'invoice_id' when 'purchase_bill_lines' then 'bill_id' when 'sales_return_lines' then 'sales_return_id' else 'purchase_return_id' end,t,
   case t when 'sales_invoice_lines' then 'sales_invoices' when 'purchase_bill_lines' then 'purchase_bills' when 'sales_return_lines' then 'sales_returns' else 'purchase_returns' end,
   t,case t when 'sales_invoice_lines' then 'invoice_id' when 'purchase_bill_lines' then 'bill_id' when 'sales_return_lines' then 'sales_return_id' else 'purchase_return_id' end,t
  );
 end loop;
end $$;

drop policy if exists product_boms_selected_activity_enforced on public.product_boms;
create policy product_boms_selected_activity_enforced on public.product_boms
as restrictive for all to authenticated
using (
 public.oday_is_platform_admin() or exists(
  select 1 from public.products p where p.id=product_boms.finished_product_id
   and p.organization_id=product_boms.organization_id
   and p.activity_type_id=public.oday_current_activity_id(product_boms.organization_id)
 )
)
with check (
 public.oday_is_platform_admin() or exists(
  select 1 from public.products p where p.id=product_boms.finished_product_id
   and p.organization_id=product_boms.organization_id
   and p.activity_type_id=public.oday_current_activity_id(product_boms.organization_id)
 )
);

drop policy if exists product_bom_lines_selected_activity_enforced on public.product_bom_lines;
create policy product_bom_lines_selected_activity_enforced on public.product_bom_lines
as restrictive for all to authenticated
using (
 public.oday_is_platform_admin() or exists(
  select 1 from public.product_boms b join public.products p
   on p.id=b.finished_product_id and p.organization_id=b.organization_id
  where b.id=product_bom_lines.bom_id and b.organization_id=product_bom_lines.organization_id
   and p.activity_type_id=public.oday_current_activity_id(product_bom_lines.organization_id)
 )
)
with check (
 public.oday_is_platform_admin() or exists(
  select 1 from public.product_boms b join public.products p
   on p.id=b.finished_product_id and p.organization_id=b.organization_id
  where b.id=product_bom_lines.bom_id and b.organization_id=product_bom_lines.organization_id
   and p.activity_type_id=public.oday_current_activity_id(product_bom_lines.organization_id)
 )
);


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


-- Validate document-line references against the currently selected activity.
create or replace function public.oday_document_line_matches_current_activity(
 p_organization_id uuid,p_document_kind text,p_document_id uuid,
 p_product_id uuid,p_warehouse_id uuid,p_tax_code_id uuid
) returns boolean
language sql stable security definer set search_path=''
as $function$
 select auth.uid() is not null and (
  public.oday_is_platform_admin() or (
   case p_document_kind
    when 'sales_invoice' then exists(select 1 from public.sales_invoices h where h.id=p_document_id and h.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id))
    when 'purchase_bill' then exists(select 1 from public.purchase_bills h where h.id=p_document_id and h.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id))
    when 'sales_return' then exists(select 1 from public.sales_returns h where h.id=p_document_id and h.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id))
    when 'purchase_return' then exists(select 1 from public.purchase_returns h where h.id=p_document_id and h.organization_id=p_organization_id and public.oday_branch_matches_current_activity(h.organization_id,h.branch_id))
    else false
   end
   and (p_product_id is null or exists(select 1 from public.products p where p.id=p_product_id and p.organization_id=p_organization_id and p.activity_type_id=public.oday_current_activity_id(p_organization_id)))
   and (p_warehouse_id is null or exists(select 1 from public.warehouses w where w.id=p_warehouse_id and w.organization_id=p_organization_id and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id)))
   and (p_tax_code_id is null or exists(select 1 from public.tax_codes tc where tc.id=p_tax_code_id and tc.organization_id=p_organization_id and tc.activity_type_id=public.oday_current_activity_id(p_organization_id)))
  )
 );
$function$;
revoke all on function public.oday_document_line_matches_current_activity(uuid,text,uuid,uuid,uuid,uuid) from public,anon;
grant execute on function public.oday_document_line_matches_current_activity(uuid,text,uuid,uuid,uuid,uuid) to authenticated;

drop policy if exists sales_invoice_lines_selected_activity_enforced on public.sales_invoice_lines;
create policy sales_invoice_lines_selected_activity_enforced on public.sales_invoice_lines as restrictive for all to authenticated
using (public.oday_document_line_matches_current_activity(organization_id,'sales_invoice',invoice_id,product_id,warehouse_id,tax_code_id))
with check (public.oday_document_line_matches_current_activity(organization_id,'sales_invoice',invoice_id,product_id,warehouse_id,tax_code_id));

drop policy if exists purchase_bill_lines_selected_activity_enforced on public.purchase_bill_lines;
create policy purchase_bill_lines_selected_activity_enforced on public.purchase_bill_lines as restrictive for all to authenticated
using (public.oday_document_line_matches_current_activity(organization_id,'purchase_bill',bill_id,product_id,warehouse_id,tax_code_id))
with check (public.oday_document_line_matches_current_activity(organization_id,'purchase_bill',bill_id,product_id,warehouse_id,tax_code_id));

drop policy if exists sales_return_lines_selected_activity_enforced on public.sales_return_lines;
create policy sales_return_lines_selected_activity_enforced on public.sales_return_lines as restrictive for all to authenticated
using (public.oday_document_line_matches_current_activity(organization_id,'sales_return',sales_return_id,product_id,warehouse_id,tax_code_id))
with check (public.oday_document_line_matches_current_activity(organization_id,'sales_return',sales_return_id,product_id,warehouse_id,tax_code_id));

drop policy if exists purchase_return_lines_selected_activity_enforced on public.purchase_return_lines;
create policy purchase_return_lines_selected_activity_enforced on public.purchase_return_lines as restrictive for all to authenticated
using (public.oday_document_line_matches_current_activity(organization_id,'purchase_return',purchase_return_id,product_id,warehouse_id,tax_code_id))
with check (public.oday_document_line_matches_current_activity(organization_id,'purchase_return',purchase_return_id,product_id,warehouse_id,tax_code_id));

drop policy if exists product_bom_lines_selected_activity_enforced on public.product_bom_lines;
create policy product_bom_lines_selected_activity_enforced on public.product_bom_lines as restrictive for all to authenticated
using (
 public.oday_is_platform_admin() or (
  exists(select 1 from public.product_boms b join public.products p on p.id=b.finished_product_id and p.organization_id=b.organization_id
   where b.id=product_bom_lines.bom_id and b.organization_id=product_bom_lines.organization_id
    and p.activity_type_id=public.oday_current_activity_id(product_bom_lines.organization_id))
  and exists(select 1 from public.products m where m.id=product_bom_lines.material_product_id and m.organization_id=product_bom_lines.organization_id
    and m.activity_type_id=public.oday_current_activity_id(product_bom_lines.organization_id))
  and exists(select 1 from public.warehouses w where w.id=product_bom_lines.warehouse_id and w.organization_id=product_bom_lines.organization_id
    and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id))
 )
)
with check (
 public.oday_is_platform_admin() or (
  exists(select 1 from public.product_boms b join public.products p on p.id=b.finished_product_id and p.organization_id=b.organization_id
   where b.id=product_bom_lines.bom_id and b.organization_id=product_bom_lines.organization_id
    and p.activity_type_id=public.oday_current_activity_id(product_bom_lines.organization_id))
  and exists(select 1 from public.products m where m.id=product_bom_lines.material_product_id and m.organization_id=product_bom_lines.organization_id
    and m.activity_type_id=public.oday_current_activity_id(product_bom_lines.organization_id))
  and exists(select 1 from public.warehouses w where w.id=product_bom_lines.warehouse_id and w.organization_id=product_bom_lines.organization_id
    and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id))
 )
);
