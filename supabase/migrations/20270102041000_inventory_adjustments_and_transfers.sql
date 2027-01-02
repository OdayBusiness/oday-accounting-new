
alter table public.organization_settings
  add column if not exists inventory_adjustment_account_id uuid;

alter table public.organization_settings
  add constraint organization_settings_inventory_adjustment_account_fk
  foreign key (organization_id,inventory_adjustment_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict;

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
declare
  v_number bigint;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.oday_has_org_role(p_organization_id,array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;
  if p_document_type not in ('journal','sales_invoice','purchase_bill','expense','receipt','payment',
    'sales_return','purchase_return','inventory_adjustment','inventory_transfer') then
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

grant execute on function public.oday_next_document_number(uuid,text,uuid) to authenticated;

create table if not exists public.inventory_adjustments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  adjustment_number bigint,
  adjustment_date date not null default current_date,
  warehouse_id uuid not null,
  reason text not null,
  status text not null default 'draft' check (status in ('draft','posted')),
  journal_entry_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  posted_by uuid references auth.users(id) on delete set null,
  posted_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,adjustment_number),
  foreign key (organization_id,warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict
);

create table if not exists public.inventory_adjustment_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  adjustment_id uuid not null,
  line_number integer not null check (line_number>0),
  product_id uuid not null,
  direction text not null check (direction in ('increase','decrease')),
  quantity numeric(20,6) not null check (quantity>0),
  unit_cost numeric(20,6) not null default 0 check (unit_cost>=0),
  description text,
  foreign key (organization_id,adjustment_id) references public.inventory_adjustments(organization_id,id) on delete restrict,
  foreign key (organization_id,product_id) references public.products(organization_id,id) on delete restrict,
  unique (organization_id,adjustment_id,line_number)
);

create table if not exists public.inventory_transfers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  transfer_number bigint,
  transfer_date date not null default current_date,
  source_warehouse_id uuid not null,
  destination_warehouse_id uuid not null,
  description text not null,
  status text not null default 'draft' check (status in ('draft','posted')),
  created_by uuid references auth.users(id) on delete set null,
  posted_by uuid references auth.users(id) on delete set null,
  posted_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,transfer_number),
  foreign key (organization_id,source_warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  foreign key (organization_id,destination_warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  check (source_warehouse_id<>destination_warehouse_id)
);

create table if not exists public.inventory_transfer_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  transfer_id uuid not null,
  line_number integer not null check (line_number>0),
  product_id uuid not null,
  quantity numeric(20,6) not null check (quantity>0),
  unit_cost numeric(20,6) not null default 0 check (unit_cost>=0),
  description text,
  foreign key (organization_id,transfer_id) references public.inventory_transfers(organization_id,id) on delete restrict,
  foreign key (organization_id,product_id) references public.products(organization_id,id) on delete restrict,
  unique (organization_id,transfer_id,line_number)
);

create index if not exists inventory_adjustments_org_date_idx on public.inventory_adjustments(organization_id,adjustment_date,status);
create index if not exists inventory_transfers_org_date_idx on public.inventory_transfers(organization_id,transfer_date,status);

create or replace function public.oday_assign_inventory_document_number()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if tg_table_name='inventory_adjustments' and new.adjustment_number is null then
    new.adjustment_number:=public.oday_next_document_number(new.organization_id,'inventory_adjustment',new.branch_id);
  elsif tg_table_name='inventory_transfers' and new.transfer_number is null then
    new.transfer_number:=public.oday_next_document_number(new.organization_id,'inventory_transfer',new.branch_id);
  end if;
  return new;
end;
$function$;

create trigger inventory_adjustments_number before insert on public.inventory_adjustments
for each row execute function public.oday_assign_inventory_document_number();
create trigger inventory_transfers_number before insert on public.inventory_transfers
for each row execute function public.oday_assign_inventory_document_number();

create or replace function public.oday_guard_inventory_document()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_status text;
  v_org uuid;
  v_parent uuid;
  v_source text;
