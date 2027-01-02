-- Opening-balance open items must use the settings row for their branch's activity.
do $block$
declare v_def text; v_new text;
begin
 select pg_get_viewdef('public.oday_party_open_items'::regclass,true) into v_def;
 v_new:=replace(v_def,
  'JOIN organization_settings s ON s.organization_id = l.organization_id',
  'JOIN branches activity_branch ON activity_branch.id = b.branch_id AND activity_branch.organization_id = b.organization_id' || chr(10) ||
  '     JOIN organization_settings s ON s.organization_id = l.organization_id AND s.activity_type_id = activity_branch.activity_type_id');
 if v_new is not distinct from v_def then raise exception 'Could not locate activity-unscoped settings join in oday_party_open_items'; end if;
 execute 'create or replace view public.oday_party_open_items with (security_invoker=true) as '||v_new;
end;
$block$;
