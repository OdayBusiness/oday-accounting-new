CREATE OR REPLACE FUNCTION public.oday_ensure_activity_default_branch()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_name text;
 v_code text;
 v_branch_id uuid;
begin
 if new.status<>'active' then return new; end if;

 update public.branches
 set is_main=false
 where organization_id=new.organization_id
  and activity_type_id=new.activity_type_id
  and is_main=true and not is_active;

 select b.id into v_branch_id
 from public.branches b
 where b.organization_id=new.organization_id
  and b.activity_type_id=new.activity_type_id
  and b.is_active=true and b.is_main=true
 order by b.created_at
 limit 1;
 if v_branch_id is not null then return new; end if;

 select b.id into v_branch_id
 from public.branches b
 where b.organization_id=new.organization_id
  and b.activity_type_id=new.activity_type_id
  and b.is_active=true
 order by b.created_at
 limit 1;
 if v_branch_id is not null then
  update public.branches set is_main=false
   where organization_id=new.organization_id and activity_type_id=new.activity_type_id and is_main=true;
  update public.branches set is_main=true where id=v_branch_id;
  return new;
 end if;

 select a.name_ar into v_name from public.activity_types a where a.id=new.activity_type_id;
 v_code:='ACT-'||upper(substr(replace(new.activity_type_id::text,'-',''),1,8))||'-'||upper(substr(md5(clock_timestamp()::text||new.organization_id::text),1,4));
 insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
 values(new.organization_id,coalesce(v_name,'الفرع الرئيسي'),v_code,true,true,new.activity_type_id);
 return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.oday_review_activity_change_request(p_request_id uuid, p_decision text, p_review_notes text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_request public.organization_activity_requests%rowtype;
 v_old_activity_id uuid;
 v_activity_name text;
 v_branch_id uuid;
begin
 if not public.oday_is_platform_admin() then raise exception 'Access denied'; end if;
 if p_decision not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
 select * into v_request from public.organization_activity_requests where id=p_request_id for update;
 if not found or v_request.status<>'pending' then raise exception 'Pending activity change request not found'; end if;

 if p_decision='approved' then
  if not exists(select 1 from public.organizations o where o.id=v_request.organization_id
   and o.status='active' and public.oday_has_valid_subscription(o.id)) then
   raise exception 'Cannot change activity for a suspended organization or invalid subscription';
  end if;
  select a.name_ar into v_activity_name from public.activity_types a
   where a.id=v_request.requested_activity_type_id and a.is_active=true;
  if v_activity_name is null then raise exception 'Requested activity is no longer active'; end if;

  select oa.activity_type_id into v_old_activity_id from public.organization_activities oa
   where oa.organization_id=v_request.organization_id and oa.is_primary=true limit 1;
  if v_old_activity_id is null then
   select activity_type_id into v_old_activity_id from public.organizations where id=v_request.organization_id;
  end if;
  if v_old_activity_id=v_request.requested_activity_type_id then
   raise exception 'Requested activity is already the primary activity';
  end if;

  update public.organization_activities set is_primary=false,status='inactive'
   where organization_id=v_request.organization_id and activity_type_id=v_old_activity_id;
  insert into public.organization_activities(organization_id,activity_type_id,status,is_primary)
   values(v_request.organization_id,v_request.requested_activity_type_id,'active',true)
   on conflict(organization_id,activity_type_id)
   do update set status='active',is_primary=true,activated_at=now();

  update public.organizations set activity_type_id=v_request.requested_activity_type_id,updated_at=now()
   where id=v_request.organization_id and status='active';
  if not found then raise exception 'Organization is not active'; end if;

  select b.id into v_branch_id from public.branches b
   where b.organization_id=v_request.organization_id and b.activity_type_id=v_request.requested_activity_type_id
    and b.is_active=true order by b.is_main desc,b.created_at limit 1;
  if v_branch_id is null then
   insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
   values(v_request.organization_id,v_activity_name,
    'ACT-'||upper(substr(v_request.requested_activity_type_id::text,1,8)),false,true,
    v_request.requested_activity_type_id) returning id into v_branch_id;
  end if;

  update public.branches set is_main=false
   where organization_id=v_request.organization_id
    and activity_type_id=v_request.requested_activity_type_id and is_main=true;
  update public.branches set is_main=true where id=v_branch_id;
  perform public.oday_clone_activity_accounting_setup(
   v_request.organization_id,v_old_activity_id,v_request.requested_activity_type_id
  );

  update public.organization_activity_contexts
   set activity_type_id=v_request.requested_activity_type_id,updated_at=now()
   where organization_id=v_request.organization_id and activity_type_id=v_old_activity_id;
 end if;

 update public.organization_activity_requests set status=p_decision,reviewed_by=auth.uid(),
  reviewed_at=now(),review_notes=nullif(trim(coalesce(p_review_notes,'')),''),updated_at=now()
 where id=p_request_id;
 insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
 values(v_request.organization_id,auth.uid(),
  case when p_decision='approved' then 'activity_change_approved' else 'activity_change_rejected' end,
  'organization_activity_request',p_request_id::text,
  jsonb_build_object('current_activity_type_id',v_request.current_activity_type_id,
   'requested_activity_type_id',v_request.requested_activity_type_id,
   'new_branch_id',v_branch_id,'review_notes',p_review_notes));
end;
$function$
;

create unique index if not exists branches_one_main_per_activity_uidx on public.branches(organization_id,activity_type_id) where is_main=true;