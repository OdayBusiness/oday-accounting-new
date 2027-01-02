-- Prevent a pending add request from demoting an activity that has since become primary.
do $block$
declare v_def text; v_new text;
begin
 select pg_get_functiondef('public.oday_review_activity_addition_request(uuid,text,text)'::regprocedure) into v_def;
 v_new:=replace(v_def,
  'if p_decision=''approved'' then' || chr(10) || '  if not exists(select 1 from public.organizations o where o.id=v_req.organization_id',
  'if p_decision=''approved'' then' || chr(10) ||
  '  if exists(select 1 from public.organizations o where o.id=v_req.organization_id and o.activity_type_id=v_req.requested_activity_type_id)' ||
  ' or exists(select 1 from public.organization_activities oa where oa.organization_id=v_req.organization_id and oa.activity_type_id=v_req.requested_activity_type_id and oa.status=''active'') then raise exception ''هذا النشاط أصبح مفعّلاً للمؤسسة بالفعل''; end if;' || chr(10) ||
  '  if not exists(select 1 from public.organizations o where o.id=v_req.organization_id');
 if v_new is distinct from v_def then execute v_new; end if;
end;
$block$;

-- When the primary activity changes, make its branch the organization's main branch.
do $block$
declare v_def text; v_new text;
begin
 select pg_get_functiondef('public.oday_review_activity_change_request(uuid,text,text)'::regprocedure) into v_def;
 v_new:=replace(v_def,'  perform public.oday_clone_activity_accounting_setup(',
  '  update public.branches set is_main=false where organization_id=v_request.organization_id and is_main=true;' || chr(10) ||
  '  update public.branches set is_main=true where id=v_branch_id;' || chr(10) ||
  '  perform public.oday_clone_activity_accounting_setup(');
 if v_new is distinct from v_def then execute v_new; end if;
end;
$block$;
