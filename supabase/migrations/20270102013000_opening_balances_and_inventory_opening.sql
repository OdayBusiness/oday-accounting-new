create table if not exists public.opening_balance_batches (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  batch_number bigint,
  effective_date date not null,
  description text not null default 'الأرصدة الافتتاحية',
  status text not null default 'draft' check (status in ('draft','posted','cancelled')),
  journal_entry_id uuid,
  total_debit numeric(20,6) not null default 0 check (total_debit >= 0),
  total_credit numeric(20,6) not null default 0 check (total_credit >= 0),
  created_by uuid references auth.users(id) on delete set null,
  posted_by uuid references auth.users(id) on delete set null,
  posted_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,batch_number),
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict,
  check (status <> 'posted' or (journal_entry_id is not null and posted_at is not null and posted_by is not null))
);

create table if not exists public.opening_balance_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  batch_id uuid not null,
  line_number integer not null check (line_number > 0),
  line_type text not null default 'account' check (line_type in ('account','receivable','payable','cash','inventory')),
  account_id uuid not null,
  party_id uuid,
  cash_account_id uuid,
  product_id uuid,
  warehouse_id uuid,
  description text,
  debit numeric(20,6) not null default 0 check (debit >= 0),
  credit numeric(20,6) not null default 0 check (credit >= 0),
  quantity numeric(20,6) not null default 0 check (quantity >= 0),
  unit_cost numeric(20,6) not null default 0 check (unit_cost >= 0),
  created_at timestamptz not null default now(),
  foreign key (organization_id,batch_id) references public.opening_balance_batches(organization_id,id) on delete restrict,
  foreign key (organization_id,account_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,party_id) references public.parties(organization_id,id) on delete restrict,
  foreign key (organization_id,cash_account_id) references public.cash_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,product_id) references public.products(organization_id,id) on delete restrict,
  foreign key (organization_id,warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  unique (organization_id,batch_id,line_number),
  check ((debit > 0 and credit = 0) or (credit > 0 and debit = 0)),
  check (
    (line_type='account' and party_id is null and cash_account_id is null and product_id is null and warehouse_id is null and quantity=0 and unit_cost=0)
    or (line_type='receivable' and party_id is not null and cash_account_id is null and product_id is null and warehouse_id is null and debit>0 and credit=0 and quantity=0 and unit_cost=0)
    or (line_type='payable' and party_id is not null and cash_account_id is null and product_id is null and warehouse_id is null and credit>0 and debit=0 and quantity=0 and unit_cost=0)
    or (line_type='cash' and cash_account_id is not null and party_id is null and product_id is null and warehouse_id is null and debit>0 and credit=0 and quantity=0 and unit_cost=0)
    or (line_type='inventory' and product_id is not null and warehouse_id is not null and party_id is null and cash_account_id is null and debit>0 and credit=0 and quantity>0 and unit_cost>=0)
  )
);

create or replace function public.oday_guard_opening_balance_line()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_batch_id uuid;
  v_org_id uuid;
  v_status text;
begin
  v_batch_id := case when tg_op='DELETE' then old.batch_id else new.batch_id end;
  v_org_id := case when tg_op='DELETE' then old.organization_id else new.organization_id end;

  if tg_op='UPDATE' and (new.batch_id<>old.batch_id or new.organization_id<>old.organization_id) then
    raise exception 'Opening balance line cannot be moved between batches';
  end if;

  select status into v_status
  from public.opening_balance_batches
  where id=v_batch_id and organization_id=v_org_id
  for update;

  if v_status is distinct from 'draft' then
    raise exception 'Only draft opening balance batches can be changed';
  end if;

  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

drop trigger if exists trg_guard_opening_balance_lines on public.opening_balance_lines;
create trigger trg_guard_opening_balance_lines
before insert or update or delete on public.opening_balance_lines
for each row execute function public.oday_guard_opening_balance_line();

create or replace function public.oday_guard_opening_balance_batch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if tg_op='DELETE' and old.status<>'draft' then
    raise exception 'Only draft opening balance batches can be deleted';
  end if;
  if tg_op='UPDATE' and old.status<>'draft' then
    raise exception 'Posted or cancelled opening balance batches are immutable';
  end if;
  if tg_op='UPDATE' and (new.organization_id<>old.organization_id or new.id<>old.id) then
    raise exception 'Opening balance batch identity cannot be changed';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

drop trigger if exists trg_guard_opening_balance_batches on public.opening_balance_batches;
create trigger trg_guard_opening_balance_batches
before update or delete on public.opening_balance_batches
for each row execute function public.oday_guard_opening_balance_batch();

