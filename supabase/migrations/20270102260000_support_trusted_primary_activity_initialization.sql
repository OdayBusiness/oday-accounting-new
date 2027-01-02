-- Activity-reference checks must support trusted organization bootstrap before membership and subscription are inserted.
create or replace function public.oday_branch_matches_current_activity(p_organization_id uuid,p_branch_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
 select coalesce(public.oday_is_platform_admin(),false)
  or (p_branch_id is not null and exists(
   select 1 from public.branches b where b.id=p_branch_id and b.organization_id=p_organization_id and b.is_active=true
    and b.activity_type_id=coalesce(public.oday_current_activity_id(p_organization_id),
     case when not exists(select 1 from public.organization_members m where m.organization_id=p_organization_id and m.status='active')
      then (select o.activity_type_id from public.organizations o where o.id=p_organization_id) else null end)
  ));
$function$;
revoke all on function public.oday_branch_matches_current_activity(uuid,uuid) from public,anon;
grant execute on function public.oday_branch_matches_current_activity(uuid,uuid) to authenticated;

create or replace function public.oday_activity_reference_valid(p_organization_id uuid,p_reference_kind text,p_reference_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
 select coalesce(public.oday_is_platform_admin(),false)
  or (p_reference_id is null and (
    (public.oday_is_org_member(p_organization_id) and public.oday_has_valid_subscription(p_organization_id) and public.oday_current_activity_id(p_organization_id) is not null)
    or not exists(select 1 from public.organization_members m where m.organization_id=p_organization_id and m.status='active')))
  or (not exists(select 1 from public.organization_members m where m.organization_id=p_organization_id and m.status='active')
    and p_reference_kind='account'
    and exists(select 1 from public.chart_of_accounts x join public.organizations o on o.id=x.organization_id
      where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=o.activity_type_id))
  or (public.oday_is_org_member(p_organization_id) and public.oday_has_valid_subscription(p_organization_id)
   and public.oday_current_activity_id(p_organization_id) is not null
   and case p_reference_kind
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
    else false end);
$function$;
revoke all on function public.oday_activity_reference_valid(uuid,text,uuid) from public,anon;
grant execute on function public.oday_activity_reference_valid(uuid,text,uuid) to authenticated;
