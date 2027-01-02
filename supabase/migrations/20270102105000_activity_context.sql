-- Per-user active activity context for multi-activity organizations.
-- This stores the selected workspace without changing the organization's primary activity.
create table if not exists public.organization_activity_contexts (
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  activity_type_id uuid not null references public.activity_types(id) on delete restrict,
  updated_at timestamptz not null default now(),
  primary key (organization_id,user_id),
  constraint organization_activity_contexts_activity_fk
    foreign key (organization_id,activity_type_id)
    references public.organization_activities(organization_id,activity_type_id)
    on delete cascade
);

alter table public.organization_activity_contexts enable row level security;

drop policy if exists organization_activity_contexts_read_self on public.organization_activity_contexts;
create policy organization_activity_contexts_read_self
on public.organization_activity_contexts for select to authenticated
using (user_id = (select auth.uid()) and public.oday_is_org_member(organization_id));

grant select on public.organization_activity_contexts to authenticated;

create or replace function public.oday_set_current_activity(
  p_organization_id uuid,
  p_activity_type_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null then
    raise exception 'يجب تسجيل الدخول أولاً';
  end if;
  if not public.oday_is_org_member(p_organization_id) then
    raise exception 'ليس لديك عضوية نشطة في هذه المؤسسة';
  end if;
  if not exists (
    select 1
    from public.organizations o
    join public.organization_activities oa on oa.organization_id=o.id
    join public.activity_types a on a.id=oa.activity_type_id
    where o.id=p_organization_id
      and o.status='active'
      and oa.activity_type_id=p_activity_type_id
      and oa.status='active'
      and a.is_active=true
      and public.oday_has_valid_subscription(o.id)
  ) then
    raise exception 'النشاط غير مفعّل أو اشتراك المؤسسة غير صالح';
  end if;
  insert into public.organization_activity_contexts(
    organization_id,user_id,activity_type_id,updated_at
  ) values (p_organization_id,auth.uid(),p_activity_type_id,now())
  on conflict (organization_id,user_id)
  do update set activity_type_id=excluded.activity_type_id,updated_at=now();
  return p_activity_type_id;
end;
$function$;

revoke all on function public.oday_set_current_activity(uuid,uuid) from public,anon;
grant execute on function public.oday_set_current_activity(uuid,uuid) to authenticated;

create or replace function public.oday_get_current_activity(p_organization_id uuid)
returns table(activity_type_id uuid, activity_code text, activity_name_ar text, is_primary boolean)
language sql
stable
security definer
set search_path = ''
as $function$
  select a.id,a.code,a.name_ar,oa.is_primary
  from public.organization_activities oa
  join public.activity_types a on a.id=oa.activity_type_id
  where oa.organization_id=p_organization_id
    and oa.status='active'
    and a.is_active=true
    and public.oday_is_org_member(p_organization_id)
    and oa.activity_type_id=coalesce(
      (select c.activity_type_id
       from public.organization_activity_contexts c
       where c.organization_id=p_organization_id and c.user_id=auth.uid()),
      (select o.activity_type_id from public.organizations o where o.id=p_organization_id)
    )
  limit 1;
$function$;

revoke all on function public.oday_get_current_activity(uuid) from public,anon;
grant execute on function public.oday_get_current_activity(uuid) to authenticated;
