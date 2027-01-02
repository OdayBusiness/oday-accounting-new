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
            join public.activity_types a
              on a.id=am.activity_type_id
             and a.is_active=true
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
