create or replace function public.oday_activity_reference_valid(p_organization_id uuid,p_reference_kind text,p_reference_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
 select auth.uid() is not null and (
  public.oday_is_platform_admin()
  or (
   public.oday_is_org_member(p_organization_id)
   and public.oday_has_valid_subscription(p_organization_id)
   and public.oday_current_activity_id(p_organization_id) is not null
   and (p_reference_id is null or case p_reference_kind
    when 'account' then exists(select 1 from public.chart_of_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'party' then exists(select 1 from public.parties x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'product' then exists(select 1 from public.products x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'tax_code' then exists(select 1 from public.tax_codes x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'cash_account' then exists(select 1 from public.cash_accounts x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'warehouse' then exists(select 1 from public.warehouses x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'employee' then exists(select 1 from public.employees x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'journal_entry' then exists(select 1 from public.journal_entries x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'sales_invoice' then exists(select 1 from public.sales_invoices x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'purchase_bill' then exists(select 1 from public.purchase_bills x where x.id=p_reference_id and x.organization_id=p_organization_id and public.oday_branch_matches_current_activity(x.organization_id,x.branch_id))
    when 'bom' then exists(select 1 from public.product_boms x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    when 'fiscal_year' then exists(select 1 from public.fiscal_years x where x.id=p_reference_id and x.organization_id=p_organization_id and x.activity_type_id=public.oday_current_activity_id(p_organization_id))
    else false end)
  )
 );
$function$;