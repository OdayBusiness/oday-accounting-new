create table if not exists public.document_sequences (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  branch_id uuid,
  document_type text not null check (document_type in ('journal','sales_invoice','purchase_bill','expense','receipt','payment','sales_return','purchase_return')),
  prefix text not null default '',
  next_value bigint not null default 1 check (next_value > 0),
  padding smallint not null default 6 check (padding between 1 and 18),
  updated_at timestamptz not null default now(),
  foreign key (organization_id,branch_id) references public.branches(organization_id,id) on delete restrict
);

create unique index if not exists document_sequences_scope_uidx
  on public.document_sequences (organization_id, coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid), document_type);

create table if not exists public.tax_codes (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  code text not null,
  name_ar text not null,
  name_en text,
  rate numeric(9,6) not null default 0 check (rate between 0 and 100),
  tax_kind text not null default 'vat' check (tax_kind in ('vat','sales_tax','withholding','custom')),
  is_recoverable boolean not null default true,
  is_inclusive boolean not null default false,
  effective_from date not null default current_date,
  effective_to date,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,code),
  check (effective_to is null or effective_to >= effective_from)
);

alter table public.sales_invoice_lines
  add column if not exists tax_code_id uuid;
alter table public.purchase_bill_lines
  add column if not exists tax_code_id uuid;

do $constraints$
begin
  if not exists (select 1 from pg_constraint where conname='sales_invoice_lines_tax_code_fk') then
    alter table public.sales_invoice_lines
      add constraint sales_invoice_lines_tax_code_fk
      foreign key (organization_id,tax_code_id)
      references public.tax_codes(organization_id,id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname='purchase_bill_lines_tax_code_fk') then
    alter table public.purchase_bill_lines
      add constraint purchase_bill_lines_tax_code_fk
      foreign key (organization_id,tax_code_id)
      references public.tax_codes(organization_id,id) on delete restrict;
  end if;
end;
$constraints$;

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
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not public.oday_has_org_role(p_organization_id, array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;
  if p_document_type not in ('journal','sales_invoice','purchase_bill','expense','receipt','payment','sales_return','purchase_return') then
    raise exception 'Unsupported document type';
  end if;
  if p_branch_id is not null and not exists (
    select 1 from public.branches b
    where b.id=p_branch_id and b.organization_id=p_organization_id and b.is_active
  ) then
    raise exception 'Branch does not belong to this organization or is inactive';
  end if;

  insert into public.document_sequences(organization_id,branch_id,document_type,next_value)
  values(p_organization_id,p_branch_id,p_document_type,2)
  on conflict (organization_id, (coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid)), document_type)
  do update set next_value=public.document_sequences.next_value+1, updated_at=now()
  returning next_value-1 into v_number;

  return v_number;
end;
$function$;

create or replace function public.oday_assign_document_number()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_type text;
begin
  if tg_table_name='journal_entries' then
    v_type := 'journal';
    if new.entry_number is null then
      new.entry_number := public.oday_next_document_number(new.organization_id,v_type,new.branch_id);
    end if;
  elsif tg_table_name='sales_invoices' then
    v_type := 'sales_invoice';
    if new.invoice_number is null then
      new.invoice_number := public.oday_next_document_number(new.organization_id,v_type,new.branch_id);
    end if;
  elsif tg_table_name='purchase_bills' then
    v_type := 'purchase_bill';
    if new.bill_number is null then
      new.bill_number := public.oday_next_document_number(new.organization_id,v_type,new.branch_id);
    end if;
  elsif tg_table_name='expenses' then
    v_type := 'expense';
    if new.expense_number is null then
      new.expense_number := public.oday_next_document_number(new.organization_id,v_type,new.branch_id);
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_journal_entries_number on public.journal_entries;
create trigger trg_journal_entries_number before insert on public.journal_entries
for each row execute function public.oday_assign_document_number();
drop trigger if exists trg_sales_invoices_number on public.sales_invoices;
create trigger trg_sales_invoices_number before insert on public.sales_invoices
for each row execute function public.oday_assign_document_number();
drop trigger if exists trg_purchase_bills_number on public.purchase_bills;
create trigger trg_purchase_bills_number before insert on public.purchase_bills
for each row execute function public.oday_assign_document_number();
drop trigger if exists trg_expenses_number on public.expenses;
create trigger trg_expenses_number before insert on public.expenses
for each row execute function public.oday_assign_document_number();

alter table public.document_sequences enable row level security;
alter table public.tax_codes enable row level security;

drop policy if exists document_sequences_read on public.document_sequences;
create policy document_sequences_read on public.document_sequences
for select to authenticated
using (public.oday_is_org_member(organization_id));

drop policy if exists document_sequences_manage on public.document_sequences;
create policy document_sequences_manage on public.document_sequences
for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin']::text[]));

drop policy if exists tax_codes_read on public.tax_codes;
create policy tax_codes_read on public.tax_codes
for select to authenticated
using (public.oday_is_org_member(organization_id));

drop policy if exists tax_codes_manage on public.tax_codes;
create policy tax_codes_manage on public.tax_codes
for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select, insert, update, delete on public.document_sequences, public.tax_codes to authenticated;
revoke all on function public.oday_next_document_number(uuid,text,uuid) from public, anon;
grant execute on function public.oday_next_document_number(uuid,text,uuid) to authenticated;
revoke all on function public.oday_assign_document_number() from public, anon, authenticated;

create index if not exists tax_codes_org_active_idx on public.tax_codes(organization_id,is_active);
create index if not exists journal_entries_org_date_status_idx on public.journal_entries(organization_id,entry_date,status);
create index if not exists journal_lines_org_account_idx on public.journal_lines(organization_id,account_id);
create index if not exists inventory_movements_org_product_date_idx on public.inventory_movements(organization_id,product_id,movement_date);
create index if not exists sales_invoices_org_date_idx on public.sales_invoices(organization_id,invoice_date);
create index if not exists purchase_bills_org_date_idx on public.purchase_bills(organization_id,bill_date);
