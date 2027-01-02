do $$
declare v_definition text;
begin
 v_definition:=pg_get_functiondef('public.oday_post_inventory_transfer(uuid)'::regprocedure);
 v_definition:=replace(v_definition,
  'if v_transfer.status<>''draft'' then raise exception ''Only draft inventory transfers can be posted''; end if;',
  'if v_transfer.status<>''draft'' then raise exception ''Only draft inventory transfers can be posted''; end if;' || chr(10) ||
  '  if not public.oday_branch_matches_current_activity(v_transfer.organization_id,v_transfer.branch_id) then raise exception ''Inventory transfer belongs to another activity''; end if;');
 v_definition:=replace(v_definition,
  'and organization_id=v_transfer.organization_id and is_active)',
  'and organization_id=v_transfer.organization_id and is_active and public.oday_branch_matches_current_activity(organization_id,branch_id))');
 v_definition:=replace(v_definition,
  'where organization_id=v_transfer.organization_id and status=''open''',
  'where organization_id=v_transfer.organization_id and activity_type_id=public.oday_current_activity_id(v_transfer.organization_id) and status=''open''');
 v_definition:=replace(v_definition,
  'join public.products p on p.id=l.product_id and p.organization_id=l.organization_id',
  'join public.products p on p.id=l.product_id and p.organization_id=l.organization_id and p.activity_type_id=public.oday_current_activity_id(v_transfer.organization_id)');
 execute v_definition;
end $$;

create or replace function public.oday_guard_inventory_transfer_line_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_branch_id uuid;
begin
 if public.oday_is_platform_admin() then return new; end if;
 select t.branch_id into v_branch_id from public.inventory_transfers t
 where t.id=new.transfer_id and t.organization_id=new.organization_id;
 if not found or not public.oday_branch_matches_current_activity(new.organization_id,v_branch_id) then
  raise exception 'Inventory transfer line belongs to another activity';
 end if;
 if not exists(select 1 from public.products p where p.id=new.product_id and p.organization_id=new.organization_id
   and p.activity_type_id=public.oday_current_activity_id(new.organization_id) and p.is_active
   and p.product_type in ('stock','manufactured')) then
  raise exception 'Transfer product does not belong to the selected activity';
 end if;
 return new;
end;
$function$;
drop trigger if exists inventory_transfer_lines_activity_guard on public.inventory_transfer_lines;
create trigger inventory_transfer_lines_activity_guard before insert or update on public.inventory_transfer_lines
for each row execute function public.oday_guard_inventory_transfer_line_activity();
