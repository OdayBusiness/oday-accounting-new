do $migration$
declare
  v_definition text;
begin
  v_definition:=pg_get_functiondef(
    'public.oday_review_activity_addition_request(uuid,text,text)'::regprocedure
  );
  if position('public.organization_activities.is_primary' in v_definition)=0 then
    raise exception 'Expected activity conflict expression was not found';
  end if;
  v_definition:=replace(
    v_definition,
    'public.organization_activities.is_primary',
    'organization_activities.is_primary'
  );
  execute v_definition;
end;
$migration$;
