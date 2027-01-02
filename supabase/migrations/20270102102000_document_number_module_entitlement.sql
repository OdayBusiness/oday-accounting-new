create or replace function public.oday_next_document_number(
  p_organization_id uuid,
  p_document_type text,
  p_branch_id uuid default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_number bigint;
  v_module_code text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if not public.oday_has_org_role(
    p_organization_id,
    array['owner','admin','accountant']::text[]
  ) then
    raise exception 'Access denied';
  end if;

  v_module_code := case p_document_type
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
    else null
  end;

  if v_module_code is null then
    raise exception 'Unsupported document type';
  end if;

  if not public.oday_has_module_access(p_organization_id, v_module_code) then
    raise exception 'Module access denied';
  end if;

  if p_branch_id is not null and not exists (
    select 1
    from public.branches b
    where b.id = p_branch_id
      and b.organization_id = p_organization_id
      and b.is_active
  ) then
    raise exception 'Branch does not belong to this organization or is inactive';
  end if;

  insert into public.document_sequences(
    organization_id, branch_id, document_type, next_value
  )
  values (p_organization_id, p_branch_id, p_document_type, 2)
  on conflict (
    organization_id,
    (coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid)),
    document_type
  )
  do update
    set next_value = public.document_sequences.next_value + 1,
        updated_at = now()
  returning next_value - 1 into v_number;

  return v_number;
end;
$function$;

revoke all on function public.oday_next_document_number(uuid, text, uuid) from public, anon;
grant execute on function public.oday_next_document_number(uuid, text, uuid) to authenticated;
