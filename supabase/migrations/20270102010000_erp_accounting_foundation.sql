
create extension if not exists pgcrypto;

create table if not exists public.organization_settings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null unique references public.organizations(id) on delete restrict,
  base_currency char(3) not null default 'ILS',
  decimal_places smallint not null default 2 check (decimal_places between 0 and 6),
  fiscal_year_start_month smallint not null default 1 check (fiscal_year_start_month between 1 and 12),
  costing_method text not null default 'weighted_average' check (costing_method in ('weighted_average','fifo')),
  allow_negative_stock boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.fiscal_years (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  name text not null,
  starts_on date not null,
  ends_on date not null,
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,name),
  check (ends_on >= starts_on)
);

create table if not exists public.fiscal_periods (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  fiscal_year_id uuid not null,
  name text not null,
  starts_on date not null,
  ends_on date not null,
  status text not null default 'open' check (status in ('open','closed')),
  unique (organization_id,id),
  unique (organization_id,fiscal_year_id,name),
  foreign key (organization_id,fiscal_year_id) references public.fiscal_years(organization_id,id) on delete restrict,
  check (ends_on >= starts_on)
);

create table if not exists public.chart_of_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  parent_id uuid,
  account_code text not null,
  name_ar text not null,
  name_en text,
  account_type text not null check (account_type in ('asset','liability','equity','revenue','expense')),
  normal_balance text not null check (normal_balance in ('debit','credit')),
  is_group boolean not null default false,
  is_system boolean not null default false,
  is_active boolean not null default true,
  allow_manual_entries boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,account_code),
  foreign key (organization_id,parent_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  check (parent_id is null or parent_id <> id),
  check (not is_group or not allow_manual_entries)
);

create table if not exists public.parties (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  party_type text not null check (party_type in ('customer','supplier','both')),
  party_code text,
  name text not null,
  phone text,
  email text,
  tax_number text,
  address text,
  receivable_account_id uuid,
  payable_account_id uuid,
  opening_balance numeric(20,6) not null default 0,
  opening_balance_side text check (opening_balance_side in ('debit','credit')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,party_code),
  foreign key (organization_id,receivable_account_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,payable_account_id) references public.chart_of_accounts(organization_id,id) on delete restrict
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  sku text,
  barcode text,
  name text not null,
  description text,
  unit_name text not null default 'قطعة',
  product_type text not null default 'stock' check (product_type in ('stock','service','manufactured')),
  cost_price numeric(20,6) not null default 0 check (cost_price >= 0),
  sale_price numeric(20,6) not null default 0 check (sale_price >= 0),
  minimum_quantity numeric(20,6) not null default 0 check (minimum_quantity >= 0),
  is_visible_in_pos boolean not null default true,
  is_active boolean not null default true,
  inventory_account_id uuid,
  revenue_account_id uuid,
  cogs_account_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,sku),
  unique (organization_id,barcode),
  foreign key (organization_id,inventory_account_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,revenue_account_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,cogs_account_id) references public.chart_of_accounts(organization_id,id) on delete restrict
);

create table if not exists public.warehouses (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  code text not null,
  name text not null,
  is_default boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,code)
);

create table if not exists public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  fiscal_period_id uuid,
  entry_number bigint,
  entry_date date not null,
  reference text,
  source_module text not null default 'manual',
  source_id uuid,
  description text not null,
  currency_code char(3) not null default 'ILS',
  exchange_rate numeric(20,10) not null default 1 check (exchange_rate > 0),
  total_debit numeric(20,6) not null default 0 check (total_debit >= 0),
  total_credit numeric(20,6) not null default 0 check (total_credit >= 0),
  status text not null default 'draft' check (status in ('draft','posted','reversed')),
  created_by uuid references auth.users(id) on delete set null,
  posted_by uuid references auth.users(id) on delete set null,
  posted_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,entry_number),
  foreign key (organization_id,fiscal_period_id) references public.fiscal_periods(organization_id,id) on delete restrict,
  check (status <> 'posted' or (posted_at is not null and posted_by is not null))
);

create table if not exists public.journal_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  journal_entry_id uuid not null,
  line_number integer not null check (line_number > 0),
  account_id uuid not null,
  description text,
  debit numeric(20,6) not null default 0 check (debit >= 0),
  credit numeric(20,6) not null default 0 check (credit >= 0),
  party_id uuid,
  created_at timestamptz not null default now(),
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict,
  foreign key (organization_id,account_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,party_id) references public.parties(organization_id,id) on delete restrict,
  unique (organization_id,journal_entry_id,line_number),
  check ((debit > 0 and credit = 0) or (credit > 0 and debit = 0))
);

