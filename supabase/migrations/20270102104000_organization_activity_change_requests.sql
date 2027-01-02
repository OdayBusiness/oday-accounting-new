create table if not exists public.organization_activity_requests (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  current_activity_type_id uuid not null references public.activity_types(id),
  requested_activity_type_id uuid not null references public.activity_types(id),
  requested_by uuid not null references auth.users(id),
  reason text not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint organization_activity_request_different_activity check (current_activity_type_id <> requested_activity_type_id)
);

create unique index if not exists organization_activity_requests_one_pending
on public.organization_activity_requests(organization_id)
where status='pending';

create index if not exists organization_activity_requests_status_created
on public.organization_activity_requests(status,created_at desc);

alter table public.organization_activity_requests enable row level security;

drop policy if exists organization_activity_requests_read on public.organization_activity_requests;
create policy organization_activity_requests_read
on public.organization_activity_requests
for select
to authenticated
using (
  public.oday_is_platform_admin()
  or public.oday_has_org_role(organization_id,array['owner']::text[])
);

revoke all on public.organization_activity_requests from anon, authenticated;
grant select on public.organization_activity_requests to authenticated;

create or replace function public.oday_request_activity_change(
  p_organization_id uuid,
  p_requested_activity_type_id uuid,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_current_activity_type_id uuid;
  v_request_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if not public.oday_has_org_role(p_organization_id,array['owner']::text[]) then
    raise exception 'Only the organization owner can request an activity change';
  end if;

  if nullif(trim(coalesce(p_reason,'')),'') is null then
    raise exception 'A reason is required';
  end if;

  select o.activity_type_id
    into v_current_activity_type_id
  from public.organizations o
  where o.id=p_organization_id
    and o.status='active'
  for update;

  if not found then
    raise exception 'Active organization not found';
  end if;

  if v_current_activity_type_id=p_requested_activity_type_id then
    raise exception 'The requested activity is already assigned to this organization';
  end if;

  if not exists (
    select 1 from public.activity_types a
    where a.id=p_requested_activity_type_id and a.is_active=true
  ) then
    raise exception 'Requested activity is not active';
  end if;

  insert into public.organization_activity_requests(
    organization_id,current_activity_type_id,requested_activity_type_id,
    requested_by,reason,status
  )
  values(
    p_organization_id,v_current_activity_type_id,p_requested_activity_type_id,
    auth.uid(),trim(p_reason),'pending'
  )
  returning id into v_request_id;

  insert into public.audit_logs(
    organization_id,user_id,action,entity_type,entity_id,details
  )
  values(
    p_organization_id,auth.uid(),'activity_change_requested',
    'organization_activity_request',v_request_id::text,
    jsonb_build_object(
      'current_activity_type_id',v_current_activity_type_id,
      'requested_activity_type_id',p_requested_activity_type_id,
      'reason',trim(p_reason)
    )
  );

  return v_request_id;
end;
$function$;

revoke all on function public.oday_request_activity_change(uuid,uuid,text) from public,anon;
grant execute on function public.oday_request_activity_change(uuid,uuid,text) to authenticated;

create or replace function public.oday_review_activity_change_request(
  p_request_id uuid,
  p_decision text,
  p_review_notes text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_request public.organization_activity_requests%rowtype;
begin
  if not public.oday_is_platform_admin() then
    raise exception 'Access denied';
  end if;

  if p_decision not in ('approved','rejected') then
    raise exception 'Decision must be approved or rejected';
  end if;

  select * into v_request
  from public.organization_activity_requests
  where id=p_request_id
  for update;

  if not found or v_request.status<>'pending' then
    raise exception 'Pending activity change request not found';
  end if;

  if p_decision='approved' then
    if not exists (
      select 1 from public.activity_types a
      where a.id=v_request.requested_activity_type_id and a.is_active=true
    ) then
      raise exception 'Requested activity is no longer active';
    end if;

    update public.organizations
    set activity_type_id=v_request.requested_activity_type_id,
        updated_at=now()
    where id=v_request.organization_id
      and status='active';

    if not found then
      raise exception 'Organization is not active';
    end if;
  end if;

  update public.organization_activity_requests
  set status=p_decision,
      reviewed_by=auth.uid(),
      reviewed_at=now(),
      review_notes=nullif(trim(coalesce(p_review_notes,'')),''),
      updated_at=now()
  where id=p_request_id;

  insert into public.audit_logs(
    organization_id,user_id,action,entity_type,entity_id,details
  )
  values(
    v_request.organization_id,auth.uid(),
    case when p_decision='approved' then 'activity_change_approved' else 'activity_change_rejected' end,
    'organization_activity_request',p_request_id::text,
    jsonb_build_object(
      'current_activity_type_id',v_request.current_activity_type_id,
      'requested_activity_type_id',v_request.requested_activity_type_id,
      'review_notes',p_review_notes
    )
  );
end;
$function$;

revoke all on function public.oday_review_activity_change_request(uuid,text,text) from public,anon;
grant execute on function public.oday_review_activity_change_request(uuid,text,text) to authenticated;