begin
  if tg_table_name in ('inventory_adjustments','inventory_transfers') then
    if tg_op='DELETE' then
      if old.status='posted' then raise exception 'Posted inventory documents are immutable'; end if;
      return old;
    end if;
    if tg_op='UPDATE' and old.status='posted' then raise exception 'Posted inventory documents are immutable'; end if;
    if tg_op='INSERT' and new.status<>'draft' then raise exception 'Inventory documents must be created as drafts'; end if;
    if new.status='posted' then
      if tg_table_name='inventory_adjustments' then
        v_source:='inventory_adjustment';
        if new.journal_entry_id is null or not exists (
          select 1 from public.journal_entries j where j.id=new.journal_entry_id
            and j.organization_id=new.organization_id and j.status='posted'
            and j.source_module=v_source and j.source_id=new.id
        ) then raise exception 'Inventory adjustment requires its completed accounting entry'; end if;
      else
        if not exists (select 1 from public.inventory_movements m
          where m.organization_id=new.organization_id and m.source_module='inventory_transfer' and m.source_id=new.id
        ) then raise exception 'Inventory transfer requires its posted stock movements'; end if;
      end if;
    end if;
    return new;
  elsif tg_table_name='inventory_adjustment_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.adjustment_id else new.adjustment_id end;
    select status into v_status from public.inventory_adjustments where organization_id=v_org and id=v_parent;
  elsif tg_table_name='inventory_transfer_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.transfer_id else new.transfer_id end;
    select status into v_status from public.inventory_transfers where organization_id=v_org and id=v_parent;
  end if;
  if v_status is distinct from 'draft' then raise exception 'Inventory document lines can only be changed while the document is draft'; end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create trigger inventory_adjustments_guard before insert or update or delete on public.inventory_adjustments
for each row execute function public.oday_guard_inventory_document();
create trigger inventory_transfers_guard before insert or update or delete on public.inventory_transfers
for each row execute function public.oday_guard_inventory_document();
create trigger inventory_adjustment_lines_guard before insert or update or delete on public.inventory_adjustment_lines
for each row execute function public.oday_guard_inventory_document();
create trigger inventory_transfer_lines_guard before insert or update or delete on public.inventory_transfer_lines
for each row execute function public.oday_guard_inventory_document();

