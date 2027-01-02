
alter table public.cash_transaction_allocations
  add column if not exists opening_balance_line_id uuid;

alter table public.cash_transaction_allocations
  drop constraint if exists cash_transaction_allocations_one_source_check;

alter table public.cash_transaction_allocations
  add constraint cash_transaction_allocations_one_source_check
  check (
    (case when sales_invoice_id is not null then 1 else 0 end
     + case when purchase_bill_id is not null then 1 else 0 end
     + case when expense_id is not null then 1 else 0 end
     + case when opening_balance_line_id is not null then 1 else 0 end)=1
  );

alter table public.cash_transaction_allocations
  add constraint cash_transaction_allocations_opening_line_fk
  foreign key (opening_balance_line_id) references public.opening_balance_lines(id) on delete restrict;

create unique index if not exists cash_allocations_opening_line_unique
  on public.cash_transaction_allocations(organization_id,cash_transaction_id,opening_balance_line_id)
  where opening_balance_line_id is not null;
create index if not exists cash_allocations_opening_line_source_idx
  on public.cash_transaction_allocations(organization_id,opening_balance_line_id);

create or replace function public.oday_validate_cash_allocation_source()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare v_source_org uuid;
begin
  if new.expense_id is not null then
    select organization_id into v_source_org from public.expenses where id=new.expense_id;
    if v_source_org is distinct from new.organization_id then
      raise exception 'Allocated expense must belong to the same organization as the cash transaction';
    end if;
  end if;
  if new.opening_balance_line_id is not null then
    select organization_id into v_source_org from public.opening_balance_lines where id=new.opening_balance_line_id;
    if v_source_org is distinct from new.organization_id then
      raise exception 'Opening balance allocation must belong to the same organization as the cash transaction';
    end if;
  end if;
  return new;