create or replace function public.oday_post_opening_balance(p_batch_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_batch public.opening_balance_batches%rowtype;
  v_debit numeric(20,6);
  v_credit numeric(20,6);
  v_count integer;
  v_entry_id uuid;
  v_period_id uuid;
  v_currency char(3);
  v_line record;
  v_expected_inventory_account uuid;
  v_party_type text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into v_batch
  from public.opening_balance_batches
  where id=p_batch_id
  for update;

  if not found then raise exception 'Opening balance batch not found'; end if;
  if not public.oday_has_org_role(v_batch.organization_id,array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;
  if v_batch.status<>'draft' then raise exception 'Only draft opening balances can be posted'; end if;

  if v_batch.branch_id is not null and not exists (
    select 1 from public.branches b where b.id=v_batch.branch_id and b.organization_id=v_batch.organization_id
  ) then raise exception 'Branch does not belong to this organization'; end if;

  select count(*),coalesce(sum(debit),0),coalesce(sum(credit),0)
    into v_count,v_debit,v_credit
  from public.opening_balance_lines
  where organization_id=v_batch.organization_id and batch_id=v_batch.id;

  if v_count<2 then raise exception 'Opening balances require at least two lines'; end if;
  if v_debit<=0 or v_debit<>v_credit then raise exception 'Opening balances are not balanced'; end if;

  select currency_code into v_currency from public.organizations where id=v_batch.organization_id;

  select id into v_period_id
  from public.fiscal_periods
  where organization_id=v_batch.organization_id
    and v_batch.effective_date between starts_on and ends_on
    and status='open'
  limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for opening balance date'; end if;

  for v_line in
    select l.*, ca.account_type, ca.is_active, ca.is_group, ca.allow_manual_entries
    from public.opening_balance_lines l
    join public.chart_of_accounts ca
      on ca.organization_id=l.organization_id and ca.id=l.account_id
    where l.organization_id=v_batch.organization_id and l.batch_id=v_batch.id
  loop
    if not v_line.is_active or v_line.is_group or not v_line.allow_manual_entries then
      raise exception 'Opening balance contains a non-postable account';
    end if;

    if v_line.line_type='receivable' then
      select party_type into v_party_type from public.parties
      where id=v_line.party_id and organization_id=v_batch.organization_id and is_active;
      if v_party_type not in ('customer','both') or v_line.account_id is distinct from (
        select receivable_account_id from public.parties where id=v_line.party_id and organization_id=v_batch.organization_id
      ) then raise exception 'Receivable line must use the customer receivable account'; end if;
    elsif v_line.line_type='payable' then
      select party_type into v_party_type from public.parties
      where id=v_line.party_id and organization_id=v_batch.organization_id and is_active;
      if v_party_type not in ('supplier','both') or v_line.account_id is distinct from (
        select payable_account_id from public.parties where id=v_line.party_id and organization_id=v_batch.organization_id
      ) then raise exception 'Payable line must use the supplier payable account'; end if;
    elsif v_line.line_type='cash' then
      if not exists (
        select 1 from public.cash_accounts c
        where c.id=v_line.cash_account_id and c.organization_id=v_batch.organization_id
          and c.account_id=v_line.account_id and c.is_active
      ) then raise exception 'Cash opening line must match an active cash or bank account'; end if;
    elsif v_line.line_type='inventory' then
      select coalesce(p.inventory_account_id,
        (select id from public.chart_of_accounts where organization_id=v_batch.organization_id and account_code='1300'))
      into v_expected_inventory_account
      from public.products p
      where p.id=v_line.product_id and p.organization_id=v_batch.organization_id and p.is_active
        and p.product_type in ('stock','manufactured');
      if v_expected_inventory_account is null or v_line.account_id<>v_expected_inventory_account then
        raise exception 'Inventory line must use the product inventory account';
      end if;
      if round(v_line.quantity*v_line.unit_cost,6)<>v_line.debit then
        raise exception 'Inventory opening value must equal quantity multiplied by unit cost';
      end if;
      if not exists (
        select 1 from public.warehouses w
        where w.id=v_line.warehouse_id and w.organization_id=v_batch.organization_id and w.is_active
      ) then raise exception 'Inventory line requires an active warehouse'; end if;
    elsif v_line.line_type='account' then
      if v_line.party_id is not null or v_line.cash_account_id is not null or v_line.product_id is not null then
        raise exception 'General account line cannot contain a subledger reference';
      end if;
    end if;
  end loop;

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_batch.organization_id,v_batch.branch_id,v_period_id,v_batch.effective_date,
    'OPENING-'||v_batch.id::text,'opening_balance',v_batch.id,
    v_batch.description,coalesce(v_currency,'ILS'),1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(
    organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id
  )
  select organization_id,v_entry_id,line_number,account_id,description,debit,credit,party_id
  from public.opening_balance_lines
  where organization_id=v_batch.organization_id and batch_id=v_batch.id
  order by line_number;

  perform public.oday_post_journal_entry(v_entry_id);

  insert into public.inventory_movements(
    organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
    quantity_in,quantity_out,unit_cost,source_module,source_id,created_by
  )
  select organization_id,v_batch.branch_id,warehouse_id,product_id,
         v_batch.effective_date::timestamptz,'opening',
         quantity,0,unit_cost,'opening_balance',v_batch.id,auth.uid()
  from public.opening_balance_lines
  where organization_id=v_batch.organization_id and batch_id=v_batch.id
    and line_type='inventory';

  update public.opening_balance_batches
  set status='posted',journal_entry_id=v_entry_id,total_debit=v_debit,total_credit=v_credit,
      posted_by=auth.uid(),posted_at=now()
  where id=v_batch.id;

  return v_entry_id;
end;
$function$;

alter table public.opening_balance_batches enable row level security;
alter table public.opening_balance_lines enable row level security;

drop policy if exists opening_balance_batches_read on public.opening_balance_batches;
create policy opening_balance_batches_read on public.opening_balance_batches
for select to authenticated using (public.oday_is_org_member(organization_id));

drop policy if exists opening_balance_batches_manage on public.opening_balance_batches;
create policy opening_balance_batches_manage on public.opening_balance_batches
for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

drop policy if exists opening_balance_lines_read on public.opening_balance_lines;
create policy opening_balance_lines_read on public.opening_balance_lines
for select to authenticated using (public.oday_is_org_member(organization_id));

drop policy if exists opening_balance_lines_manage on public.opening_balance_lines;
create policy opening_balance_lines_manage on public.opening_balance_lines
for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select,insert,update,delete on public.opening_balance_batches,public.opening_balance_lines to authenticated;
revoke all on function public.oday_post_opening_balance(uuid) from public,anon;
grant execute on function public.oday_post_opening_balance(uuid) to authenticated;
revoke all on function public.oday_guard_opening_balance_line() from public,anon,authenticated;
revoke all on function public.oday_guard_opening_balance_batch() from public,anon,authenticated;
