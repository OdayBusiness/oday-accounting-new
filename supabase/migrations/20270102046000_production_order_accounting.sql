
create or replace function public.oday_next_document_number(
  p_organization_id uuid,
  p_document_type text,
  p_branch_id uuid default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $function$
declare v_number bigint;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.oday_has_org_role(p_organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if p_document_type not in ('journal','sales_invoice','purchase_bill','expense','receipt','payment',
    'sales_return','purchase_return','inventory_adjustment','inventory_transfer','production_order') then
    raise exception 'Unsupported document type';
  end if;
  if p_branch_id is not null and not exists (
    select 1 from public.branches b where b.id=p_branch_id and b.organization_id=p_organization_id and b.is_active
  ) then raise exception 'Branch does not belong to this organization or is inactive'; end if;
  insert into public.document_sequences(organization_id,branch_id,document_type,next_value)
  values(p_organization_id,p_branch_id,p_document_type,2)
  on conflict (organization_id,(coalesce(branch_id,'00000000-0000-0000-0000-000000000000'::uuid)),document_type)
  do update set next_value=public.document_sequences.next_value+1,updated_at=now()
  returning next_value-1 into v_number;
  return v_number;
end;
$function$;

create table if not exists public.production_orders (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  order_number bigint,
  order_date date not null default current_date,
  finished_product_id uuid not null,
  finished_warehouse_id uuid not null,
  output_quantity numeric(20,6) not null check (output_quantity>0),
  overhead_amount numeric(20,6) not null default 0 check (overhead_amount>=0),
  overhead_account_id uuid,
  total_cost numeric(20,6) not null default 0 check (total_cost>=0),
  status text not null default 'draft' check (status in ('draft','posted')),
  journal_entry_id uuid,
  notes text,
  created_by uuid references auth.users(id) on delete set null,
  posted_by uuid references auth.users(id) on delete set null,
  posted_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,order_number),
  foreign key (organization_id,finished_product_id) references public.products(organization_id,id) on delete restrict,
  foreign key (organization_id,finished_warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  foreign key (organization_id,overhead_account_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict
);

create table if not exists public.production_order_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  production_order_id uuid not null,
  line_number integer not null check (line_number>0),
  material_product_id uuid not null,
  warehouse_id uuid not null,
  quantity numeric(20,6) not null check (quantity>0),
  unit_cost numeric(20,6) not null default 0 check (unit_cost>=0),
  description text,
  foreign key (organization_id,production_order_id) references public.production_orders(organization_id,id) on delete restrict,
  foreign key (organization_id,material_product_id) references public.products(organization_id,id) on delete restrict,
  foreign key (organization_id,warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  unique (organization_id,production_order_id,line_number)
);

create index if not exists production_orders_org_date_idx on public.production_orders(organization_id,order_date,status);

create or replace function public.oday_assign_production_order_number()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.order_number is null then
    new.order_number:=public.oday_next_document_number(new.organization_id,'production_order',new.branch_id);
  end if;
  return new;
end;
$function$;

create trigger production_orders_number before insert on public.production_orders
for each row execute function public.oday_assign_production_order_number();

create or replace function public.oday_guard_production_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare v_status text; v_org uuid; v_parent uuid;
begin
  if tg_table_name='production_orders' then
    if tg_op='DELETE' then
      if old.status='posted' then raise exception 'Posted production orders are immutable'; end if;
      return old;
    end if;
    if tg_op='UPDATE' and old.status='posted' then raise exception 'Posted production orders are immutable'; end if;
    if tg_op='INSERT' and new.status<>'draft' then raise exception 'Production orders must be created as drafts'; end if;
    if new.status='posted' and (new.journal_entry_id is null or not exists (
      select 1 from public.journal_entries j where j.id=new.journal_entry_id
        and j.organization_id=new.organization_id and j.status='posted'
        and j.source_module='production_order' and j.source_id=new.id
    )) then raise exception 'Production order requires its completed accounting entry'; end if;
    return new;
  end if;
  v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
  v_parent:=case when tg_op='DELETE' then old.production_order_id else new.production_order_id end;
  select status into v_status from public.production_orders where organization_id=v_org and id=v_parent;
  if v_status is distinct from 'draft' then raise exception 'Production order lines can only be changed while the order is draft'; end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create trigger production_orders_guard before insert or update or delete on public.production_orders
for each row execute function public.oday_guard_production_order();
create trigger production_order_lines_guard before insert or update or delete on public.production_order_lines
for each row execute function public.oday_guard_production_order();

create or replace function public.oday_post_production_order(p_order_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_order public.production_orders%rowtype;
  v_settings public.organization_settings%rowtype;
  v_finished public.products%rowtype;
  v_period_id uuid;
  v_entry_id uuid;
  v_line record;
  v_qty numeric(20,6);
  v_avg_cost numeric(20,6);
  v_material_cost numeric(20,6):=0;
  v_line_cost numeric(20,6);
  v_finished_account uuid;
  v_material_account uuid;
  v_line_no integer:=1;
  v_count integer:=0;
  v_total numeric(20,6);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_order from public.production_orders where id=p_order_id for update;
  if not found then raise exception 'Production order not found'; end if;
  if not public.oday_has_org_role(v_order.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_order.status<>'draft' then raise exception 'Only draft production orders can be posted'; end if;

  select * into v_finished from public.products
  where id=v_order.finished_product_id and organization_id=v_order.organization_id and is_active;
  if not found or v_finished.product_type<>'manufactured' then raise exception 'Finished product must be an active manufactured product'; end if;
  if not exists (select 1 from public.warehouses where id=v_order.finished_warehouse_id and organization_id=v_order.organization_id and is_active) then
    raise exception 'Finished goods warehouse must be active';
  end if;

  select * into v_settings from public.organization_settings where organization_id=v_order.organization_id;
  if not found then raise exception 'Organization accounting settings are missing'; end if;
  if v_order.overhead_amount>0 and (v_order.overhead_account_id is null or not exists (
    select 1 from public.chart_of_accounts where id=v_order.overhead_account_id
      and organization_id=v_order.organization_id and account_type='expense'
      and is_active and not is_group
  )) then raise exception 'Production overhead requires an active expense account'; end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_order.organization_id and status='open'
    and v_order.order_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for production date'; end if;

  v_finished_account:=coalesce(v_finished.inventory_account_id,
    (select id from public.chart_of_accounts where organization_id=v_order.organization_id and account_code='1300' and is_active and not is_group));
  if v_finished_account is null then raise exception 'Finished product inventory account is not configured'; end if;

  insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by)
  values(v_order.organization_id,v_order.branch_id,v_period_id,v_order.order_date,
    'PROD-'||v_order.order_number::text,'production_order',v_order.id,
    coalesce(v_order.notes,'Production order '||v_order.order_number),v_settings.base_currency,1,'draft',auth.uid())
  returning id into v_entry_id;

  for v_line in
    select l.*,p.product_type,p.inventory_account_id
    from public.production_order_lines l join public.products p
      on p.id=l.material_product_id and p.organization_id=l.organization_id
    where l.organization_id=v_order.organization_id and l.production_order_id=v_order.id
    order by l.line_number
  loop
    v_count:=v_count+1;
    if v_line.material_product_id=v_order.finished_product_id then raise exception 'Finished product cannot be its own raw material'; end if;
    if v_line.product_type not in ('stock','manufactured') then raise exception 'Production materials must be stock or manufactured products'; end if;
    perform pg_advisory_xact_lock(hashtextextended(v_order.organization_id::text||':'||v_line.warehouse_id::text||':'||v_line.material_product_id::text,0));
    select coalesce(sum(quantity_in-quantity_out),0),
      case when sum(quantity_in-quantity_out)>0
        then greatest(sum(quantity_in*unit_cost)-sum(quantity_out*unit_cost),0)/sum(quantity_in-quantity_out)
        else 0 end
    into v_qty,v_avg_cost
    from public.inventory_movements
    where organization_id=v_order.organization_id and warehouse_id=v_line.warehouse_id and product_id=v_line.material_product_id;
    if v_qty<v_line.quantity then raise exception 'Insufficient material stock for product %',v_line.material_product_id; end if;

    v_line_cost:=round(v_line.quantity*v_avg_cost,6);
    v_material_cost:=v_material_cost+v_line_cost;
    v_material_account:=coalesce(v_line.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_order.organization_id and account_code='1300' and is_active and not is_group));

    insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
      quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
    values(v_order.organization_id,v_order.branch_id,v_line.warehouse_id,v_line.material_product_id,
      v_order.order_date::timestamptz,'production_out',0,v_line.quantity,v_avg_cost,
      'production_order',v_order.id,auth.uid());

    update public.production_order_lines set unit_cost=v_avg_cost
    where id=v_line.id and organization_id=v_order.organization_id;

    if v_line_cost>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_order.organization_id,v_entry_id,v_line_no,v_material_account,'Raw materials consumed',0,v_line_cost);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  if v_count=0 then raise exception 'Production order must contain at least one material line'; end if;
  v_total:=round(v_material_cost+v_order.overhead_amount,6);
  if v_total<=0 then raise exception 'Production order total cost must be greater than zero'; end if;

  insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
    quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
  values(v_order.organization_id,v_order.branch_id,v_order.finished_warehouse_id,v_order.finished_product_id,
    v_order.order_date::timestamptz,'production_in',v_order.output_quantity,0,
    round(v_total/v_order.output_quantity,6),'production_order',v_order.id,auth.uid());

  if v_order.overhead_amount>0 then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_order.organization_id,v_entry_id,v_line_no,v_order.overhead_account_id,'Production overhead capitalized',0,v_order.overhead_amount);
    v_line_no:=v_line_no+1;
  end if;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_order.organization_id,v_entry_id,v_line_no,v_finished_account,'Finished goods received',v_total,0);

  perform public.oday_post_journal_entry(v_entry_id);
  update public.production_orders set status='posted',journal_entry_id=v_entry_id,total_cost=v_total,
    posted_by=auth.uid(),posted_at=now() where id=v_order.id;
  return v_entry_id;
end;
$function$;

alter table public.production_orders enable row level security;
alter table public.production_order_lines enable row level security;
create policy production_orders_read on public.production_orders for select to authenticated
using (public.oday_is_org_member(organization_id));
create policy production_orders_manage on public.production_orders for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));
create policy production_order_lines_read on public.production_order_lines for select to authenticated
using (public.oday_is_org_member(organization_id));
create policy production_order_lines_manage on public.production_order_lines for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select,insert,update,delete on public.production_orders,public.production_order_lines to authenticated;
revoke all on function public.oday_assign_production_order_number() from public,anon,authenticated;
revoke all on function public.oday_guard_production_order() from public,anon,authenticated;
revoke all on function public.oday_post_production_order(uuid) from public,anon;
grant execute on function public.oday_post_production_order(uuid) to authenticated;