end;
$function$;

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
  v_source_currency char(3);
  v_source_party uuid;
  v_source_status text;
  v_source_payment_terms text;
  v_source_cash_account uuid;
  v_party_type text;
  v_source_line_type text;
  v_source_account uuid;
  v_previous_returns numeric(20,6);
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
  select party_type into v_party_type from public.parties
  where id=v_tx.party_id and organization_id=v_tx.organization_id and is_active;
  if v_party_type is null then raise exception 'Settlement party must be active'; end if;
  if v_tx.transaction_type='receipt' and v_party_type not in ('customer','both') then
    raise exception 'Receipt allocations require an active customer party';
  end if;
  if v_tx.transaction_type='payment' and v_party_type not in ('supplier','both') then
    raise exception 'Payment allocations require an active supplier party';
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
      where organization_id=v_tx.organization_id and account_code='2110' and is_active and not is_group))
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
      if v_allocation.opening_balance_line_id is not null then
        if v_allocation.sales_invoice_id is not null or v_allocation.purchase_bill_id is not null or v_allocation.expense_id is not null then
          raise exception 'Opening balance allocation must reference only one source line';
        end if;
        select l.line_type,
          case when l.line_type='receivable' then l.debit-l.credit else l.credit-l.debit end,
          l.party_id,l.account_id,b.status
        into v_source_line_type,v_source_total,v_source_party,v_source_account,v_source_status
        from public.opening_balance_lines l
        join public.opening_balance_batches b on b.organization_id=l.organization_id and b.id=l.batch_id
        where l.id=v_allocation.opening_balance_line_id and l.organization_id=v_tx.organization_id
        for update of l;
        if not found then raise exception 'Opening balance line was not found'; end if;
        if v_source_line_type<>'receivable' then raise exception 'Customer receipts can only settle receivable opening balances'; end if;
        if v_source_party is distinct from v_tx.party_id then raise exception 'Opening balance customer does not match settlement party'; end if;
        if v_source_status<>'posted' then raise exception 'Only posted opening balances can be settled'; end if;
        if v_source_account is distinct from v_counter_account then raise exception 'Opening receivable must use the party control account'; end if;
        v_source_currency:=v_base_currency;
        v_expected_rate:=1;
        v_source_payment_terms:='credit';
        v_previous_returns:=0;
        select coalesce(sum(a.allocated_amount),0) into v_previously_allocated
        from public.cash_transaction_allocations a
        join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
        where a.organization_id=v_tx.organization_id and a.opening_balance_line_id=v_allocation.opening_balance_line_id
          and t.status='posted' and t.id<>v_tx.id;
      else
        if v_allocation.sales_invoice_id is null or v_allocation.purchase_bill_id is not null or v_allocation.expense_id is not null then
          raise exception 'Customer receipts can only be allocated to sales invoices or receivable opening balances';
        end if;
        select grand_total,currency_code,exchange_rate,customer_id,status,payment_terms
        into v_source_total,v_source_currency,v_expected_rate,v_source_party,v_source_status,v_source_payment_terms
        from public.sales_invoices
        where id=v_allocation.sales_invoice_id and organization_id=v_tx.organization_id
        for update;
        if not found or v_source_currency is null then raise exception 'Allocated sales invoice was not found'; end if;
        if v_source_party is distinct from v_tx.party_id then raise exception 'Sales invoice customer does not match settlement party'; end if;
        if v_source_currency<>v_tx.currency_code then raise exception 'Settlement and sales invoice currencies must match'; end if;
        if v_expected_rate is null then raise exception 'Sales invoice exchange rate is missing'; end if;
        if v_source_status not in ('posted','partially_paid','paid') then
          raise exception 'Only posted sales invoices can be settled';
        end if;
        if v_source_payment_terms<>'credit' then raise exception 'Only credit sales invoices can be settled by receipt allocation'; end if;
        select coalesce(sum(a.allocated_amount),0) into v_previously_allocated
        from public.cash_transaction_allocations a
        join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
        where a.organization_id=v_tx.organization_id and a.sales_invoice_id=v_allocation.sales_invoice_id
          and t.status='posted' and t.id<>v_tx.id;
        select coalesce(sum(grand_total),0) into v_previous_returns
        from public.sales_returns
        where organization_id=v_tx.organization_id and original_invoice_id=v_allocation.sales_invoice_id
          and status='posted' and refund_method='credit_note';
      end if;
    else
      if v_allocation.opening_balance_line_id is not null then
        if v_allocation.purchase_bill_id is not null or v_allocation.sales_invoice_id is not null or v_allocation.expense_id is not null then
          raise exception 'Opening balance allocation must reference only one source line';
        end if;
        select l.line_type,
          case when l.line_type='payable' then l.credit-l.debit else l.debit-l.credit end,
          l.party_id,l.account_id,b.status
        into v_source_line_type,v_source_total,v_source_party,v_source_account,v_source_status
        from public.opening_balance_lines l
        join public.opening_balance_batches b on b.organization_id=l.organization_id and b.id=l.batch_id
        where l.id=v_allocation.opening_balance_line_id and l.organization_id=v_tx.organization_id
        for update of l;
        if not found then raise exception 'Opening balance line was not found'; end if;
        if v_source_line_type<>'payable' then raise exception 'Supplier payments can only settle payable opening balances'; end if;
        if v_source_party is distinct from v_tx.party_id then raise exception 'Opening balance supplier does not match settlement party'; end if;
        if v_source_status<>'posted' then raise exception 'Only posted opening balances can be settled'; end if;
        if v_source_account is distinct from v_counter_account then raise exception 'Opening payable must use the party control account'; end if;
        v_source_currency:=v_base_currency;
        v_expected_rate:=1;
        v_source_payment_terms:='credit';
        v_previous_returns:=0;
        select coalesce(sum(a.allocated_amount),0) into v_previously_allocated
        from public.cash_transaction_allocations a
        join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
        where a.organization_id=v_tx.organization_id and a.opening_balance_line_id=v_allocation.opening_balance_line_id
          and t.status='posted' and t.id<>v_tx.id;
      elsif v_allocation.expense_id is not null then
        if v_allocation.purchase_bill_id is not null or v_allocation.sales_invoice_id is not null then
          raise exception 'Supplier payment allocation must reference only one source document';
        end if;
        select amount+tax_amount,currency_code,exchange_rate,party_id,status,cash_account_id
        into v_source_total,v_source_currency,v_expected_rate,v_source_party,v_source_status,v_source_cash_account
        from public.expenses
        where id=v_allocation.expense_id and organization_id=v_tx.organization_id
        for update;
        if not found or v_source_currency is null then raise exception 'Allocated supplier expense was not found'; end if;
        if v_source_party is distinct from v_tx.party_id then raise exception 'Expense supplier does not match settlement party'; end if;
        if v_source_cash_account is not null then raise exception 'Cash expenses are already paid and cannot be allocated'; end if;
        if v_source_currency<>v_tx.currency_code then raise exception 'Settlement and expense currencies must match'; end if;
        if v_source_status<>'posted' then raise exception 'Only posted supplier expenses can be settled'; end if;
        select coalesce(sum(a.allocated_amount),0) into v_previously_allocated
        from public.cash_transaction_allocations a
        join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
        where a.organization_id=v_tx.organization_id and a.expense_id=v_allocation.expense_id
          and t.status='posted' and t.id<>v_tx.id;
        v_previous_returns:=0;
      else
        if v_allocation.purchase_bill_id is null or v_allocation.sales_invoice_id is not null then
          raise exception 'Supplier payments can only be allocated to purchase bills or on-account expenses';
        end if;
        select grand_total,currency_code,exchange_rate,supplier_id,status,payment_terms
        into v_source_total,v_source_currency,v_expected_rate,v_source_party,v_source_status,v_source_payment_terms
        from public.purchase_bills
        where id=v_allocation.purchase_bill_id and organization_id=v_tx.organization_id
        for update;
        if not found or v_source_currency is null then raise exception 'Allocated purchase bill was not found'; end if;
        if v_source_party is distinct from v_tx.party_id then raise exception 'Purchase bill supplier does not match settlement party'; end if;
        if v_source_currency<>v_tx.currency_code then raise exception 'Settlement and purchase bill currencies must match'; end if;
        if v_source_status not in ('posted','partially_paid','paid') then
          raise exception 'Only posted purchase bills can be settled';
        end if;
        if v_source_payment_terms<>'credit' then raise exception 'Only credit purchase bills can be settled by payment allocation'; end if;
        select coalesce(sum(a.allocated_amount),0) into v_previously_allocated
        from public.cash_transaction_allocations a
        join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
        where a.organization_id=v_tx.organization_id and a.purchase_bill_id=v_allocation.purchase_bill_id
          and t.status='posted' and t.id<>v_tx.id;
        select coalesce(sum(grand_total),0) into v_previous_returns
        from public.purchase_returns
        where organization_id=v_tx.organization_id and original_bill_id=v_allocation.purchase_bill_id
          and status='posted' and refund_method='supplier_credit';
      end if;
    end if;

    v_open_amount:=greatest(round(v_source_total-v_previously_allocated-coalesce(v_previous_returns,0),6),0);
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
    coalesce(v_tx.reference,'SET-'||v_tx.id::text),'party_settlement',v_tx.id,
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




