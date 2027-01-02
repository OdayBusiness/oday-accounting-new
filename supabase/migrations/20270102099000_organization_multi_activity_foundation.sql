-- Reproducible foundation for approved secondary organization activities.
-- This migration is idempotent because the production project may already
-- contain the first iteration of this foundation.

create table if not exists public.organization_activities (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  activity_type_id uuid not null references public.activity_types(id),
  status text not null default 'active'
    check (status in ('active','suspended','archived')),
  is_primary boolean not null default false,
  activated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique(organization_id,activity_type_id)
);

create unique index if not exists organization_activities_one_primary_idx
on public.organization_activities(organization_id)
where is_primary and status='active';

create index if not exists organization_activities_org_status_idx
on public.organization_activities(organization_id,status);

alter table public.organization_activities enable row level security;

drop policy if exists organization_activities_read on public.organization_activities;
create policy organization_activities_read
on public.organization_activities
for select
to authenticated
using (
  public.oday_is_platform_admin()
  or public.oday_is_org_member(organization_id)
);

revoke all on public.organization_activities from anon,authenticated;
grant select on public.organization_activities to authenticated;

create table if not exists public.organization_activity_addition_requests (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  requested_activity_type_id uuid not null references public.activity_types(id),
  requested_by uuid not null references auth.users(id),
  reason text not null check (length(trim(reason))>0),
  status text not null default 'pending'
    check (status in ('pending','approved','rejected')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists organization_activity_addition_one_pending_idx
on public.organization_activity_addition_requests(organization_id,requested_activity_type_id)
where status='pending';

create index if not exists organization_activity_addition_status_created_idx
on public.organization_activity_addition_requests(status,created_at desc);

alter table public.organization_activity_addition_requests enable row level security;

drop policy if exists organization_activity_addition_requests_read on public.organization_activity_addition_requests;
create policy organization_activity_addition_requests_read
on public.organization_activity_addition_requests
for select
to authenticated
using (
  public.oday_is_platform_admin()
  or public.oday_has_org_role(organization_id,array['owner']::text[])
);

revoke all on public.organization_activity_addition_requests from anon,authenticated;
grant select on public.organization_activity_addition_requests to authenticated;

create or replace function public.oday_request_activity_addition(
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
  v_request_id uuid;
begin
  if auth.uid() is null then
    raise exception 'يجب تسجيل الدخول أولاً';
  end if;

  if not public.oday_has_org_role(p_organization_id,array['owner']::text[]) then
    raise exception 'طلب إضافة نشاط متاح لمالك المؤسسة فقط';
  end if;

  if length(trim(coalesce(p_reason,'')))=0 then
    raise exception 'يرجى توضيح سبب إضافة النشاط';
  end if;

  if not exists(
    select 1 from public.activity_types a
    where a.id=p_requested_activity_type_id and a.is_active=true
  ) then
    raise exception 'النشاط المطلوب غير متاح حالياً';
  end if;

  if exists(
    select 1 from public.organization_activities oa
    where oa.organization_id=p_organization_id
      and oa.activity_type_id=p_requested_activity_type_id
      and oa.status='active'
  ) then
    raise exception 'هذا النشاط مضاف ومفعل بالفعل للمؤسسة';
  end if;

  insert into public.organization_activity_addition_requests(
    organization_id,requested_activity_type_id,requested_by,reason
  )
  values(
    p_organization_id,p_requested_activity_type_id,auth.uid(),trim(p_reason)
  )
  returning id into v_request_id;

  insert into public.audit_logs(
    organization_id,user_id,action,entity_type,entity_id,details
  )
  values(
    p_organization_id,auth.uid(),'activity_addition_requested',
    'organization_activity_addition_request',v_request_id::text,
    jsonb_build_object('requested_activity_type_id',p_requested_activity_type_id)
  );

  return v_request_id;
end;
$function$;

create or replace function public.oday_review_activity_addition_request(
  p_request_id uuid,
  p_decision text,
  p_review_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_req public.organization_activity_addition_requests%rowtype;
begin
  if not public.oday_is_platform_admin() then
    raise exception 'هذه العملية متاحة لمالك المنصة فقط';
  end if;

  if p_decision not in ('approved','rejected') then
    raise exception 'قرار المراجعة غير صالح';
  end if;

  select * into v_req
  from public.organization_activity_addition_requests
  where id=p_request_id
  for update;

  if not found then
    raise exception 'طلب إضافة النشاط غير موجود';
  end if;

  if v_req.status<>'pending' then
    raise exception 'تمت مراجعة هذا الطلب مسبقاً';
  end if;

  if p_decision='approved' then
    if not exists(
      select 1 from public.activity_types a
      where a.id=v_req.requested_activity_type_id and a.is_active=true
    ) then
      raise exception 'النشاط المطلوب لم يعد متاحاً';
    end if;

    insert into public.organization_activities(
      organization_id,activity_type_id,status,is_primary
    )
    values(
      v_req.organization_id,v_req.requested_activity_type_id,'active',false
    )
    on conflict(organization_id,activity_type_id)
    do update set status='active',is_primary=false,activated_at=now();
  end if;

  update public.organization_activity_addition_requests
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
    v_req.organization_id,auth.uid(),'activity_addition_'||p_decision,
    'organization_activity_addition_request',p_request_id::text,
    jsonb_build_object(
      'requested_activity_type_id',v_req.requested_activity_type_id,
      'review_notes',p_review_notes
    )
  );

  return p_request_id;
end;
$function$;

revoke all on function public.oday_request_activity_addition(uuid,uuid,text) from public,anon;
grant execute on function public.oday_request_activity_addition(uuid,uuid,text) to authenticated;

revoke all on function public.oday_review_activity_addition_request(uuid,text,text) from public,anon;
grant execute on function public.oday_review_activity_addition_request(uuid,text,text) to authenticated;
