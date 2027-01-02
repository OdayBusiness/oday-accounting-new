-- Use the organization's primary activity as the trusted initialization fallback before membership/subscription context exists.
create or replace function public.oday_validate_branch_organization()
returns trigger language plpgsql set search_path=''
as $function$
declare v_branch_activity uuid; v_selected_activity uuid; v_branch_id uuid;
begin
 if public.oday_is_platform_admin() then return new; end if;
 v_selected_activity:=public.oday_current_activity_id(new.organization_id);
 if v_selected_activity is null then select o.activity_type_id into v_selected_activity from public.organizations o where o.id=new.organization_id; end if;
 if v_selected_activity is null then raise exception 'No active business activity is configured for this organization'; end if;
 if new.branch_id is null then
  select b.id into v_branch_id from public.branches b where b.organization_id=new.organization_id and b.activity_type_id=v_selected_activity and b.is_active=true order by b.is_main desc,b.created_at limit 1;
  if v_branch_id is null then raise exception 'No active branch exists for the selected business activity'; end if;
  new.branch_id:=v_branch_id;
 end if;
 select b.activity_type_id into v_branch_activity from public.branches b where b.id=new.branch_id and b.organization_id=new.organization_id and b.is_active=true;
 if not found then raise exception 'Selected branch does not belong to this organization or is inactive'; end if;
 if v_branch_activity is null then raise exception 'Selected branch is not assigned to a business activity'; end if;
 if v_selected_activity is distinct from v_branch_activity then raise exception 'Selected branch belongs to a different business activity'; end if;
 return new;
end;
$function$;
