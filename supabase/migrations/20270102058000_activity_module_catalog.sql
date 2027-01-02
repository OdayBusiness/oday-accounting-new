
create table if not exists public.activity_modules (
  id uuid primary key default gen_random_uuid(),
  activity_type_id uuid not null references public.activity_types(id) on delete cascade,
  module_code text not null,
  is_enabled boolean not null default true,
  created_at timestamptz not null default now(),
  unique (activity_type_id,module_code)
);

insert into public.activity_modules(activity_type_id,module_code)
select a.id,m.module_code
from public.activity_types a
cross join lateral unnest(array[
  'dashboard','customers','suppliers','employees','payroll','cash','expenses',
  'chart_of_accounts','journal_entries','financial_reports','settings'
]) as m(module_code)
where a.is_active
on conflict (activity_type_id,module_code) do nothing;

insert into public.activity_modules(activity_type_id,module_code)
select a.id,m.module_code
from public.activity_types a
cross join lateral unnest(array[
  'products','warehouses','inventory','sales','purchases','sales_returns','purchase_returns',
  'inventory_adjustments','inventory_transfers'
]) as m(module_code)
where a.is_active and a.code in (
  'retail','wholesale','supermarket','shoes','electronics','lighting_electrical',
  'factory','restaurant','clothing','general'
)
on conflict (activity_type_id,module_code) do nothing;

insert into public.activity_modules(activity_type_id,module_code)
select a.id,m.module_code
from public.activity_types a
cross join lateral unnest(array['production','bills_of_materials']) as m(module_code)
where a.is_active and a.code='factory'
on conflict (activity_type_id,module_code) do nothing;

insert into public.activity_modules(activity_type_id,module_code)
select a.id,m.module_code
from public.activity_types a
cross join lateral unnest(array['production','bills_of_materials']) as m(module_code)
where a.is_active and a.code='restaurant'
on conflict (activity_type_id,module_code) do nothing;

create or replace view public.oday_organization_modules
with (security_invoker = true)
as
select o.id as organization_id,o.activity_type_id,a.code as activity_code,a.name_ar as activity_name_ar,
  am.module_code,am.is_enabled
from public.organizations o
join public.activity_types a on a.id=o.activity_type_id
join public.activity_modules am on am.activity_type_id=a.id
where o.status='active' and am.is_enabled;

alter table public.activity_modules enable row level security;
create policy activity_modules_authenticated_read on public.activity_modules
for select to authenticated using (true);

grant select on public.activity_modules,public.oday_organization_modules to authenticated;
