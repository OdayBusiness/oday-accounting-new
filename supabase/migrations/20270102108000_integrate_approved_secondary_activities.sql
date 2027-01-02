-- Integrate approved secondary activities into the effective organization module set.
-- Keep organizations.activity_type_id as the primary activity for compatibility.

create or replace function public.oday_sync_primary_organization_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if tg_op='INSERT' then
    insert into public.organization_activities(
      organization_id,activity_type_id,status,is_primary
    )
    values(new.id,new.activity_type_id,'active',true)
    on conflict(organization_id,activity_type_id)
    do update set status='active',is_primary=true,activated_at=now();
  elsif new.activity_type_id is distinct from old.activity_type_id then
    update public.organization_activities
    set status='archived',is_primary=false
    where organization_id=new.id and is_primary=true;

    insert into public.organization_activities(
      organization_id,activity_type_id,status,is_primary
    )
    values(new.id,new.activity_type_id,'active',true)
    on conflict(organization_id,activity_type_id)
    do update set status='active',is_primary=true,activated_at=now();
  end if;

  return new;
end;
$function$;

drop trigger if exists organizations_sync_primary_activity on public.organizations;
create trigger organizations_sync_primary_activity
after insert or update of activity_type_id
on public.organizations
for each row
execute function public.oday_sync_primary_organization_activity();

insert into public.organization_activities(
  organization_id,activity_type_id,status,is_primary
)
select o.id,o.activity_type_id,'active',true
from public.organizations o
where o.activity_type_id is not null
on conflict(organization_id,activity_type_id)
do update set status='active',is_primary=true;

create or replace view public.oday_organization_modules
with (security_invoker=true)
as
with enabled_activities as (
  select o.id as organization_id,o.activity_type_id
  from public.organizations o
  where o.status='active'
  union
  select oa.organization_id,oa.activity_type_id
  from public.organization_activities oa
  join public.organizations o on o.id=oa.organization_id
  where o.status='active'
    and oa.status='active'
)
select distinct
  o.id as organization_id,
  o.activity_type_id,
  primary_activity.code as activity_code,
  primary_activity.name_ar as activity_name_ar,
  am.module_code,
  am.is_enabled
from public.organizations o
join public.activity_types primary_activity
  on primary_activity.id=o.activity_type_id
join enabled_activities ea
  on ea.organization_id=o.id
join public.activity_types effective_activity
  on effective_activity.id=ea.activity_type_id
 and effective_activity.is_active=true
join public.activity_modules am
  on am.activity_type_id=effective_activity.id
 and am.is_enabled=true
where o.status='active';

create or replace function public.oday_has_module_access(
  p_organization_id uuid,
  p_module_code text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    coalesce(public.oday_is_platform_admin(),false)
    or exists(
      select 1
      from public.organizations o
      join public.organization_members m
        on m.organization_id=o.id
       and m.user_id=(select auth.uid())
       and m.status='active'
      where o.id=p_organization_id
        and o.status='active'
        and public.oday_has_valid_subscription(o.id)
        and (
          exists(
            select 1
            from public.activity_modules am
            where am.activity_type_id=o.activity_type_id
              and am.module_code=p_module_code
              and am.is_enabled=true
          )
          or exists(
            select 1
            from public.organization_activities oa
            join public.activity_modules am
              on am.activity_type_id=oa.activity_type_id
             and am.module_code=p_module_code
             and am.is_enabled=true
            join public.activity_types a
              on a.id=oa.activity_type_id
             and a.is_active=true
            where oa.organization_id=o.id
              and oa.status='active'
          )
        )
    );
$function$;

revoke all on function public.oday_has_module_access(uuid,text) from public,anon;
grant execute on function public.oday_has_module_access(uuid,text) to authenticated;