revoke all on function public.oday_post_allocated_cash_transaction(uuid) from public,anon;
grant execute on function public.oday_post_allocated_cash_transaction(uuid) to authenticated;

drop view if exists public.oday_party_open_items;
create view public.oday_party_open_items
with (security_invoker = true)
as
select i.organization_id,i.branch_id,'receivable'::text as item_type,i.id as source_document_id,
  i.invoice_number::text as document_number,i.invoice_date as document_date,i.customer_id as party_id,
  i.currency_code,i.grand_total as document_total,
  case when i.payment_terms='cash' then i.grand_total else coalesce(a.allocated_total,0) end::numeric(20,6) as allocated_total,
  greatest(i.grand_total-case when i.payment_terms='cash' then i.grand_total else coalesce(a.allocated_total,0) end-coalesce(r.returned_total,0),0)::numeric(20,6) as open_amount,
  coalesce(r.returned_total,0)::numeric(20,6) as returned_total
from public.sales_invoices i
left join (
  select a.organization_id,a.sales_invoice_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a join public.cash_transactions t
    on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
  where t.status='posted' and a.sales_invoice_id is not null
  group by a.organization_id,a.sales_invoice_id
) a on a.organization_id=i.organization_id and a.sales_invoice_id=i.id
left join (
  select organization_id,original_invoice_id,sum(grand_total) returned_total
  from public.sales_returns where status='posted' and refund_method='credit_note'
  group by organization_id,original_invoice_id
) r on r.organization_id=i.organization_id and r.original_invoice_id=i.id
where i.status in ('posted','partially_paid','paid')
union all
select b.organization_id,b.branch_id,'payable'::text as item_type,b.id as source_document_id,
  b.bill_number::text as document_number,b.bill_date as document_date,b.supplier_id as party_id,
  b.currency_code,b.grand_total as document_total,
  case when b.payment_terms='cash' then b.grand_total else coalesce(a.allocated_total,0) end::numeric(20,6) as allocated_total,
  greatest(b.grand_total-case when b.payment_terms='cash' then b.grand_total else coalesce(a.allocated_total,0) end-coalesce(r.returned_total,0),0)::numeric(20,6) as open_amount,
  coalesce(r.returned_total,0)::numeric(20,6) as returned_total
