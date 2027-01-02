
create or replace function public.oday_guard_inventory_movement_chronology()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_lock_key bigint;
  v_latest_movement timestamptz;
begin
  v_lock_key:=hashtextextended(
    new.organization_id::text||':'||new.warehouse_id::text||':'||new.product_id::text,0
  );
  perform pg_advisory_xact_lock(v_lock_key);

  select max(m.movement_date) into v_latest_movement
  from public.inventory_movements m
  where m.organization_id=new.organization_id
    and m.warehouse_id=new.warehouse_id
    and m.product_id=new.product_id;

  if v_latest_movement is not null and new.movement_date<v_latest_movement then
    raise exception 'Backdated stock movements are blocked to preserve weighted-average costing; post on or after the latest movement date';
  end if;
  return new;
end;
$function$;

create trigger inventory_movements_chronological_guard
before insert on public.inventory_movements
for each row execute function public.oday_guard_inventory_movement_chronology();

create or replace function public.oday_prevent_negative_stock_setting()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.allow_negative_stock then
    raise exception 'Negative stock is disabled while weighted-average costing is enforced';
  end if;
  return new;
end;
$function$;

create trigger organization_settings_no_negative_stock
before insert or update of allow_negative_stock on public.organization_settings
for each row execute function public.oday_prevent_negative_stock_setting();

revoke all on function public.oday_guard_inventory_movement_chronology() from public,anon,authenticated;
revoke all on function public.oday_prevent_negative_stock_setting() from public,anon,authenticated;
