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
    select 1 from public.organizations o
    where o.id=p_organization_id
      and o.activity_type_id=p_requested_activity_type_id
  ) or exists(
    select 1 from public.organization_activities oa
    where oa.organization_id=p_organization_id
      and oa.activity_type_id=p_requested_activity_type_id
      and oa.status='active'
  ) then
    raise exception 'هذا النشاط معتمد بالفعل للمؤسسة';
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
  v_primary_activity_id uuid;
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

  if not found or v_req.status<>'pending' then
    raise exception 'طلب إضافة النشاط غير موجود أو تمت مراجعته مسبقاً';
  end if;

  if p_decision='approved' then
    select o.activity_type_id into v_primary_activity_id
    from public.organizations o
    where o.id=v_req.organization_id
      and o.status='active'
      and public.oday_has_valid_subscription(o.id)
    for update;

    if not found then
      raise exception 'لا يمكن إضافة نشاط لمؤسسة موقوفة أو اشتراكها غير صالح';
    end if;

    if v_primary_activity_id=v_req.requested_activity_type_id then
      raise exception 'النشاط المطلوب أصبح النشاط الأساسي للمؤسسة بالفعل';
    end if;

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
    do update set
      status='active',
      is_primary=public.organization_activities.is_primary,
      activated_at=now();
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
