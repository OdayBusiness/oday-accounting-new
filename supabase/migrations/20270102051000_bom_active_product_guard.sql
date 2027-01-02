
create or replace function public.oday_validate_product_bom()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_product_type text;
begin
  if tg_table_name='product_boms' then
    select product_type into v_product_type from public.products
    where organization_id=new.organization_id and id=new.finished_product_id and is_active;
    if v_product_type is distinct from 'manufactured' then
      raise exception 'A bill of materials must belong to an active manufactured product';
    end if;
  elsif tg_table_name='product_bom_lines' then
    select product_type into v_product_type from public.products
    where organization_id=new.organization_id and id=new.material_product_id and is_active;
    if v_product_type is null or v_product_type not in ('stock','manufactured') then
      raise exception 'BOM materials must be active stock or manufactured products';
    end if;
    if not exists (select 1 from public.warehouses
      where organization_id=new.organization_id and id=new.warehouse_id and is_active) then
      raise exception 'BOM material warehouse must be active';
    end if;
  end if;
  return new;
end;
$function$;
