create table if not exists public.organization_currency_rates (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  currency_code char(3) not null,
  rate_date date not null,
  rate_to_base numeric(20,10) not null check (rate_to_base > 0),
  rate_source text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (organization_id, currency_code, rate_date),
  unique (organization_id, id)
);

alter table public.organization_currency_rates enable row level security;

drop policy if exists organization_currency_rates_org_read on public.organization_currency_rates;
create policy organization_currency_rates_org_read
on public.organization_currency_rates for select to authenticated
using (oday_is_platform_admin() or oday_is_org_member(organization_id));

drop policy if exists organization_currency_rates_finance_write on public.organization_currency_rates;
create policy organization_currency_rates_finance_write
on public.organization_currency_rates for all to authenticated
using (oday_is_platform_admin() or oday_has_org_role(organization_id, array['owner','admin','accountant']))
with check (oday_is_platform_admin() or oday_has_org_role(organization_id, array['owner','admin','accountant']));

grant select, insert, update, delete on public.organization_currency_rates to authenticated;

create index if not exists inventory_movements_valuation_idx
on public.inventory_movements (organization_id, warehouse_id, product_id, movement_date, id);

create or replace view public.inventory_valuation_by_warehouse
with (security_invoker = true)
as
select
  m.organization_id,
  m.branch_id,
  m.warehouse_id,
  w.name as warehouse_name,
  m.product_id,
  p.sku,
  p.name as product_name,
  sum(m.quantity_in - m.quantity_out) as quantity_on_hand,
  case when sum(m.quantity_in) > 0
    then sum(m.quantity_in * m.unit_cost) / sum(m.quantity_in)
    else 0::numeric
  end as weighted_average_cost,
  sum(m.quantity_in - m.quantity_out) *
  case when sum(m.quantity_in) > 0
    then sum(m.quantity_in * m.unit_cost) / sum(m.quantity_in)
    else 0::numeric
  end as estimated_inventory_value,
  case when sum(m.quantity_in - m.quantity_out) < 0 then true else false end as negative_stock_warning
from public.inventory_movements m
join public.warehouses w
  on w.id = m.warehouse_id and w.organization_id = m.organization_id
join public.products p
  on p.id = m.product_id and p.organization_id = m.organization_id
group by m.organization_id, m.branch_id, m.warehouse_id, w.name, m.product_id, p.sku, p.name;

grant select on public.inventory_valuation_by_warehouse to authenticated;

create or replace function public.oday_set_fiscal_period_status(
  p_period_id uuid,
  p_status text
)
returns void
language plpgsql
set search_path = public
as $$
declare
  v_period public.fiscal_periods%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if p_status not in ('open','closed') then
    raise exception 'Invalid fiscal period status';
  end if;

  select * into v_period
  from public.fiscal_periods
  where id = p_period_id
  for update;

  if not found then
    raise exception 'Fiscal period not found';
  end if;

  if not (oday_is_platform_admin() or oday_has_org_role(v_period.organization_id, array['owner','admin','accountant'])) then
    raise exception 'Insufficient permissions to manage fiscal periods';
  end if;

  if p_status = 'closed' then
    if exists (
      select 1
      from public.journal_entries je
      where je.organization_id = v_period.organization_id
        and je.entry_date between v_period.starts_on and v_period.ends_on
        and je.status = 'draft'
    ) then
      raise exception 'Cannot close a fiscal period while draft journal entries exist';
    end if;
  end if;

  update public.fiscal_periods
  set status = p_status
  where id = p_period_id;
end;
$$;

revoke all on function public.oday_set_fiscal_period_status(uuid,text) from public, anon;
grant execute on function public.oday_set_fiscal_period_status(uuid,text) to authenticated;