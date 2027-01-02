
create table if not exists public.product_boms (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  finished_product_id uuid not null,
  name text not null,
  version text,
  is_active boolean not null default true,
  notes text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,finished_product_id,name),
  foreign key (organization_id,finished_product_id) references public.products(organization_id,id) on delete restrict
);

create table if not exists public.product_bom_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  bom_id uuid not null,
  line_number integer not null check (line_number>0),
  material_product_id uuid not null,
  warehouse_id uuid not null,
  quantity_per_unit numeric(20,6) not null check (quantity_per_unit>0),
  description text,
  foreign key (organization_id,bom_id) references public.product_boms(organization_id,id) on delete restrict,
  foreign key (organization_id,material_product_id) references public.products(organization_id,id) on delete restrict,
  foreign key (organization_id,warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  unique (organization_id,bom_id,line_number)
);

alter table public.production_orders
  add column if not exists bom_id uuid;

alter table public.production_orders
  add constraint production_orders_bom_fk
  foreign key (organization_id,bom_id) references public.product_boms(organization_id,id) on delete restrict;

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
    if v_product_type not in ('stock','manufactured') then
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

create trigger product_boms_validate
before insert or update of organization_id,finished_product_id on public.product_boms
for each row execute function public.oday_validate_product_bom();
create trigger product_bom_lines_validate
before insert or update of organization_id,material_product_id,warehouse_id on public.product_bom_lines
for each row execute function public.oday_validate_product_bom();

create or replace function public.oday_apply_bom_to_production_order(
  p_production_order_id uuid,
  p_bom_id uuid
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.production_orders%rowtype;
  v_bom public.product_boms%rowtype;
  v_count integer:=0;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_order from public.production_orders where id=p_production_order_id for update;
  if not found then raise exception 'Production order not found'; end if;
  if not public.oday_has_org_role(v_order.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_order.status<>'draft' then raise exception 'Only draft production orders can receive BOM lines'; end if;

  select * into v_bom from public.product_boms
  where id=p_bom_id and organization_id=v_order.organization_id and is_active;
  if not found then raise exception 'Active bill of materials not found'; end if;
  if v_bom.finished_product_id<>v_order.finished_product_id then
    raise exception 'BOM finished product does not match the production order';
  end if;
  if exists (select 1 from public.production_order_lines
    where organization_id=v_order.organization_id and production_order_id=v_order.id) then
    raise exception 'Production order already contains material lines';
  end if;

  insert into public.production_order_lines(
    organization_id,production_order_id,line_number,material_product_id,warehouse_id,quantity,description
  )
  select organization_id,v_order.id,line_number,material_product_id,warehouse_id,
    round(quantity_per_unit*v_order.output_quantity,6),description
  from public.product_bom_lines
  where organization_id=v_order.organization_id and bom_id=v_bom.id
  order by line_number;

  get diagnostics v_count=row_count;
  if v_count=0 then raise exception 'BOM has no material lines'; end if;

  update public.production_orders set bom_id=v_bom.id where id=v_order.id;
  return v_count;
end;
$function$;

alter table public.product_boms enable row level security;
alter table public.product_bom_lines enable row level security;
create policy product_boms_read on public.product_boms for select to authenticated
using (public.oday_is_org_member(organization_id));
create policy product_boms_manage on public.product_boms for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));
create policy product_bom_lines_read on public.product_bom_lines for select to authenticated
using (public.oday_is_org_member(organization_id));
create policy product_bom_lines_manage on public.product_bom_lines for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select,insert,update,delete on public.product_boms,public.product_bom_lines to authenticated;
revoke all on function public.oday_validate_product_bom() from public,anon,authenticated;
revoke all on function public.oday_apply_bom_to_production_order(uuid,uuid) from public,anon;
grant execute on function public.oday_apply_bom_to_production_order(uuid,uuid) to authenticated;