create table if not exists public.inventory_movements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  warehouse_id uuid not null,
  product_id uuid not null,
  movement_date timestamptz not null default now(),
  movement_type text not null check (movement_type in ('opening','purchase','sale','purchase_return','sales_return','transfer_in','transfer_out','adjustment','production_in','production_out')),
  quantity_in numeric(20,6) not null default 0 check (quantity_in >= 0),
  quantity_out numeric(20,6) not null default 0 check (quantity_out >= 0),
  unit_cost numeric(20,6) not null default 0 check (unit_cost >= 0),
  source_module text,
  source_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (organization_id,warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  foreign key (organization_id,product_id) references public.products(organization_id,id) on delete restrict,
  check ((quantity_in > 0 and quantity_out = 0) or (quantity_out > 0 and quantity_in = 0))
);

create table if not exists public.sales_invoices (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  invoice_number bigint,
  invoice_date date not null default current_date,
  customer_id uuid,
  status text not null default 'draft' check (status in ('draft','posted','partially_paid','paid','cancelled')),
  payment_terms text not null default 'cash' check (payment_terms in ('cash','credit')),
  currency_code char(3) not null default 'ILS',
  exchange_rate numeric(20,10) not null default 1 check (exchange_rate > 0),
  subtotal numeric(20,6) not null default 0 check (subtotal >= 0),
  discount_total numeric(20,6) not null default 0 check (discount_total >= 0),
  tax_total numeric(20,6) not null default 0 check (tax_total >= 0),
  grand_total numeric(20,6) not null default 0 check (grand_total >= 0),
  notes text,
  journal_entry_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,invoice_number),
  foreign key (organization_id,customer_id) references public.parties(organization_id,id) on delete restrict,
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict
);

create table if not exists public.sales_invoice_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  invoice_id uuid not null,
  line_number integer not null check (line_number > 0),
  product_id uuid not null,
  warehouse_id uuid,
  description text,
  quantity numeric(20,6) not null check (quantity > 0),
  unit_price numeric(20,6) not null check (unit_price >= 0),
  discount numeric(20,6) not null default 0 check (discount >= 0),
  tax_rate numeric(9,6) not null default 0 check (tax_rate between 0 and 100),
  line_total numeric(20,6) not null check (line_total >= 0),
  foreign key (organization_id,invoice_id) references public.sales_invoices(organization_id,id) on delete restrict,
  foreign key (organization_id,product_id) references public.products(organization_id,id) on delete restrict,
  foreign key (organization_id,warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  unique (organization_id,invoice_id,line_number)
);

create table if not exists public.purchase_bills (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  bill_number bigint,
  supplier_reference text,
  bill_date date not null default current_date,
  supplier_id uuid not null,
  status text not null default 'draft' check (status in ('draft','posted','partially_paid','paid','cancelled')),
  payment_terms text not null default 'cash' check (payment_terms in ('cash','credit')),
  currency_code char(3) not null default 'ILS',
  exchange_rate numeric(20,10) not null default 1 check (exchange_rate > 0),
  subtotal numeric(20,6) not null default 0 check (subtotal >= 0),
  discount_total numeric(20,6) not null default 0 check (discount_total >= 0),
  tax_total numeric(20,6) not null default 0 check (tax_total >= 0),
  grand_total numeric(20,6) not null default 0 check (grand_total >= 0),
  notes text,
  journal_entry_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,bill_number),
  foreign key (organization_id,supplier_id) references public.parties(organization_id,id) on delete restrict,
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict
);

create table if not exists public.purchase_bill_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  bill_id uuid not null,
  line_number integer not null check (line_number > 0),
  product_id uuid not null,
  warehouse_id uuid,
  description text,
  quantity numeric(20,6) not null check (quantity > 0),
  unit_cost numeric(20,6) not null check (unit_cost >= 0),
  discount numeric(20,6) not null default 0 check (discount >= 0),
  tax_rate numeric(9,6) not null default 0 check (tax_rate between 0 and 100),
  line_total numeric(20,6) not null check (line_total >= 0),
  foreign key (organization_id,bill_id) references public.purchase_bills(organization_id,id) on delete restrict,
  foreign key (organization_id,product_id) references public.products(organization_id,id) on delete restrict,
  foreign key (organization_id,warehouse_id) references public.warehouses(organization_id,id) on delete restrict,
  unique (organization_id,bill_id,line_number)
);

