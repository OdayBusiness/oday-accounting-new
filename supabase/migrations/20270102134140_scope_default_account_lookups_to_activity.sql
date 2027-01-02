do $$
declare r record; v_definition text;
begin
 for r in
  select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.prokind='f' and p.prosecdef=true
   and pg_get_functiondef(p.oid) ilike '%public.chart_of_accounts%'
   and pg_get_functiondef(p.oid) ilike '%account_code%'
 loop
  v_definition:=pg_get_functiondef(r.oid);
  v_definition:=regexp_replace(v_definition,
   '(where organization_id[[:space:]]*=[[:space:]]*)(v_[a-z_]+)(\.organization_id[[:space:]]+and[[:space:]]+)(account_code[[:space:]]*=)',
   '\1\2\3activity_type_id=public.oday_current_activity_id(\2.organization_id) and \4','g');
  execute v_definition;
 end loop;
end $$;