create or replace function public.oday_post_inventory_adjustment(p_adjustment_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_adjustment public.inventory_adjustments%rowtype;
  v_settings public.organization_settings%rowtype;
  v_period_id uuid;
  v_entry_id uuid;
  v_line record;
  v_qty numeric(20,6);
  v_avg_cost numeric(20,6);
  v_cost numeric(20,6);
  v_inventory_account uuid;
  v_line_no integer:=1;
  v_count integer:=0;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_adjustment from public.inventory_adjustments where id=p_adjustment_id for update;
  if not found then raise exception 'Inventory adjustment not found'; end if;
  if not public.oday_has_org_role(v_adjustment.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_adjustment.status<>'draft' then raise exception 'Only draft inventory adjustments can be posted'; end if;

  select * into v_settings from public.organization_settings where organization_id=v_adjustment.organization_id;
  if not found or v_settings.inventory_adjustment_account_id is null then
    raise exception 'Configure the inventory adjustment account before posting';
  end if;
  select id into v_period_id from public.fiscal_periods
  where organization_id=v_adjustment.organization_id and status='open'
    and v_adjustment.adjustment_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for inventory adjustment date'; end if;

  insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by)
  values(v_adjustment.organization_id,v_adjustment.branch_id,v_period_id,v_adjustment.adjustment_date,
    'ADJ-'||v_adjustment.adjustment_number::text,'inventory_adjustment',v_adjustment.id,
    v_adjustment.reason,v_settings.base_currency,1,'draft',auth.uid())
  returning id into v_entry_id;

  for v_line in
    select l.*,p.product_type,p.inventory_account_id
    from public.inventory_adjustment_lines l
    join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    where l.organization_id=v_adjustment.organization_id and l.adjustment_id=v_adjustment.id
    order by l.line_number
  loop
    v_count:=v_count+1;
    if v_line.product_type not in ('stock','manufactured') then raise exception 'Only stock or manufactured products can be adjusted'; end if;
    perform pg_advisory_xact_lock(hashtextextended(v_adjustment.organization_id::text||':'||v_adjustment.warehouse_id::text||':'||v_line.product_id::text,0));
    select coalesce(sum(quantity_in-quantity_out),0),
      case when sum(quantity_in-quantity_out)>0
        then greatest(sum(quantity_in*unit_cost)-sum(quantity_out*unit_cost),0)/sum(quantity_in-quantity_out)
        else 0 end
    into v_qty,v_avg_cost
    from public.inventory_movements
    where organization_id=v_adjustment.organization_id and warehouse_id=v_adjustment.warehouse_id and product_id=v_line.product_id;

    v_inventory_account:=coalesce(v_line.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_adjustment.organization_id and account_code='1300' and is_active and not is_group));
    if v_inventory_account is null then raise exception 'Product inventory account is not configured'; end if;

    if v_line.direction='decrease' then
      if v_qty<v_line.quantity then raise exception 'Insufficient stock for adjustment of product %',v_line.product_id; end if;
      v_cost:=round(v_line.quantity*v_avg_cost,6);
      insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
        quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
      values(v_adjustment.organization_id,v_adjustment.branch_id,v_adjustment.warehouse_id,v_line.product_id,
        v_adjustment.adjustment_date::timestamptz,'adjustment',0,v_line.quantity,v_avg_cost,
        'inventory_adjustment',v_adjustment.id,auth.uid());
      if v_cost>0 then
        insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
        values(v_adjustment.organization_id,v_entry_id,v_line_no,v_settings.inventory_adjustment_account_id,'Inventory shortage adjustment',v_cost,0);
        v_line_no:=v_line_no+1;
        insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
        values(v_adjustment.organization_id,v_entry_id,v_line_no,v_inventory_account,'Reduce inventory value',0,v_cost);
        v_line_no:=v_line_no+1;
      end if;
    else
      if v_line.unit_cost<=0 then raise exception 'Inventory increase requires a positive approved unit cost'; end if;
      v_cost:=round(v_line.quantity*v_line.unit_cost,6);
      insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
        quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
      values(v_adjustment.organization_id,v_adjustment.branch_id,v_adjustment.warehouse_id,v_line.product_id,
        v_adjustment.adjustment_date::timestamptz,'adjustment',v_line.quantity,0,v_line.unit_cost,
        'inventory_adjustment',v_adjustment.id,auth.uid());
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_adjustment.organization_id,v_entry_id,v_line_no,v_inventory_account,'Increase inventory value',v_cost,0);
      v_line_no:=v_line_no+1;
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_adjustment.organization_id,v_entry_id,v_line_no,v_settings.inventory_adjustment_account_id,'Inventory surplus adjustment',0,v_cost);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  if v_count=0 then raise exception 'Inventory adjustment must contain at least one line'; end if;
  perform public.oday_post_journal_entry(v_entry_id);
  update public.inventory_adjustments set status='posted',journal_entry_id=v_entry_id,posted_by=auth.uid(),posted_at=now()
  where id=v_adjustment.id;
  return v_entry_id;
end;
$function$;

