do $$
declare v_definition text;
begin
 v_definition:=pg_get_functiondef('public.oday_post_production_order(uuid)'::regprocedure);
 v_definition:=replace(v_definition,
  'if v_order.status<>''draft'' then raise exception ''Only draft production orders can be posted''; end if;',
  'if v_order.status<>''draft'' then raise exception ''Only draft production orders can be posted''; end if;' || chr(10) ||
  '  if not public.oday_branch_matches_current_activity(v_order.organization_id,v_order.branch_id) then raise exception ''Production order belongs to another activity''; end if;');
 v_definition:=replace(v_definition,'where id=v_order.finished_product_id and organization_id=v_order.organization_id and is_active;',
  'where id=v_order.finished_product_id and organization_id=v_order.organization_id and activity_type_id=public.oday_current_activity_id(v_order.organization_id) and is_active;');
 v_definition:=replace(v_definition,'where id=v_order.finished_warehouse_id and organization_id=v_order.organization_id and is_active)',
  'where id=v_order.finished_warehouse_id and organization_id=v_order.organization_id and public.oday_branch_matches_current_activity(organization_id,branch_id) and is_active)');
 v_definition:=replace(v_definition,'and organization_id=v_order.organization_id and account_type=''expense''',
  'and organization_id=v_order.organization_id and activity_type_id=public.oday_current_activity_id(v_order.organization_id) and account_type=''expense''');
 v_definition:=replace(v_definition,'where organization_id=v_order.organization_id and account_code=''1300''',
  'where organization_id=v_order.organization_id and activity_type_id=public.oday_current_activity_id(v_order.organization_id) and account_code=''1300''');
 v_definition:=replace(v_definition,'on p.id=l.material_product_id and p.organization_id=l.organization_id',
  'on p.id=l.material_product_id and p.organization_id=l.organization_id and p.activity_type_id=public.oday_current_activity_id(v_order.organization_id)');
 v_definition:=replace(v_definition,'where id=v_line.warehouse_id and organization_id=v_order.organization_id and is_active)',
  'where id=v_line.warehouse_id and organization_id=v_order.organization_id and public.oday_branch_matches_current_activity(organization_id,branch_id) and is_active)');
 v_definition:=replace(v_definition,'where organization_id=v_order.organization_id and warehouse_id=v_line.warehouse_id and product_id=v_line.material_product_id;',
  'where organization_id=v_order.organization_id and warehouse_id=v_line.warehouse_id and product_id=v_line.material_product_id and public.oday_branch_matches_current_activity(organization_id,branch_id);');
 execute v_definition;
end $$;

create or replace function public.oday_guard_production_order_line_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_branch_id uuid;
begin
 if public.oday_is_platform_admin() then return new; end if;
 select p.branch_id into v_branch_id from public.production_orders p where p.id=new.production_order_id and p.organization_id=new.organization_id;
 if not found or not public.oday_branch_matches_current_activity(new.organization_id,v_branch_id) then raise exception 'Production order line belongs to another activity'; end if;
 if not exists(select 1 from public.products p where p.id=new.material_product_id and p.organization_id=new.organization_id
   and p.activity_type_id=public.oday_current_activity_id(new.organization_id) and p.is_active and p.product_type in ('stock','manufactured')) then
  raise exception 'Production material does not belong to the selected activity';
 end if;
 if not exists(select 1 from public.warehouses w where w.id=new.warehouse_id and w.organization_id=new.organization_id
   and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id) and w.is_active) then
  raise exception 'Production material warehouse belongs to another activity';
 end if;
 return new;
end;
$function$;
drop trigger if exists production_order_lines_activity_guard on public.production_order_lines;
create trigger production_order_lines_activity_guard before insert or update on public.production_order_lines
for each row execute function public.oday_guard_production_order_line_activity();
