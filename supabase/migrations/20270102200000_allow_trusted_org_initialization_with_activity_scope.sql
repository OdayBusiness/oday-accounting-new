-- Allow trusted organization-initialization triggers to use the primary activity before membership/subscription context is established.
create or replace function public.oday_set_master_activity_scope()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid; v_current_activity uuid;
begin
 v_current_activity:=public.oday_current_activity_id(new.organization_id);
 if new.activity_type_id is null then
  v_activity:=v_current_activity;
  if v_activity is null then select o.activity_type_id into v_activity from public.organizations o where o.id=new.organization_id; end if;
  new.activity_type_id:=v_activity;
 end if;
 if new.activity_type_id is null or not exists(select 1 from public.organization_activities oa where oa.organization_id=new.organization_id and oa.activity_type_id=new.activity_type_id and oa.status='active') then raise exception 'السجل مرتبط بنشاط غير مفعّل للمؤسسة'; end if;
 if auth.uid() is not null and not public.oday_is_platform_admin() and v_current_activity is not null and new.activity_type_id is distinct from v_current_activity then
  raise exception 'لا يمكن إنشاء أو تعديل بيانات نشاط آخر من مساحة النشاط الحالية';
 end if;
 return new;
end;
$function$;

create or replace function public.oday_set_default_activity_branch()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid; v_current_activity uuid;
begin
 v_current_activity:=public.oday_current_activity_id(new.organization_id);
 if new.branch_id is null then
  v_activity:=v_current_activity;
  if v_activity is null then select o.activity_type_id into v_activity from public.organizations o where o.id=new.organization_id; end if;
  select b.id into new.branch_id from public.branches b where b.organization_id=new.organization_id and b.activity_type_id=v_activity and b.is_active order by b.is_main desc,b.created_at limit 1;
 end if;
 if new.branch_id is null or not exists(select 1 from public.branches b where b.id=new.branch_id and b.organization_id=new.organization_id and b.is_active and (public.oday_is_platform_admin() or v_current_activity is null or b.activity_type_id=v_current_activity)) then
  raise exception 'يجب ربط السجل بفرع تابع للنشاط الحالي';
 end if;
 return new;
end;
$function$;