create or replace function public.oday_post_inventory_transfer(p_transfer_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_transfer public.inventory_transfers%rowtype;
  v_line record;
  v_qty numeric(20,6);
  v_avg_cost numeric(20,6);
  v_count integer:=0;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_transfer from public.inventory_transfers where id=p_transfer_id for update;
  if not found then raise exception 'Inventory transfer not found'; end if;
  if not public.oday_has_org_role(v_transfer.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_transfer.status<>'draft' then raise exception 'Only draft inventory transfers can be posted'; end if;
  if not exists (select 1 from public.warehouses where id=v_transfer.source_warehouse_id and organization_id=v_transfer.organization_id and is_active)
    or not exists (select 1 from public.warehouses where id=v_transfer.destination_warehouse_id and organization_id=v_transfer.organization_id and is_active) then
    raise exception 'Both transfer warehouses must be active in the same organization';
  end if;
  if not exists (select 1 from public.fiscal_periods where organization_id=v_transfer.organization_id and status='open'
    and v_transfer.transfer_date between starts_on and ends_on) then
    raise exception 'No open fiscal period for inventory transfer date';
  end if;

  for v_line in
    select l.*,p.product_type from public.inventory_transfer_lines l
    join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    where l.organization_id=v_transfer.organization_id and l.transfer_id=v_transfer.id
    order by l.line_number
  loop
    v_count:=v_count+1;
    if v_line.product_type not in ('stock','manufactured') then raise exception 'Only stock or manufactured products can be transferred'; end if;
    perform pg_advisory_xact_lock(hashtextextended(v_transfer.organization_id::text||':'||v_transfer.source_warehouse_id::text||':'||v_line.product_id::text,0));
    select coalesce(sum(quantity_in-quantity_out),0),
      case when sum(quantity_in-quantity_out)>0
        then greatest(sum(quantity_in*unit_cost)-sum(quantity_out*unit_cost),0)/sum(quantity_in-quantity_out)
        else 0 end
    into v_qty,v_avg_cost
    from public.inventory_movements
    where organization_id=v_transfer.organization_id and warehouse_id=v_transfer.source_warehouse_id and product_id=v_line.product_id;
    if v_qty<v_line.quantity then raise exception 'Insufficient stock to transfer product %',v_line.product_id; end if;

    insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
      quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
    values(v_transfer.organization_id,v_transfer.branch_id,v_transfer.source_warehouse_id,v_line.product_id,
      v_transfer.transfer_date::timestamptz,'transfer_out',0,v_line.quantity,v_avg_cost,
      'inventory_transfer',v_transfer.id,auth.uid());

    insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
      quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
    values(v_transfer.organization_id,v_transfer.branch_id,v_transfer.destination_warehouse_id,v_line.product_id,
      v_transfer.transfer_date::timestamptz,'transfer_in',v_line.quantity,0,v_avg_cost,
      'inventory_transfer',v_transfer.id,auth.uid());

    update public.inventory_transfer_lines set unit_cost=v_avg_cost
    where id=v_line.id and organization_id=v_transfer.organization_id;
  end loop;

  if v_count=0 then raise exception 'Inventory transfer must contain at least one line'; end if;
  update public.inventory_transfers set status='posted',posted_by=auth.uid(),posted_at=now()
  where id=v_transfer.id;
  return v_count;
end;
$function$;

alter table public.inventory_adjustments enable row level security;
alter table public.inventory_adjustment_lines enable row level security;
alter table public.inventory_transfers enable row level security;
alter table public.inventory_transfer_lines enable row level security;

create policy inventory_adjustments_read on public.inventory_adjustments
for select to authenticated using (public.oday_is_org_member(organization_id));
create policy inventory_adjustments_manage on public.inventory_adjustments
for all to authenticated using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));
create policy inventory_adjustment_lines_read on public.inventory_adjustment_lines
for select to authenticated using (public.oday_is_org_member(organization_id));
create policy inventory_adjustment_lines_manage on public.inventory_adjustment_lines
for all to authenticated using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

create policy inventory_transfers_read on public.inventory_transfers
for select to authenticated using (public.oday_is_org_member(organization_id));
create policy inventory_transfers_manage on public.inventory_transfers
for all to authenticated using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));
create policy inventory_transfer_lines_read on public.inventory_transfer_lines
for select to authenticated using (public.oday_is_org_member(organization_id));
create policy inventory_transfer_lines_manage on public.inventory_transfer_lines
for all to authenticated using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select,insert,update,delete on public.inventory_adjustments,public.inventory_adjustment_lines,
  public.inventory_transfers,public.inventory_transfer_lines to authenticated;

create or replace function public.oday_validate_organization_accounting_settings()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.costing_method<>'weighted_average' then
    raise exception 'Only weighted-average inventory costing is currently supported';
  end if;
  if new.inventory_adjustment_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.inventory_adjustment_account_id and account_type='expense'
      and normal_balance='debit' and is_active and not is_group
  ) then raise exception 'Inventory adjustment account must be an active debit-nature expense account'; end if;
  return new;
end;
$function$;

revoke all on function public.oday_assign_inventory_document_number() from public,anon,authenticated;
revoke all on function public.oday_guard_inventory_document() from public,anon,authenticated;
revoke all on function public.oday_post_inventory_adjustment(uuid) from public,anon;
revoke all on function public.oday_post_inventory_transfer(uuid) from public,anon;
grant execute on function public.oday_post_inventory_adjustment(uuid) to authenticated;
grant execute on function public.oday_post_inventory_transfer(uuid) to authenticated;
