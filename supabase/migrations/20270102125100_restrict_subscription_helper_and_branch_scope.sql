create or replace function public.oday_branch_matches_current_activity(p_organization_id uuid,p_branch_id uuid)
returns boolean
language sql stable security definer set search_path=''
as $function$
 select coalesce(public.oday_is_platform_admin(),false)
  or (
   auth.uid() is not null
   and public.oday_current_activity_id(p_organization_id) is not null
   and p_branch_id is not null
   and exists(
    select 1 from public.branches b
    where b.id=p_branch_id
     and b.organization_id=p_organization_id
     and b.is_active=true
     and b.activity_type_id=public.oday_current_activity_id(p_organization_id)
   )
  );
$function$;
revoke all on function public.oday_has_valid_subscription(uuid) from public,anon,authenticated;