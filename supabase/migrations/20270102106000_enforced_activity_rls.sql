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
