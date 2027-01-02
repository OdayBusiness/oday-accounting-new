
alter table public.organization_settings
  add column if not exists fx_gain_account_id uuid,
  add column if not exists fx_loss_account_id uuid;

alter table public.organization_settings
  add constraint organization_settings_fx_gain_account_fk
  foreign key (organization_id,fx_gain_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict,
  add constraint organization_settings_fx_loss_account_fk
  foreign key (organization_id,fx_loss_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict;

create table if not exists public.cash_transaction_allocations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  cash_transaction_id uuid not null,
  sales_invoice_id uuid,
  purchase_bill_id uuid,
  allocated_amount numeric(20,6) not null check (allocated_amount>0),
  created_at timestamptz not null default now(),
  foreign key (organization_id,cash_transaction_id) references public.cash_transactions(organization_id,id) on delete restrict,
  foreign key (organization_id,sales_invoice_id) references public.sales_invoices(organization_id,id) on delete restrict,
  foreign key (organization_id,purchase_bill_id) references public.purchase_bills(organization_id,id) on delete restrict,
  check ((sales_invoice_id is not null and purchase_bill_id is null)
      or (sales_invoice_id is null and purchase_bill_id is not null))
);

create unique index if not exists cash_allocations_sales_unique
  on public.cash_transaction_allocations(organization_id,cash_transaction_id,sales_invoice_id)
  where sales_invoice_id is not null;
create unique index if not exists cash_allocations_purchase_unique
  on public.cash_transaction_allocations(organization_id,cash_transaction_id,purchase_bill_id)
  where purchase_bill_id is not null;
create index if not exists cash_allocations_sales_source_idx
  on public.cash_transaction_allocations(organization_id,sales_invoice_id);
create index if not exists cash_allocations_purchase_source_idx
  on public.cash_transaction_allocations(organization_id,purchase_bill_id);

create or replace function public.oday_guard_cash_allocation_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_status text;
  v_org uuid;
  v_transaction uuid;
begin
  v_org:=coalesce(new.organization_id,old.organization_id);
  v_transaction:=coalesce(new.cash_transaction_id,old.cash_transaction_id);
  select status into v_status from public.cash_transactions
  where organization_id=v_org and id=v_transaction;
  if v_status is distinct from 'draft' then
    raise exception 'Cash allocations can only be changed while the cash transaction is draft';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create trigger cash_allocations_draft_only
before insert or update or delete on public.cash_transaction_allocations
for each row execute function public.oday_guard_cash_allocation_mutation();

create or replace function public.oday_post_allocated_cash_transaction(p_transaction_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_tx public.cash_transactions%rowtype;
  v_settings public.organization_settings%rowtype;
  v_cash_account uuid;
  v_counter_account uuid;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
  v_period_id uuid;
  v_entry_id uuid;
  v_cash_base numeric(20,6);
  v_carrying_base numeric(20,6):=0;
  v_allocated numeric(20,6):=0;
  v_fx_difference numeric(20,6);
  v_line_no integer:=1;
  v_allocation record;
  v_source_total numeric(20,6);
  v_previously_allocated numeric(20,6);
  v_open_amount numeric(20,6);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_tx from public.cash_transactions where id=p_transaction_id for update;
  if not found then raise exception 'Cash transaction not found'; end if;
  if not public.oday_has_org_role(v_tx.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_tx.status<>'draft' then raise exception 'Only draft cash transactions can be posted'; end if;
  if v_tx.transaction_type not in ('receipt','payment') or v_tx.party_id is null then
    raise exception 'Allocated settlement requires a customer receipt or supplier payment linked to a party';
  end if;

  select * into v_settings from public.organization_settings where organization_id=v_tx.organization_id;
  if not found then raise exception 'Organization accounting settings are missing'; end if;
  v_base_currency:=v_settings.base_currency;

  if btrim(v_tx.currency_code::text)=btrim(v_base_currency::text) then
    if v_tx.exchange_rate<>1 then raise exception 'Base currency transaction must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_tx.organization_id and currency_code=v_tx.currency_code and rate_date=v_tx.transaction_date;
    if v_expected_rate is null or v_expected_rate<>v_tx.exchange_rate then
      raise exception 'Cash transaction exchange rate is missing or not approved';
    end if;
  end if;

  select ca.account_id into v_cash_account from public.cash_accounts ca
  where ca.id=v_tx.cash_account_id and ca.organization_id=v_tx.organization_id and ca.is_active;
  if v_cash_account is null then raise exception 'Cash or bank account is inactive or missing'; end if;

  if v_tx.transaction_type='receipt' then
    select coalesce(p.receivable_account_id,(select id from public.chart_of_accounts
      where organization_id=v_tx.organization_id and account_code='1200' and is_active and not is_group))
    into v_counter_account
    from public.parties p where p.id=v_tx.party_id and p.organization_id=v_tx.organization_id
      and p.is_active and p.party_type in ('customer','both');
    if v_counter_account is null then raise exception 'Customer receivable account is not configured'; end if;
  else
    select coalesce(p.payable_account_id,(select id from public.chart_of_accounts
      where organization_id=v_tx.organization_id and account_code='2100' and is_active and not is_group))
    into v_counter_account
    from public.parties p where p.id=v_tx.party_id and p.organization_id=v_tx.organization_id
      and p.is_active and p.party_type in ('supplier','both');
    if v_counter_account is null then raise exception 'Supplier payable account is not configured'; end if;
  end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_tx.organization_id and status='open'
    and v_tx.transaction_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for cash transaction date'; end if;

  for v_allocation in
    select * from public.cash_transaction_allocations
    where organization_id=v_tx.organization_id and cash_transaction_id=v_tx.id
    order by id
  loop
    if v_tx.transaction_type='receipt' then
      if v_allocation.sales_invoice_id is null or v_allocation.purchase_bill_id is not null then
        raise exception 'Customer receipts can only be allocated to sales invoices';
      end if;
      select grand_total,currency_code,exchange_rate,customer_id,status
      into v_source_total,v_base_currency,v_expected_rate,v_cash_account,v_base_currency
      from public.sales_invoices
      where id=v_allocation.sales_invoice_id and organization_id=v_tx.organization_id
      for update;
      if not found or v_base_currency is null then raise exception 'Allocated sales invoice was not found'; end if;
      if v_cash_account is distinct from v_tx.party_id then raise exception 'Sales invoice customer does not match settlement party'; end if;
      if v_base_currency<>v_tx.currency_code then raise exception 'Settlement and sales invoice currencies must match'; end if;
      if v_expected_rate is null or v_base_currency is null then raise exception 'Sales invoice exchange rate is missing'; end if;
      if (select status from public.sales_invoices where id=v_allocation.sales_invoice_id)<>'posted'
        and (select status from public.sales_invoices where id=v_allocation.sales_invoice_id) not in ('partially_paid','paid') then
        raise exception 'Only posted sales invoices can be settled';
      end if;
      select coalesce(sum(a.allocated_amount),0) into v_previously_allocated
      from public.cash_transaction_allocations a
      join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
      where a.organization_id=v_tx.organization_id and a.sales_invoice_id=v_allocation.sales_invoice_id
        and t.status='posted' and t.id<>v_tx.id;
    else
      if v_allocation.purchase_bill_id is null or v_allocation.sales_invoice_id is not null then
        raise exception 'Supplier payments can only be allocated to purchase bills';
      end if;
      select grand_total,currency_code,exchange_rate,supplier_id,status
      into v_source_total,v_base_currency,v_expected_rate,v_cash_account,v_base_currency
      from public.purchase_bills
      where id=v_allocation.purchase_bill_id and organization_id=v_tx.organization_id
      for update;
      if not found or v_base_currency is null then raise exception 'Allocated purchase bill was not found'; end if;
      if v_cash_account is distinct from v_tx.party_id then raise exception 'Purchase bill supplier does not match settlement party'; end if;
      if v_base_currency<>v_tx.currency_code then raise exception 'Settlement and purchase bill currencies must match'; end if;
      if (select status from public.purchase_bills where id=v_allocation.purchase_bill_id)<>'posted'
        and (select status from public.purchase_bills where id=v_allocation.purchase_bill_id) not in ('partially_paid','paid') then
        raise exception 'Only posted purchase bills can be settled';
      end if;
      select coalesce(sum(a.allocated_amount),0) into v_previously_allocated
      from public.cash_transaction_allocations a
      join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
      where a.organization_id=v_tx.organization_id and a.purchase_bill_id=v_allocation.purchase_bill_id
        and t.status='posted' and t.id<>v_tx.id;
    end if;

    v_open_amount:=round(v_source_total-v_previously_allocated,6);
    if v_allocation.allocated_amount>v_open_amount+0.00001 then
      raise exception 'Settlement allocation exceeds the open amount of the source document';
    end if;
    v_allocated:=v_allocated+v_allocation.allocated_amount;
    v_carrying_base:=v_carrying_base+round(v_allocation.allocated_amount*v_expected_rate,6);
  end loop;

  if v_allocated=0 then raise exception 'Add at least one invoice or bill allocation before posting this settlement'; end if;
  if abs(v_allocated-v_tx.amount)>0.00001 then raise exception 'Settlement allocations must equal the cash transaction amount'; end if;

  v_cash_base:=round(v_tx.amount*v_tx.exchange_rate,6);
  v_fx_difference:=round(v_cash_base-v_carrying_base,6);

  insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by)
  values(v_tx.organization_id,v_tx.branch_id,v_period_id,v_tx.transaction_date,
    coalesce(v_tx.reference,'SET-'||v_tx.id::text),'cash_transaction',v_tx.id,
    v_tx.description,v_base_currency,1,'draft',auth.uid())
  returning id into v_entry_id;

  if v_tx.transaction_type='receipt' then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,v_line_no,v_cash_account,v_tx.description,v_cash_base,0,v_tx.party_id);
    v_line_no:=v_line_no+1;
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,v_line_no,v_counter_account,'Settle customer receivables',0,v_carrying_base,v_tx.party_id);
  else
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,v_line_no,v_counter_account,'Settle supplier payables',v_carrying_base,0,v_tx.party_id);
    v_line_no:=v_line_no+1;
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,v_line_no,v_cash_account,v_tx.description,0,v_cash_base,v_tx.party_id);
  end if;
  v_line_no:=v_line_no+1;

  if abs(v_fx_difference)>0.000001 then
    if v_fx_difference>0 then
      if v_tx.transaction_type='receipt' then
        if v_settings.fx_gain_account_id is null then raise exception 'Configure the foreign exchange gain account before posting this settlement'; end if;
        insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
        values(v_tx.organization_id,v_entry_id,v_line_no,v_settings.fx_gain_account_id,'Realized foreign exchange gain',0,v_fx_difference);
      else
        if v_settings.fx_loss_account_id is null then raise exception 'Configure the foreign exchange loss account before posting this settlement'; end if;
        insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
        values(v_tx.organization_id,v_entry_id,v_line_no,v_settings.fx_loss_account_id,'Realized foreign exchange loss',v_fx_difference,0);
      end if;
    else
      if v_tx.transaction_type='receipt' then
        if v_settings.fx_loss_account_id is null then raise exception 'Configure the foreign exchange loss account before posting this settlement'; end if;
        insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
        values(v_tx.organization_id,v_entry_id,v_line_no,v_settings.fx_loss_account_id,'Realized foreign exchange loss',abs(v_fx_difference),0);
      else
        if v_settings.fx_gain_account_id is null then raise exception 'Configure the foreign exchange gain account before posting this settlement'; end if;
        insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
        values(v_tx.organization_id,v_entry_id,v_line_no,v_settings.fx_gain_account_id,'Realized foreign exchange gain',0,abs(v_fx_difference));
      end if;
    end if;
  end if;

  perform public.oday_post_journal_entry(v_entry_id);
  update public.cash_transactions set status='posted',journal_entry_id=v_entry_id,counter_account_id=v_counter_account
  where id=v_tx.id;
  return v_entry_id;
