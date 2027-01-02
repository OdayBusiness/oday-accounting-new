create or replace function public.oday_approve_organization(p_organization_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not public.oday_is_platform_admin() then
    raise exception 'Access denied';
  end if;

  if not public.oday_has_valid_subscription(p_organization_id) then
    raise exception 'A valid subscription is required';
  end if;

  update public.organizations
  set status='active',
      approved_at=now(),
      approved_by=auth.uid(),
      suspension_reason=null,
      updated_at=now()
  where id=p_organization_id
    and status='pending';

  if not found then
    raise exception 'Organization not found or not pending';
  end if;

  insert into public.audit_logs(
    organization_id,user_id,action,entity_type,entity_id,details
  )
  values(
    p_organization_id,auth.uid(),'organization_approved',
    'organization',p_organization_id::text,
    jsonb_build_object('approved_at',now())
  );
end;
$function$;

create or replace function public.oday_suspend_organization(
  p_organization_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not public.oday_is_platform_admin() then
    raise exception 'Access denied';
  end if;

  if nullif(trim(coalesce(p_reason,'')),'') is null then
    raise exception 'Suspension reason is required';
  end if;

  update public.organizations
  set status='suspended',
      suspension_reason=trim(p_reason),
      updated_at=now()
  where id=p_organization_id
    and status in ('active','pending');

  if not found then
    raise exception 'Organization not found or cannot be suspended';
  end if;

  insert into public.audit_logs(
    organization_id,user_id,action,entity_type,entity_id,details
  )
  values(
    p_organization_id,auth.uid(),'organization_suspended',
    'organization',p_organization_id::text,
    jsonb_build_object('reason',trim(p_reason))
  );
end;
$function$;

revoke all on function public.oday_approve_organization(uuid) from public,anon;
grant execute on function public.oday_approve_organization(uuid) to authenticated;

revoke all on function public.oday_suspend_organization(uuid,text) from public,anon;
grant execute on function public.oday_suspend_organization(uuid,text) to authenticated;
