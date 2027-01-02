-- Ensure cash account default branch assignment happens before activity/account validation.
create or replace function public.oday_validate_cash_account_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid;
begin
 if new.branch_id is null then
  v_activity:=public.oday_current_activity_id(new.organization_id);
  if v_activity is null then select o.activity_type_id into v_activity from public.organizations o where o.id=new.organization_id; end if;
  select b.id into new.branch_id from public.branches b where b.organization_id=new.organization_id and b.activity_type_id=v_activity and b.is_active order by b.is_main desc,b.created_at limit 1;
 end if;
 select b.activity_type_id into v_activity from public.branches b where b.id=new.branch_id and b.organization_id=new.organization_id and b.is_active=true;
 if v_activity is null then raise exception 'يجب ربط الصندوق بفرع نشط'; end if;
 if not exists(select 1 from public.chart_of_accounts a where a.id=new.account_id and a.organization_id=new.organization_id and a.activity_type_id=v_activity) then
  raise exception 'الحساب المرتبط بالصندوق لا يتبع نشاط الفرع';
 end if;
 return new;
end;
$function$;
