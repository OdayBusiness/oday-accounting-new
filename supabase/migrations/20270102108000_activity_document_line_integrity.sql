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