from public.purchase_bills b
left join (
  select a.organization_id,a.purchase_bill_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a join public.cash_transactions t
    on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
  where t.status='posted' and a.purchase_bill_id is not null
  group by a.organization_id,a.purchase_bill_id
) a on a.organization_id=b.organization_id and a.purchase_bill_id=b.id
left join (
  select organization_id,original_bill_id,sum(grand_total) returned_total
  from public.purchase_returns where status='posted' and refund_method='supplier_credit'
  group by organization_id,original_bill_id
) r on r.organization_id=b.organization_id and r.original_bill_id=b.id
where b.status in ('posted','partially_paid','paid')
union all
select e.organization_id,e.branch_id,'payable'::text as item_type,e.id as source_document_id,
  e.expense_number::text as document_number,e.expense_date as document_date,e.party_id,e.currency_code,
  (e.amount+coalesce(e.tax_amount,0))::numeric(20,6) as document_total,
  coalesce(a.allocated_total,0)::numeric(20,6) as allocated_total,
  greatest(e.amount+coalesce(e.tax_amount,0)-coalesce(a.allocated_total,0),0)::numeric(20,6) as open_amount,
  0::numeric(20,6) as returned_total
from public.expenses e
left join (
  select a.organization_id,a.expense_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a join public.cash_transactions t
    on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
  where t.status='posted' and a.expense_id is not null
  group by a.organization_id,a.expense_id
) a on a.organization_id=e.organization_id and a.expense_id=e.id
where e.status='posted' and e.cash_account_id is null and e.party_id is not null
union all
select l.organization_id,b.branch_id,
  case when l.line_type='receivable' then 'receivable' else 'payable' end::text as item_type,
  l.id as source_document_id,('OPEN-'||b.id::text) as document_number,b.effective_date as document_date,
  l.party_id,s.base_currency,
  case when l.line_type='receivable' then l.debit-l.credit else l.credit-l.debit end::numeric(20,6) as document_total,
  coalesce(a.allocated_total,0)::numeric(20,6) as allocated_total,
  greatest((case when l.line_type='receivable' then l.debit-l.credit else l.credit-l.debit end)-coalesce(a.allocated_total,0),0)::numeric(20,6) as open_amount,
  0::numeric(20,6) as returned_total
from public.opening_balance_lines l
join public.opening_balance_batches b on b.organization_id=l.organization_id and b.id=l.batch_id
join public.organization_settings s on s.organization_id=l.organization_id
left join (
  select a.organization_id,a.opening_balance_line_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a join public.cash_transactions t
    on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
  where t.status='posted' and a.opening_balance_line_id is not null
  group by a.organization_id,a.opening_balance_line_id
) a on a.organization_id=l.organization_id and a.opening_balance_line_id=l.id
where b.status='posted' and l.line_type in ('receivable','payable') and l.party_id is not null;

grant select on public.oday_party_open_items to authenticated;
