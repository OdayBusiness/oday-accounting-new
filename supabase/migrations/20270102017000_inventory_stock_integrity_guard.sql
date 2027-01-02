alter table public.inventory_movements
  add constraint inventory_movements_nonnegative_quantities
  check (quantity_in >= 0 and quantity_out >= 0 and unit_cost >= 0) not valid;

alter table public.inventory_movements
  add constraint inventory_movements_one_direction_per_row
  check (quantity_in = 0 or quantity_out = 0) not valid;

create or replace function public.oday_guard_negative_inventory()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_allow_negative boolean;
  v_on_hand numeric(20,6);
  v_lock_key bigint;
begin
  if new.quantity_out <= 0 then
    return new;
  end if;

  v_lock_key := hashtextextended(
    new.organization_id::text || ':' || new.warehouse_id::text || ':' || new.product_id::text,
    0
  );
  perform pg_advisory_xact_lock(v_lock_key);

  select coalesce(os.allow_negative_stock,false)
  into v_allow_negative
  from public.organization_settings os
  where os.organization_id = new.organization_id;

  if coalesce(v_allow_negative,false) then
    return new;
  end if;

  select coalesce(sum(im.quantity_in - im.quantity_out),0)
  into v_on_hand
  from public.inventory_movements im
  where im.organization_id = new.organization_id
    and im.warehouse_id = new.warehouse_id
    and im.product_id = new.product_id;

  if new.quantity_out > v_on_hand then
    raise exception 'Insufficient stock: available %, requested %', v_on_hand, new.quantity_out;
  end if;

  return new;
end;
$function$;

drop trigger if exists inventory_movements_prevent_negative_stock on public.inventory_movements;
create trigger inventory_movements_prevent_negative_stock
before insert on public.inventory_movements
for each row execute function public.oday_guard_negative_inventory();