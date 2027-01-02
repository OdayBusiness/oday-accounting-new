-- Copy the source activity's existing exchange-rate history into a newly provisioned activity.
do $block$
declare v_def text; v_new text;
begin
 select pg_get_functiondef('public.oday_clone_activity_accounting_setup(uuid,uuid,uuid)'::regprocedure) into v_def;
 v_new:=replace(v_def,
  ' select b.id into v_branch_id from public.branches b',
  ' insert into public.organization_currency_rates(organization_id,activity_type_id,currency_code,rate_date,rate_to_base,rate_source,created_by,created_at)' || chr(10) ||
  ' select organization_id,p_target_activity_id,currency_code,rate_date,rate_to_base,rate_source,created_by,now()' || chr(10) ||
  ' from public.organization_currency_rates where organization_id=p_organization_id and activity_type_id=p_source_activity_id' || chr(10) ||
  ' on conflict(organization_id,activity_type_id,currency_code,rate_date) do nothing;' || chr(10) ||
  ' select b.id into v_branch_id from public.branches b');
 if v_new is distinct from v_def then execute v_new; end if;
end;
$block$;