end;
$function$;

create or replace view public.oday_party_open_items
with (security_invoker = true)
as
select i.organization_id,i.branch_id,'receivable'::text as item_type,i.id as source_document_id,
  i.invoice_number as document_number,i.invoice_date as document_date,i.customer_id as party_id,
  i.currency_code,i.grand_total as document_total,
  coalesce(a.allocated_total,0)::numeric(20,6) as allocated_total,
  greatest(i.grand_total-coalesce(a.allocated_total,0),0)::numeric(20,6) as open_amount
from public.sales_invoices i
left join (
  select a.organization_id,a.sales_invoice_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a
  join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
  where t.status='posted' and a.sales_invoice_id is not null
  group by a.organization_id,a.sales_invoice_id
) a on a.organization_id=i.organization_id and a.sales_invoice_id=i.id
where i.status in ('posted','partially_paid','paid')
union all
select b.organization_id,b.branch_id,'payable'::text as item_type,b.id as source_document_id,
  b.bill_number as document_number,b.bill_date as document_date,b.supplier_id as party_id,
  b.currency_code,b.grand_total as document_total,
  coalesce(a.allocated_total,0)::numeric(20,6) as allocated_total,
  greatest(b.grand_total-coalesce(a.allocated_total,0),0)::numeric(20,6) as open_amount
from public.purchase_bills b
left join (
  select a.organization_id,a.purchase_bill_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a
  join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
  where t.status='posted' and a.purchase_bill_id is not null
  group by a.organization_id,a.purchase_bill_id
) a on a.organization_id=b.organization_id and a.purchase_bill_id=b.id
where b.status in ('posted','partially_paid','paid');

alter table public.cash_transaction_allocations enable row level security;
create policy cash_transaction_allocations_read on public.cash_transaction_allocations
for select to authenticated using (public.oday_is_org_member(organization_id));
create policy cash_transaction_allocations_manage on public.cash_transaction_allocations
for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select,insert,update,delete on public.cash_transaction_allocations to authenticated;
grant select on public.oday_party_open_items to authenticated;
revoke all on function public.oday_guard_cash_allocation_mutation() from public,anon,authenticated;
revoke all on function public.oday_post_allocated_cash_transaction(uuid) from public,anon;
grant execute on function public.oday_post_allocated_cash_transaction(uuid) to authenticated;
