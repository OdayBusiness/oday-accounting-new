create or replace function public.oday_has_document_module_access(
  p_organization_id uuid,
  p_document_type text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select public.oday_has_module_access(
    p_organization_id,
    case p_document_type
      when 'journal' then 'journal_entries'
      when 'sales_invoice' then 'sales'
      when 'purchase_bill' then 'purchases'
      when 'expense' then 'expenses'
      when 'receipt' then 'cash'
      when 'payment' then 'cash'
      when 'sales_return' then 'sales_returns'
      when 'purchase_return' then 'purchase_returns'
      when 'inventory_adjustment' then 'inventory'
      when 'inventory_transfer' then 'inventory'
      when 'production_order' then 'production'
      else '__unsupported__'
    end
  );
$function$;

revoke all on function public.oday_has_document_module_access(uuid,text) from public, anon;
grant execute on function public.oday_has_document_module_access(uuid,text) to authenticated;

drop policy if exists module_entitlement_document_sequences on public.document_sequences;
create policy module_entitlement_document_sequences
on public.document_sequences
as restrictive
for all
to authenticated
using (public.oday_has_document_module_access(organization_id,document_type))
with check (public.oday_has_document_module_access(organization_id,document_type));

drop policy if exists module_entitlement_organization_settings on public.organization_settings;
create policy module_entitlement_organization_settings
on public.organization_settings
as restrictive
for all
to authenticated
using (public.oday_has_module_access(organization_id,'settings'))
with check (public.oday_has_module_access(organization_id,'settings'));
