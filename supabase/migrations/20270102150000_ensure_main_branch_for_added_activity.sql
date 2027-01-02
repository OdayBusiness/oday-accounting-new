create or replace function public.oday_review_activity_addition_request(
 p_request_id uuid,
 p_decision text,
 p_review_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
 v_req public.organization_activity_addition_requests%rowtype;
 v_activity_name text;
 v_branch_id uuid;
 v_source_activity_id uuid;
begin
 if not public.oday_is_platform_admin() then raise exception 'هذه العملية متاحة لمالك المنصة فقط'; end if;
 if p_decision not in ('approved','rejected') then raise exception 'قرار المراجعة غير صالح'; end if;
 select * into v_req from public.organization_activity_addition_requests where id=p_request_id for update;
 if not found or v_req.status<>'pending' then raise exception 'طلب إضافة النشاط غير موجود أو تمت مراجعته مسبقاً'; end if;

 if p_decision='approved' then
  if exists(select 1 from public.organizations o where o.id=v_req.organization_id and o.activity_type_id=v_req.requested_activity_type_id)
   or exists(select 1 from public.organization_activities oa where oa.organization_id=v_req.organization_id and oa.activity_type_id=v_req.requested_activity_type_id and oa.status='active') then
   raise exception 'هذا النشاط أصبح مفعّلاً للمؤسسة بالفعل';
  end if;
  if not exists(select 1 from public.organizations o where o.id=v_req.organization_id and o.status='active' and public.oday_has_valid_subscription(o.id)) then
   raise exception 'لا يمكن إضافة نشاط لمؤسسة موقوفة أو اشتراكها غير صالح';
  end if;
  select a.name_ar into v_activity_name from public.activity_types a where a.id=v_req.requested_activity_type_id and a.is_active=true;
  if v_activity_name is null then raise exception 'النشاط المطلوب لم يعد متاحاً'; end if;
  select oa.activity_type_id into v_source_activity_id from public.organization_activities oa
   where oa.organization_id=v_req.organization_id and oa.status='active' and oa.is_primary=true limit 1;
  if v_source_activity_id is null then
   select activity_type_id into v_source_activity_id from public.organizations where id=v_req.organization_id;
  end if;

  insert into public.organization_activities(organization_id,activity_type_id,status,is_primary)
  values(v_req.organization_id,v_req.requested_activity_type_id,'active',false)
  on conflict(organization_id,activity_type_id)
  do update set status='active',is_primary=false,activated_at=now();

  select b.id into v_branch_id from public.branches b
   where b.organization_id=v_req.organization_id and b.activity_type_id=v_req.requested_activity_type_id and b.is_active=true
   order by b.is_main desc,b.created_at limit 1;
  if v_branch_id is null then
   update public.branches set is_main=false
    where organization_id=v_req.organization_id and activity_type_id=v_req.requested_activity_type_id and is_main=true;
   insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
   values(v_req.organization_id,v_activity_name,'ACT-'||upper(substr(v_req.requested_activity_type_id::text,1,8)),true,true,v_req.requested_activity_type_id)
   returning id into v_branch_id;
  else
   update public.branches set is_main=(id=v_branch_id)
    where organization_id=v_req.organization_id and activity_type_id=v_req.requested_activity_type_id
     and (is_main=true or id=v_branch_id);
  end if;

  perform public.oday_clone_activity_accounting_setup(v_req.organization_id,v_source_activity_id,v_req.requested_activity_type_id);
 end if;

 update public.organization_activity_addition_requests
 set status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),
  review_notes=nullif(trim(coalesce(p_review_notes,'')),''),updated_at=now()
 where id=p_request_id;
 insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
 values(v_req.organization_id,auth.uid(),'activity_addition_'||p_decision,'organization_activity_addition_request',p_request_id::text,
  jsonb_build_object('requested_activity_type_id',v_req.requested_activity_type_id,'branch_id',v_branch_id,'review_notes',p_review_notes));
 return p_request_id;
end;
$function$;