create table if not exists public.cash_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  account_id uuid not null,
  code text not null,
  name text not null,
  account_kind text not null check (account_kind in ('cash','bank','visa','wallet')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,code),
  foreign key (organization_id,account_id) references public.chart_of_accounts(organization_id,id) on delete restrict
);

create table if not exists public.cash_transactions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  cash_account_id uuid not null,
  transaction_date date not null default current_date,
  transaction_type text not null check (transaction_type in ('receipt','payment','transfer_in','transfer_out')),
  amount numeric(20,6) not null check (amount > 0),
  party_id uuid,
  reference text,
  description text not null,
  journal_entry_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (organization_id,cash_account_id) references public.cash_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,party_id) references public.parties(organization_id,id) on delete restrict,
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  expense_number bigint,
  expense_date date not null default current_date,
  expense_account_id uuid not null,
  cash_account_id uuid,
  party_id uuid,
  description text not null,
  amount numeric(20,6) not null check (amount > 0),
  tax_amount numeric(20,6) not null default 0 check (tax_amount >= 0),
  status text not null default 'draft' check (status in ('draft','posted','cancelled')),
  journal_entry_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (organization_id,expense_account_id) references public.chart_of_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,cash_account_id) references public.cash_accounts(organization_id,id) on delete restrict,
  foreign key (organization_id,party_id) references public.parties(organization_id,id) on delete restrict,
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict,
  unique (organization_id,expense_number)
);

create table if not exists public.employees (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  employee_number text,
  full_name text not null,
  phone text,
  email text,
  hire_date date,
  pay_basis text not null default 'monthly' check (pay_basis in ('daily','hourly','weekly','monthly')),
  base_pay numeric(20,6) not null default 0 check (base_pay >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,employee_number)
);

create table if not exists public.payroll_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid references public.branches(id) on delete restrict,
  period_start date not null,
  period_end date not null,
  status text not null default 'draft' check (status in ('draft','posted','cancelled')),
  total_gross numeric(20,6) not null default 0 check (total_gross >= 0),
  total_deductions numeric(20,6) not null default 0 check (total_deductions >= 0),
  total_net numeric(20,6) not null default 0 check (total_net >= 0),
  journal_entry_id uuid,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict,
  check (period_end >= period_start)
);

create table if not exists public.payroll_items (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  payroll_run_id uuid not null,
  employee_id uuid not null,
  gross_pay numeric(20,6) not null check (gross_pay >= 0),
  deductions numeric(20,6) not null default 0 check (deductions >= 0),
  net_pay numeric(20,6) not null check (net_pay >= 0),
  notes text,
  foreign key (organization_id,payroll_run_id) references public.payroll_runs(organization_id,id) on delete restrict,
  foreign key (organization_id,employee_id) references public.employees(organization_id,id) on delete restrict,
  unique (organization_id,payroll_run_id,employee_id),
  check (net_pay = gross_pay - deductions)
);

create or replace function public.oday_touch_updated_at()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array['organization_settings','chart_of_accounts','parties','products'] loop
    execute format('drop trigger if exists %I on public.%I', 'trg_'||t||'_updated_at', t);
    execute format('create trigger %I before update on public.%I for each row execute function public.oday_touch_updated_at()', 'trg_'||t||'_updated_at', t);
  end loop;
end $$;

