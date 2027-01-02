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

  if not found or v_req.status<>'pending' then
    raise exception 'طلب إضافة النشاط غير موجود أو تمت مراجعته مسبقاً';
  end if;

  if p_decision='approved' then
    if not exists(
      select 1 from public.organizations o
      where o.id=v_req.organization_id
        and o.status='active'
        and public.oday_has_valid_subscription(o.id)
    ) then
      raise exception 'لا يمكن إضافة نشاط لمؤسسة موقوفة أو اشتراكها غير صالح';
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
    if not exists(
      select 1 from public.organizations o
      where o.id=v_request.organization_id
        and o.status='active'
        and public.oday_has_valid_subscription(o.id)
    ) then
      raise exception 'Cannot change activity for a suspended organization or invalid subscription';
    end if;

    if not exists(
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

revoke all on function public.oday_review_activity_addition_request(uuid,text,text) from public,anon;
grant execute on function public.oday_review_activity_addition_request(uuid,text,text) to authenticated;

revoke all on function public.oday_review_activity_change_request(uuid,text,text) from public,anon;
grant execute on function public.oday_review_activity_change_request(uuid,text,text) to authenticated;