create or replace function public.oday_post_journal_entry(p_entry_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_entry public.journal_entries%rowtype;
  v_debit numeric(20,6);
  v_credit numeric(20,6);
  v_lines integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into v_entry
  from public.journal_entries
  where id = p_entry_id
  for update;

  if not found then raise exception 'Journal entry not found'; end if;
  if not public.oday_has_org_role(v_entry.organization_id, array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;
  if v_entry.status <> 'draft' then raise exception 'Only draft entries can be posted'; end if;

  if v_entry.fiscal_period_id is not null and not exists (
    select 1 from public.fiscal_periods fp
    where fp.id = v_entry.fiscal_period_id
      and fp.organization_id = v_entry.organization_id
      and fp.status = 'open'
      and v_entry.entry_date between fp.starts_on and fp.ends_on
  ) then raise exception 'Fiscal period is closed or date is outside the period'; end if;

  select count(*), coalesce(sum(debit),0), coalesce(sum(credit),0)
    into v_lines, v_debit, v_credit
  from public.journal_lines
  where organization_id = v_entry.organization_id
    and journal_entry_id = v_entry.id;

  if v_lines < 2 then raise exception 'A journal entry requires at least two lines'; end if;
  if v_debit <= 0 or v_debit <> v_credit then raise exception 'Journal entry is not balanced'; end if;

  if exists (
    select 1 from public.journal_lines jl
    join public.chart_of_accounts ca
      on ca.organization_id = jl.organization_id and ca.id = jl.account_id
    where jl.organization_id = v_entry.organization_id
      and jl.journal_entry_id = v_entry.id
      and (ca.is_active = false or ca.is_group = true or ca.allow_manual_entries = false)
  ) then raise exception 'Entry contains an inactive or non-postable account'; end if;

  update public.journal_entries
  set status = 'posted',
      total_debit = v_debit,
      total_credit = v_credit,
      posted_by = auth.uid(),
      posted_at = now()
  where id = v_entry.id;

  insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
  values(v_entry.organization_id,auth.uid(),'journal_entry_posted','journal_entry',v_entry.id::text,
         jsonb_build_object('debit',v_debit,'credit',v_credit,'entry_date',v_entry.entry_date));

  return v_entry.id;
end;
$$;

create or replace function public.oday_guard_posted_journal()
returns trigger
language plpgsql
set search_path = ''
as $$
declare v_status text;
begin
  if tg_op = 'DELETE' then
    select status into v_status
    from public.journal_entries
    where organization_id = old.organization_id and id = old.journal_entry_id;
  else
    select status into v_status
    from public.journal_entries
    where organization_id = new.organization_id and id = new.journal_entry_id;
  end if;
  if v_status in ('posted','reversed') then
    raise exception 'Posted journal entries are immutable';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

drop trigger if exists trg_journal_lines_immutable on public.journal_lines;
create trigger trg_journal_lines_immutable
before insert or update or delete on public.journal_lines
for each row execute function public.oday_guard_posted_journal();

create or replace function public.oday_guard_posted_journal_header()
returns trigger
language plpgsql
set search_path = ''
as $guard$
begin
  if old.status in ('posted','reversed') then
    raise exception 'Posted journal entries are immutable; create a reversal entry instead';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$guard$;

drop trigger if exists trg_journal_header_immutable on public.journal_entries;
create trigger trg_journal_header_immutable
before update or delete on public.journal_entries
for each row execute function public.oday_guard_posted_journal_header();

alter table public.organization_settings enable row level security;
alter table public.fiscal_years enable row level security;
alter table public.fiscal_periods enable row level security;
alter table public.chart_of_accounts enable row level security;
alter table public.parties enable row level security;
alter table public.products enable row level security;
alter table public.warehouses enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.inventory_movements enable row level security;
alter table public.sales_invoices enable row level security;
alter table public.sales_invoice_lines enable row level security;
alter table public.purchase_bills enable row level security;
alter table public.purchase_bill_lines enable row level security;
alter table public.cash_accounts enable row level security;
alter table public.cash_transactions enable row level security;
alter table public.expenses enable row level security;
alter table public.employees enable row level security;
alter table public.payroll_runs enable row level security;
alter table public.payroll_items enable row level security;

do $$
declare t text;
begin
  foreach t in array array[
    'organization_settings','fiscal_years','fiscal_periods','chart_of_accounts','parties','products',
    'warehouses','journal_entries','journal_lines','inventory_movements','sales_invoices',
    'sales_invoice_lines','purchase_bills','purchase_bill_lines','cash_accounts','cash_transactions',
    'expenses','employees','payroll_runs','payroll_items'
  ] loop
    execute format('drop policy if exists %I on public.%I', t||'_org_read', t);
    execute format('create policy %I on public.%I for select to authenticated using (public.oday_is_platform_admin() or public.oday_is_org_member(organization_id))', t||'_org_read', t);
    execute format('drop policy if exists %I on public.%I', t||'_finance_write', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.oday_is_platform_admin() or public.oday_has_org_role(organization_id, array[''owner'',''admin'',''accountant'']::text[])) with check (public.oday_is_platform_admin() or public.oday_has_org_role(organization_id, array[''owner'',''admin'',''accountant'']::text[]))', t||'_finance_write', t);
  end loop;
end $$;

grant select, insert, update, delete on
 public.organization_settings, public.fiscal_years, public.fiscal_periods, public.chart_of_accounts,
 public.parties, public.products, public.warehouses, public.journal_entries, public.journal_lines,
 public.inventory_movements, public.sales_invoices, public.sales_invoice_lines, public.purchase_bills,
 public.purchase_bill_lines, public.cash_accounts, public.cash_transactions, public.expenses,
 public.employees, public.payroll_runs, public.payroll_items
to authenticated;

revoke all on function public.oday_post_journal_entry(uuid) from public, anon;
grant execute on function public.oday_post_journal_entry(uuid) to authenticated;
