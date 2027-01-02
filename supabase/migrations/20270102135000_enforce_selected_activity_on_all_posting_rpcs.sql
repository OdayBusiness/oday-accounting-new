CREATE OR REPLACE FUNCTION public.oday_pay_payroll_run(p_payroll_run_id uuid, p_cash_account_id uuid, p_amount numeric, p_payment_date date, p_description text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_run public.payroll_runs%rowtype;
  v_settings public.organization_settings%rowtype;
  v_cash_account uuid;
  v_period_id uuid;
  v_paid numeric(20,6);
  v_outstanding numeric(20,6);
  v_payment_id uuid:=gen_random_uuid();
  v_entry_id uuid;
  v_base_currency char(3);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'Payment amount must be greater than zero'; end if;
  if p_payment_date is null then raise exception 'Payment date is required'; end if;

  select * into v_run from public.payroll_runs where id=p_payroll_run_id for update;
  if not found then raise exception 'Payroll run not found'; end if;
  if not public.oday_has_org_role(v_run.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_run.organization_id, 'payroll') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_run.organization_id,v_run.branch_id) then raise exception 'Payroll run belongs to another activity'; end if;  if v_run.status<>'posted' then raise exception 'Only posted payroll runs can be paid'; end if;

  select * into v_settings from public.organization_settings where organization_id = v_run.organization_id and activity_type_id = public.oday_current_activity_id(v_run.organization_id);
  if not found or v_settings.payroll_payable_account_id is null then raise exception 'Payroll payable account is not configured'; end if;
  v_base_currency:=v_settings.base_currency;

  select account_id into v_cash_account from public.cash_accounts
  where id=p_cash_account_id and organization_id=v_run.organization_id and branch_id=v_run.branch_id and is_active;
  if v_cash_account is null then raise exception 'Select an active cash or bank account'; end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_run.organization_id and activity_type_id = public.oday_current_activity_id(v_run.organization_id) and status='open'
    and p_payment_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for payroll payment date'; end if;

  select coalesce(sum(amount),0) into v_paid
  from public.payroll_run_payments
  where organization_id=v_run.organization_id and payroll_run_id=v_run.id;
  v_outstanding:=round(v_run.total_net-v_paid,6);
  if p_amount>v_outstanding+0.00001 then
    raise exception 'Payroll payment exceeds outstanding net salaries: outstanding %',v_outstanding;
  end if;

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_run.organization_id,v_run.branch_id,v_period_id,p_payment_date,
    'PAYROLL-PAY-'||v_payment_id::text,'payroll_payment',v_payment_id,
    coalesce(nullif(btrim(p_description),''),'Payroll payment for run '||v_run.id::text),
    v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,1,v_settings.payroll_payable_account_id,'Settle payroll payable',p_amount,0);

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,2,v_cash_account,'Payroll cash payment',0,p_amount);

  perform public.oday_post_journal_entry(v_entry_id);

  insert into public.cash_transactions(
    organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
    reference,description,journal_entry_id,created_by,counter_account_id,currency_code,exchange_rate,status
  ) values (
    v_run.organization_id,v_run.branch_id,p_cash_account_id,p_payment_date,'payment',
    p_amount,'PAYROLL-PAY-'||v_payment_id::text,
    coalesce(nullif(btrim(p_description),''),'Payroll payment'),v_entry_id,auth.uid(),
    v_settings.payroll_payable_account_id,v_base_currency,1,'posted'
  );

  insert into public.payroll_run_payments(
    id,organization_id,payroll_run_id,cash_transaction_id,payment_date,amount,journal_entry_id,created_by
  ) select v_payment_id,v_run.organization_id,v_run.id,t.id,p_payment_date,p_amount,v_entry_id,auth.uid()
    from public.cash_transactions t
    where t.organization_id=v_run.organization_id and t.journal_entry_id=v_entry_id;

  return v_payment_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_allocated_cash_transaction(p_transaction_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if not public.oday_has_module_access(v_tx.organization_id, 'cash') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_tx.organization_id,v_tx.branch_id) then raise exception 'Cash settlement belongs to another activity'; end if;  if v_tx.status<>'draft' then raise exception 'Only draft cash transactions can be posted'; end if;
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

  select * into v_settings from public.organization_settings where organization_id = v_tx.organization_id and activity_type_id = public.oday_current_activity_id(v_tx.organization_id);
  if not found then raise exception 'Organization accounting settings are missing'; end if;
  v_base_currency:=v_settings.base_currency;

  if btrim(v_tx.currency_code::text)=btrim(v_base_currency::text) then
    if v_tx.exchange_rate<>1 then raise exception 'Base currency transaction must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_tx.organization_id and activity_type_id=public.oday_current_activity_id(v_tx.organization_id) and currency_code=v_tx.currency_code and rate_date=v_tx.transaction_date;
    if v_expected_rate is null or v_expected_rate<>v_tx.exchange_rate then
      raise exception 'Cash transaction exchange rate is missing or not approved';
    end if;
  end if;

  select ca.account_id into v_cash_account from public.cash_accounts ca
  where ca.id=v_tx.cash_account_id and ca.organization_id=v_tx.organization_id and ca.is_active;
  if v_cash_account is null then raise exception 'Cash or bank account is inactive or missing'; end if;

  if v_tx.transaction_type='receipt' then
    select coalesce(p.receivable_account_id,(select id from public.chart_of_accounts
      where organization_id=v_tx.organization_id and activity_type_id=public.oday_current_activity_id(v_tx.organization_id) and account_code='1200' and is_active and not is_group))
    into v_counter_account
    from public.parties p where p.id=v_tx.party_id and p.organization_id=v_tx.organization_id
      and p.is_active and p.party_type in ('customer','both');
    if v_counter_account is null then raise exception 'Customer receivable account is not configured'; end if;
  else
    select coalesce(p.payable_account_id,(select id from public.chart_of_accounts
      where organization_id=v_tx.organization_id and activity_type_id=public.oday_current_activity_id(v_tx.organization_id) and account_code='2110' and is_active and not is_group))
    into v_counter_account
    from public.parties p where p.id=v_tx.party_id and p.organization_id=v_tx.organization_id
      and p.is_active and p.party_type in ('supplier','both');
    if v_counter_account is null then raise exception 'Supplier payable account is not configured'; end if;
  end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_tx.organization_id and activity_type_id = public.oday_current_activity_id(v_tx.organization_id) and status='open'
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

  if v_allocated=0 then raise exception 'Add at least one valid source allocation before posting this settlement'; end if;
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

CREATE OR REPLACE FUNCTION public.oday_post_cash_transaction(p_transaction_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tx public.cash_transactions%rowtype;
  v_cash_account uuid;
  v_counter_account uuid;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
  v_period_id uuid;
  v_entry_id uuid;
  v_amount numeric(20,6);
  v_party_account uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_tx from public.cash_transactions where id=p_transaction_id for update;
  if not found then raise exception 'Cash transaction not found'; end if;
  if not public.oday_has_org_role(v_tx.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_tx.organization_id, 'cash') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_tx.organization_id,v_tx.branch_id) then raise exception 'Cash transaction belongs to another activity'; end if;  if v_tx.status<>'draft' then raise exception 'Only draft cash transactions can be posted'; end if;
  if v_tx.transaction_type not in ('receipt','payment') then raise exception 'Use the dedicated transfer workflow for cash transfers'; end if;

  select ca.account_id into v_cash_account from public.cash_accounts ca
  where ca.id=v_tx.cash_account_id and ca.organization_id=v_tx.organization_id and ca.is_active;
  if v_cash_account is null then raise exception 'Cash or bank account is inactive or missing'; end if;

  v_counter_account:=v_tx.counter_account_id;
  if v_tx.party_id is not null then
    select case when v_tx.transaction_type='receipt' then p.receivable_account_id else p.payable_account_id end
    into v_party_account from public.parties p
    where p.id=v_tx.party_id and p.organization_id=v_tx.organization_id and p.is_active
      and ((v_tx.transaction_type='receipt' and p.party_type in ('customer','both'))
        or (v_tx.transaction_type='payment' and p.party_type in ('supplier','both')));
    if v_party_account is null then raise exception 'Party does not have the required customer or supplier control account'; end if;
    if v_counter_account is null then
      v_counter_account:=v_party_account;
    elsif v_counter_account<>v_party_account then
      raise exception 'Party settlement must use the party control account';
    end if;
  end if;
  if v_counter_account is null or not exists (
    select 1 from public.chart_of_accounts ca where ca.id=v_counter_account
      and ca.organization_id=v_tx.organization_id and ca.is_active and not ca.is_group
  ) then raise exception 'A valid counter account or linked party account is required'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id = v_tx.organization_id and activity_type_id = public.oday_current_activity_id(v_tx.organization_id);
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;
  if btrim(v_tx.currency_code::text)=btrim(v_base_currency::text) then
    if v_tx.exchange_rate<>1 then raise exception 'Base currency transaction must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_tx.organization_id and activity_type_id=public.oday_current_activity_id(v_tx.organization_id) and currency_code=v_tx.currency_code and rate_date=v_tx.transaction_date;
    if v_expected_rate is null or v_expected_rate<>v_tx.exchange_rate then raise exception 'Cash transaction exchange rate is missing or not approved'; end if;
  end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_tx.organization_id and activity_type_id = public.oday_current_activity_id(v_tx.organization_id) and status='open'
    and v_tx.transaction_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for cash transaction date'; end if;

  v_amount:=round(v_tx.amount*v_tx.exchange_rate,6);
  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_tx.organization_id,v_tx.branch_id,v_period_id,v_tx.transaction_date,
    coalesce(v_tx.reference,'CASH-'||v_tx.id::text),'cash_transaction',v_tx.id,
    v_tx.description,v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  if v_tx.transaction_type='receipt' then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,1,v_cash_account,v_tx.description,v_amount,0,v_tx.party_id);
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,2,v_counter_account,v_tx.description,0,v_amount,v_tx.party_id);
  else
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,1,v_counter_account,v_tx.description,v_amount,0,v_tx.party_id);
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_tx.organization_id,v_entry_id,2,v_cash_account,v_tx.description,0,v_amount,v_tx.party_id);
  end if;

  perform public.oday_post_journal_entry(v_entry_id);
  update public.cash_transactions set status='posted',journal_entry_id=v_entry_id,counter_account_id=v_counter_account where id=v_tx.id;
  return v_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_expense(p_expense_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_exp public.expenses%rowtype;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
  v_period_id uuid;
  v_credit_account uuid;
  v_cash_account uuid;
  v_entry_id uuid;
  v_amount numeric(20,6);
  v_tax numeric(20,6);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_exp from public.expenses where id=p_expense_id for update;
  if not found then raise exception 'Expense not found'; end if;
  if not public.oday_has_org_role(v_exp.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_exp.organization_id, 'expenses') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_exp.organization_id,v_exp.branch_id) then raise exception 'Expense belongs to another activity'; end if;  if v_exp.status<>'draft' then raise exception 'Only draft expenses can be posted'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id = v_exp.organization_id and activity_type_id = public.oday_current_activity_id(v_exp.organization_id);
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;
  if btrim(v_exp.currency_code::text)=btrim(v_base_currency::text) then
    if v_exp.exchange_rate<>1 then raise exception 'Base currency expense must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_exp.organization_id and activity_type_id=public.oday_current_activity_id(v_exp.organization_id) and currency_code=v_exp.currency_code and rate_date=v_exp.expense_date;
    if v_expected_rate is null or v_expected_rate<>v_exp.exchange_rate then raise exception 'Expense exchange rate is missing or not approved'; end if;
  end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_exp.organization_id and activity_type_id = public.oday_current_activity_id(v_exp.organization_id) and status='open'
    and v_exp.expense_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for expense date'; end if;

  if not exists (
    select 1 from public.chart_of_accounts ca where ca.id=v_exp.expense_account_id
      and ca.organization_id=v_exp.organization_id and ca.account_type='expense' and ca.is_active and not ca.is_group
  ) then raise exception 'Expense account must be an active posting expense account'; end if;

  if v_exp.tax_amount>0 and (v_exp.tax_account_id is null or not exists (
    select 1 from public.chart_of_accounts ca where ca.id=v_exp.tax_account_id
      and ca.organization_id=v_exp.organization_id and ca.account_type='asset' and ca.normal_balance='debit' and ca.is_active and not ca.is_group
  )) then raise exception 'Tax amount requires an active input-tax asset account'; end if;

  if v_exp.cash_account_id is not null then
    select ca.account_id into v_cash_account from public.cash_accounts ca
    where ca.id=v_exp.cash_account_id and ca.organization_id=v_exp.organization_id and ca.is_active;
    if v_cash_account is null then raise exception 'Expense cash account is inactive or missing'; end if;
    v_credit_account:=v_cash_account;
  else
    if v_exp.party_id is null then raise exception 'Credit expense requires a supplier'; end if;
    select p.payable_account_id into v_credit_account from public.parties p
    where p.id=v_exp.party_id and p.organization_id=v_exp.organization_id and p.is_active
      and p.party_type in ('supplier','both');
    if v_credit_account is null then
      select id into v_credit_account from public.chart_of_accounts
      where organization_id=v_exp.organization_id and activity_type_id=public.oday_current_activity_id(v_exp.organization_id) and account_code='2110' and is_active and not is_group;
    end if;
    if v_credit_account is null then raise exception 'Supplier payable account is not configured'; end if;
  end if;

  v_amount:=round(v_exp.amount*v_exp.exchange_rate,6);
  v_tax:=round(v_exp.tax_amount*v_exp.exchange_rate,6);
  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_exp.organization_id,v_exp.branch_id,v_period_id,v_exp.expense_date,
    'EXP-'||v_exp.expense_number::text,'expense',v_exp.id,v_exp.description,
    v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
  values(v_exp.organization_id,v_entry_id,1,v_exp.expense_account_id,v_exp.description,v_amount,0,v_exp.party_id);

  if v_tax>0 then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_exp.organization_id,v_entry_id,2,v_exp.tax_account_id,'Recoverable tax on expense',v_tax,0,v_exp.party_id);
  end if;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
  values(v_exp.organization_id,v_entry_id,case when v_tax>0 then 3 else 2 end,v_credit_account,
    v_exp.description,0,v_amount+v_tax,v_exp.party_id);

  perform public.oday_post_journal_entry(v_entry_id);

  if v_exp.cash_account_id is not null then
    insert into public.cash_transactions(
      organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
      party_id,reference,description,journal_entry_id,created_by,counter_account_id,
      currency_code,exchange_rate,status
    ) values (
      v_exp.organization_id,v_exp.branch_id,v_exp.cash_account_id,v_exp.expense_date,'payment',
      v_exp.amount+v_exp.tax_amount,v_exp.party_id,'EXP-'||v_exp.expense_number::text,
      v_exp.description,v_entry_id,auth.uid(),v_exp.expense_account_id,
      v_exp.currency_code,v_exp.exchange_rate,'posted'
    );
  end if;

  update public.expenses set status='posted',journal_entry_id=v_entry_id where id=v_exp.id;
  return v_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_inventory_adjustment(p_adjustment_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if not public.oday_has_module_access(v_adjustment.organization_id, 'inventory') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_adjustment.organization_id,v_adjustment.branch_id) then raise exception 'Inventory adjustment belongs to another activity'; end if;  if v_adjustment.status<>'draft' then raise exception 'Only draft inventory adjustments can be posted'; end if;
  if not exists (select 1 from public.warehouses where id=v_adjustment.warehouse_id and organization_id=v_adjustment.organization_id and is_active) then raise exception 'Adjustment warehouse must be active'; end if;

  select * into v_settings from public.organization_settings where organization_id = v_adjustment.organization_id and activity_type_id = public.oday_current_activity_id(v_adjustment.organization_id);
  if not found or v_settings.inventory_adjustment_account_id is null then
    raise exception 'Configure the inventory adjustment account before posting';
  end if;
  select id into v_period_id from public.fiscal_periods where organization_id = v_adjustment.organization_id and activity_type_id = public.oday_current_activity_id(v_adjustment.organization_id) and status='open'
    and v_adjustment.adjustment_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for inventory adjustment date'; end if;

  insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by)
  values(v_adjustment.organization_id,v_adjustment.branch_id,v_period_id,v_adjustment.adjustment_date,
    'ADJ-'||v_adjustment.adjustment_number::text,'inventory_adjustment',v_adjustment.id,
    v_adjustment.reason,v_settings.base_currency,1,'draft',auth.uid())
  returning id into v_entry_id;

  for v_line in
    select l.*,p.product_type,p.inventory_account_id,p.is_active
    from public.inventory_adjustment_lines l
    join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    where l.organization_id=v_adjustment.organization_id and l.adjustment_id=v_adjustment.id
    order by l.line_number
  loop
    v_count:=v_count+1;
    if not v_line.is_active or v_line.product_type not in ('stock','manufactured') then raise exception 'Only active stock or manufactured products can be adjusted'; end if;
    perform pg_advisory_xact_lock(hashtextextended(v_adjustment.organization_id::text||':'||v_adjustment.warehouse_id::text||':'||v_line.product_id::text,0));
    select coalesce(sum(quantity_in-quantity_out),0),
      case when sum(quantity_in-quantity_out)>0
        then greatest(sum(quantity_in*unit_cost)-sum(quantity_out*unit_cost),0)/sum(quantity_in-quantity_out)
        else 0 end
    into v_qty,v_avg_cost
    from public.inventory_movements
    where organization_id=v_adjustment.organization_id and warehouse_id=v_adjustment.warehouse_id and product_id=v_line.product_id;

    v_inventory_account:=coalesce(v_line.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_adjustment.organization_id and activity_type_id=public.oday_current_activity_id(v_adjustment.organization_id) and account_code='1300' and is_active and not is_group));
    if v_inventory_account is null then raise exception 'Product inventory account is not configured'; end if;

    if v_line.direction='decrease' then
      if v_qty<v_line.quantity then raise exception 'Insufficient stock for adjustment of product %',v_line.product_id; end if;
      if v_avg_cost<=0 then raise exception 'Cannot value a stock decrease with zero or missing weighted-average cost'; end if;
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

CREATE OR REPLACE FUNCTION public.oday_post_journal_entry(p_entry_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_entry public.journal_entries%rowtype;
  v_debit numeric(20,6);
  v_credit numeric(20,6);
  v_lines integer;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select * into v_entry
  from public.journal_entries
  where id = p_entry_id
  for update;

  if not found then
    raise exception 'Journal entry not found';
  end if;

  if not public.oday_has_org_role(v_entry.organization_id, array['owner','admin','accountant']::text[]) then
    raise exception 'Access denied';
  end if;
  if not public.oday_has_module_access(v_entry.organization_id, 'journal_entries') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_entry.organization_id,v_entry.branch_id) then raise exception 'Journal entry belongs to another activity'; end if;
  if v_entry.status <> 'draft' then
    raise exception 'Only draft entries can be posted';
  end if;

  select os.base_currency into v_base_currency
  from public.organization_settings os
  where os.organization_id = v_entry.organization_id and os.activity_type_id = public.oday_current_activity_id(v_entry.organization_id);

  if v_base_currency is null then
    raise exception 'Organization base currency is not configured';
  end if;

  if v_entry.exchange_rate <= 0 then
    raise exception 'Exchange rate must be greater than zero';
  end if;

  if btrim(v_entry.currency_code::text) = btrim(v_base_currency::text) then
    if v_entry.exchange_rate <> 1 then
      raise exception 'Base-currency journal entries must use exchange rate 1';
    end if;
  else
    select cr.rate_to_base into v_expected_rate
    from public.organization_currency_rates cr
    where cr.organization_id = v_entry.organization_id
      and cr.activity_type_id = public.oday_current_activity_id(v_entry.organization_id)
      and cr.currency_code = v_entry.currency_code
      and cr.rate_date = v_entry.entry_date;

    if v_expected_rate is null then
      raise exception 'No exchange rate configured for this currency and journal date';
    end if;

    if v_entry.exchange_rate <> v_expected_rate then
      raise exception 'Journal exchange rate does not match the approved daily rate';
    end if;
  end if;

  if v_entry.fiscal_period_id is null then
    raise exception 'A fiscal period is required before posting';
  end if;

  if not exists (
    select 1 from public.fiscal_periods fp
    where fp.id = v_entry.fiscal_period_id
      and fp.organization_id = v_entry.organization_id and fp.activity_type_id = public.oday_current_activity_id(v_entry.organization_id)
      and fp.status = 'open'
      and v_entry.entry_date between fp.starts_on and fp.ends_on
  ) then
    raise exception 'Fiscal period is closed or date is outside the period';
  end if;

  select count(*), coalesce(sum(debit),0), coalesce(sum(credit),0)
  into v_lines, v_debit, v_credit
  from public.journal_lines
  where organization_id = v_entry.organization_id
    and journal_entry_id = v_entry.id;

  if v_lines < 2 then
    raise exception 'A journal entry requires at least two lines';
  end if;

  if v_debit <= 0 or v_debit <> v_credit then
    raise exception 'Journal entry is not balanced';
  end if;

  if exists (
    select 1
    from public.journal_lines jl
    join public.chart_of_accounts ca
      on ca.organization_id = jl.organization_id and ca.id = jl.account_id and ca.activity_type_id = public.oday_current_activity_id(v_entry.organization_id)
    where jl.organization_id = v_entry.organization_id
      and jl.journal_entry_id = v_entry.id
      and (ca.is_active = false or ca.is_group = true or ca.allow_manual_entries = false)
  ) then
    raise exception 'Entry contains an inactive or non-postable account';
  end if;

  update public.journal_entries
  set status = 'posted',
      total_debit = v_debit,
      total_credit = v_credit,
      posted_by = auth.uid(),
      posted_at = now()
  where id = v_entry.id;

  insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
  values (
    v_entry.organization_id,
    auth.uid(),
    'journal_entry_posted',
    'journal_entry',
    v_entry.id::text,
    jsonb_build_object(
      'debit',v_debit,
      'credit',v_credit,
      'entry_date',v_entry.entry_date,
      'currency_code',v_entry.currency_code,
      'exchange_rate',v_entry.exchange_rate
    )
  );

  return v_entry.id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_payroll_run(p_payroll_run_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_run public.payroll_runs%rowtype;
  v_settings public.organization_settings%rowtype;
  v_base_currency char(3);
  v_period_id uuid;
  v_entry_id uuid;
  v_gross numeric(20,6);
  v_deductions numeric(20,6);
  v_net numeric(20,6);
  v_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_run from public.payroll_runs where id=p_payroll_run_id for update;
  if not found then raise exception 'Payroll run not found'; end if;
  if not public.oday_has_org_role(v_run.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_run.organization_id, 'payroll') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_run.organization_id,v_run.branch_id) then raise exception 'Payroll run belongs to another activity'; end if;  if v_run.status<>'draft' then raise exception 'Only draft payroll runs can be posted'; end if;

  select * into v_settings from public.organization_settings where organization_id = v_run.organization_id and activity_type_id = public.oday_current_activity_id(v_run.organization_id);
  if not found then raise exception 'Organization accounting settings are missing'; end if;
  if v_settings.payroll_expense_account_id is null or v_settings.payroll_payable_account_id is null then
    raise exception 'Configure payroll expense and salary payable accounts before posting payroll';
  end if;

  if v_run.period_end<v_run.period_start then raise exception 'Invalid payroll period'; end if;
  select id into v_period_id from public.fiscal_periods where organization_id = v_run.organization_id and activity_type_id = public.oday_current_activity_id(v_run.organization_id) and status='open'
    and v_run.period_end between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for payroll end date'; end if;

  select count(*),coalesce(sum(gross_pay),0),coalesce(sum(deductions),0),coalesce(sum(net_pay),0)
  into v_count,v_gross,v_deductions,v_net
  from public.payroll_items
  where organization_id=v_run.organization_id and payroll_run_id=v_run.id;

  if v_count=0 then raise exception 'Payroll run must contain at least one employee'; end if;
  if v_gross<=0 or v_net<0 or round(v_gross-v_deductions,6)<>v_net then
    raise exception 'Payroll totals are invalid or unbalanced';
  end if;
  if abs(v_run.total_gross-v_gross)>0.00001 or abs(v_run.total_deductions-v_deductions)>0.00001
    or abs(v_run.total_net-v_net)>0.00001 then
    raise exception 'Payroll run totals do not match payroll item totals';
  end if;
  if v_deductions>0 and v_settings.payroll_deductions_account_id is null then
    raise exception 'Configure the payroll deductions payable account';
  end if;

  if not exists (
    select 1 from public.chart_of_accounts ca
    where ca.id=v_settings.payroll_expense_account_id and ca.organization_id=v_run.organization_id
      and ca.is_active and not ca.is_group
  ) or not exists (
    select 1 from public.chart_of_accounts ca
    where ca.id=v_settings.payroll_payable_account_id and ca.organization_id=v_run.organization_id
      and ca.is_active and not ca.is_group
  ) then raise exception 'Payroll ledger accounts must be active posting accounts'; end if;

  if v_deductions>0 and not exists (
    select 1 from public.chart_of_accounts ca
    where ca.id=v_settings.payroll_deductions_account_id and ca.organization_id=v_run.organization_id
      and ca.is_active and not ca.is_group
  ) then raise exception 'Payroll deductions account must be an active posting account'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id = v_run.organization_id and activity_type_id = public.oday_current_activity_id(v_run.organization_id);

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_run.organization_id,v_run.branch_id,v_period_id,v_run.period_end,
    'PAY-'||v_run.id::text,'payroll',v_run.id,
    'Payroll for '||v_run.period_start::text||' to '||v_run.period_end::text,
    v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,1,v_settings.payroll_expense_account_id,'Gross payroll expense',v_gross,0);

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,2,v_settings.payroll_payable_account_id,'Net salaries payable',0,v_net);

  if v_deductions>0 then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_run.organization_id,v_entry_id,3,v_settings.payroll_deductions_account_id,'Payroll deductions payable',0,v_deductions);
  end if;

  perform public.oday_post_journal_entry(v_entry_id);
  update public.payroll_runs set status='posted',journal_entry_id=v_entry_id,
    total_gross=v_gross,total_deductions=v_deductions,total_net=v_net
  where id=v_run.id;
  return v_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_purchase_bill(p_bill_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_bill public.purchase_bills%rowtype;
  v_period_id uuid;
  v_payable_account uuid;
  v_cash_account uuid;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
  v_entry_id uuid;
  v_line record;
  v_line_count integer := 0;
  v_subtotal numeric(20,6) := 0;
  v_discount numeric(20,6) := 0;
  v_tax numeric(20,6) := 0;
  v_grand numeric(20,6) := 0;
  v_inventory_value numeric(20,6) := 0;
  v_recoverable_tax numeric(20,6) := 0;
  v_nonrecoverable_tax numeric(20,6) := 0;
  v_tax_amount numeric(20,6);
  v_net numeric(20,6);
  v_cost numeric(20,6);
  v_account uuid;
  v_line_no integer := 1;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into v_bill from public.purchase_bills where id=p_bill_id for update;
  if not found then raise exception 'Purchase bill not found'; end if;
  if not public.oday_has_org_role(v_bill.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_bill.organization_id, 'purchases') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_bill.organization_id,v_bill.branch_id) then raise exception 'Purchase document belongs to another activity'; end if;  if v_bill.status <> 'draft' then raise exception 'Only draft purchase bills can be posted'; end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_bill.organization_id and activity_type_id = public.oday_current_activity_id(v_bill.organization_id) and status='open'
    and v_bill.bill_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for purchase bill date'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id = v_bill.organization_id and activity_type_id = public.oday_current_activity_id(v_bill.organization_id);
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;

  if btrim(v_bill.currency_code::text)=btrim(v_base_currency::text) then
    if v_bill.exchange_rate<>1 then raise exception 'Base-currency bills must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_bill.organization_id and activity_type_id=public.oday_current_activity_id(v_bill.organization_id) and currency_code=v_bill.currency_code and rate_date=v_bill.bill_date;
    if v_expected_rate is null or v_expected_rate<>v_bill.exchange_rate then raise exception 'Purchase bill exchange rate is missing or not approved'; end if;
  end if;

  select payable_account_id into v_payable_account from public.parties
  where id=v_bill.supplier_id and organization_id=v_bill.organization_id and is_active
    and party_type in ('supplier','both');
  if v_payable_account is null then
    select id into v_payable_account from public.chart_of_accounts
    where organization_id=v_bill.organization_id and activity_type_id=public.oday_current_activity_id(v_bill.organization_id) and account_code='2110' and is_active and not is_group;
  end if;
  if v_bill.payment_terms='credit' and v_payable_account is null then raise exception 'Supplier payable account is not configured'; end if;

  if v_bill.payment_terms='cash' then
    select ca.account_id into v_cash_account from public.cash_accounts ca
    where ca.id=v_bill.cash_account_id and ca.organization_id=v_bill.organization_id and ca.is_active;
    if v_cash_account is null then raise exception 'Select an active cash or bank account for this cash purchase'; end if;
  end if;

  for v_line in
    select l.*, p.inventory_account_id, p.product_type, tc.rate as configured_tax_rate,
           tc.is_recoverable, tc.is_inclusive, tc.purchase_tax_account_id,
           tc.is_active as tax_is_active, tc.effective_from, tc.effective_to
    from public.purchase_bill_lines l
    join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    left join public.tax_codes tc on tc.id=l.tax_code_id and tc.organization_id=l.organization_id
    where l.organization_id=v_bill.organization_id and l.bill_id=v_bill.id
    order by l.line_number
  loop
    v_line_count := v_line_count+1;
    if v_line.quantity<=0 or v_line.unit_cost<0 or v_line.discount<0 or v_line.discount>v_line.quantity*v_line.unit_cost then
      raise exception 'Invalid purchase line quantity, cost, or discount';
    end if;
    if v_line.product_type not in ('stock','manufactured') then raise exception 'Purchase bill inventory line must reference a stock or manufactured product'; end if;
    if v_line.warehouse_id is null or not exists (
      select 1 from public.warehouses w where w.id=v_line.warehouse_id and w.organization_id=v_bill.organization_id and w.is_active
    ) then raise exception 'Every stock purchase line requires an active warehouse'; end if;

    v_net := round(v_line.quantity*v_line.unit_cost-v_line.discount,6);
    v_tax_amount := round(v_net*v_line.tax_rate/100,6);
    if v_line.tax_rate>0 then
      if v_line.tax_code_id is null or v_line.configured_tax_rate is null or v_line.configured_tax_rate<>v_line.tax_rate
         or v_line.is_inclusive or not coalesce(v_line.tax_is_active,false)
         or v_bill.bill_date < v_line.effective_from
         or (v_line.effective_to is not null and v_bill.bill_date > v_line.effective_to)
         then raise exception 'Purchase tax code is inactive, out of date, mismatched, or inclusive'; end if;
      if v_line.is_recoverable and v_line.tax_account_id is null then raise exception 'Recoverable purchase tax requires a configured tax account'; end if;
      if v_line.is_recoverable then v_recoverable_tax:=v_recoverable_tax+v_tax_amount;
      else v_nonrecoverable_tax:=v_nonrecoverable_tax+v_tax_amount; end if;
    elsif v_line.tax_code_id is not null then
      if v_line.configured_tax_rate<>0 then raise exception 'Purchase line tax rate does not match its tax code'; end if;
    end if;
    if abs(v_line.line_total-v_net)>0.00001 then raise exception 'Purchase line total must equal quantity times unit cost less line discount'; end if;

    v_subtotal:=v_subtotal+v_line.quantity*v_line.unit_cost;
    v_discount:=v_discount+v_line.discount;
    v_tax:=v_tax+v_tax_amount;
    v_grand:=v_grand+v_net+v_tax_amount;
    v_cost:=round((v_net + case when coalesce(v_line.is_recoverable,false) then 0 else v_tax_amount end)*v_bill.exchange_rate,6);
    v_inventory_value:=v_inventory_value+v_cost;

    select coalesce(v_line.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_bill.organization_id and activity_type_id=public.oday_current_activity_id(v_bill.organization_id) and account_code='1300' and is_active and not is_group))
    into v_account;
    if v_account is null then raise exception 'Product inventory account or default account 1300 is not configured'; end if;

    insert into public.inventory_movements(
      organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
      quantity_in,quantity_out,unit_cost,source_module,source_id,created_by
    ) values (
      v_bill.organization_id,v_bill.branch_id,v_line.warehouse_id,v_line.product_id,
      v_bill.bill_date::timestamptz,'purchase',v_line.quantity,0,
      case when v_line.quantity>0 then v_cost/v_line.quantity else 0 end,
      'purchase_bill',v_bill.id,auth.uid()
    );
  end loop;

  if v_line_count=0 then raise exception 'Purchase bill must contain at least one line'; end if;
  if abs(v_bill.subtotal-v_subtotal)>0.00001 or abs(v_bill.discount_total-v_discount)>0.00001
     or abs(v_bill.tax_total-v_tax)>0.00001 or abs(v_bill.grand_total-v_grand)>0.00001 then
    raise exception 'Purchase bill header totals do not match calculated line totals';
  end if;

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_bill.organization_id,v_bill.branch_id,v_period_id,v_bill.bill_date,
    'PUR-'||v_bill.bill_number::text,'purchase_bill',v_bill.id,
    'Purchase bill '||v_bill.bill_number,v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  for v_line in
    select l.product_id, sum(round((l.quantity*l.unit_cost-l.discount +
      case when coalesce(tc.is_recoverable,false) then 0 else round((l.quantity*l.unit_cost-l.discount)*l.tax_rate/100,6) end)
      *v_bill.exchange_rate,6)) as amount,
      coalesce(p.inventory_account_id,(select id from public.chart_of_accounts where organization_id=v_bill.organization_id and activity_type_id=public.oday_current_activity_id(v_bill.organization_id) and account_code='1300' and is_active and not is_group)) as account_id
    from public.purchase_bill_lines l
    join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    left join public.tax_codes tc on tc.id=l.tax_code_id and tc.organization_id=l.organization_id
    where l.organization_id=v_bill.organization_id and l.bill_id=v_bill.id
    group by l.product_id,p.inventory_account_id
    order by l.product_id
  loop
    if v_line.amount>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_bill.organization_id,v_entry_id,v_line_no,v_line.account_id,'Inventory received',v_line.amount,0);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  for v_line in
    select tc.purchase_tax_account_id, sum(round((l.quantity*l.unit_cost-l.discount)*l.tax_rate/100*v_bill.exchange_rate,6)) as amount
    from public.purchase_bill_lines l join public.tax_codes tc
      on tc.id=l.tax_code_id and tc.organization_id=l.organization_id
    where l.organization_id=v_bill.organization_id and l.bill_id=v_bill.id
      and tc.is_recoverable and l.tax_rate>0
    group by tc.purchase_tax_account_id
  loop
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_bill.organization_id,v_entry_id,v_line_no,v_line.tax_account_id,'Recoverable purchase tax',v_line.amount,0);
    v_line_no:=v_line_no+1;
  end loop;

  if v_bill.payment_terms='credit' then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_bill.organization_id,v_entry_id,v_line_no,v_payable_account,'Supplier payable',0,round(v_grand*v_bill.exchange_rate,6),v_bill.supplier_id);
  else
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_bill.organization_id,v_entry_id,v_line_no,v_cash_account,'Cash purchase payment',0,round(v_grand*v_bill.exchange_rate,6));
  end if;

  perform public.oday_post_journal_entry(v_entry_id);

  if v_bill.payment_terms='cash' then
    insert into public.cash_transactions(
      organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
      party_id,reference,description,journal_entry_id,created_by
    ) values (
      v_bill.organization_id,v_bill.branch_id,v_bill.cash_account_id,v_bill.bill_date,'payment',
      round(v_grand*v_bill.exchange_rate,6),v_bill.supplier_id,'PUR-'||v_bill.bill_number::text,
      'Payment for purchase bill '||v_bill.bill_number,v_entry_id,auth.uid()
    );
  end if;

  update public.purchase_bills set status='posted',journal_entry_id=v_entry_id where id=v_bill.id;
  return v_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_purchase_return(p_return_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_return public.purchase_returns%rowtype;
  v_bill public.purchase_bills%rowtype;
  v_settings public.organization_settings%rowtype;
  v_period_id uuid;
  v_party_account uuid;
  v_cash_account uuid;
  v_entry_id uuid;
  v_line record;
  v_count integer:=0;
  v_subtotal numeric(20,6):=0;
  v_discount numeric(20,6):=0;
  v_tax numeric(20,6):=0;
  v_grand numeric(20,6):=0;
  v_tax_amount numeric(20,6);
  v_net numeric(20,6);
  v_stock_cost numeric(20,6):=0;
  v_recoverable_tax numeric(20,6):=0;
  v_line_stock_cost numeric(20,6);
  v_qty numeric(20,6);
  v_unit_cost numeric(20,6);
  v_variance numeric(20,6);
  v_line_no integer:=1;
  v_base_total numeric(20,6);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_return from public.purchase_returns where id=p_return_id for update;
  if not found then raise exception 'Purchase return not found'; end if;
  if not public.oday_has_org_role(v_return.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_return.organization_id, 'purchase_returns') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_return.organization_id,v_return.branch_id) then raise exception 'Purchase return belongs to another activity'; end if;  if v_return.status<>'draft' then raise exception 'Only draft purchase returns can be posted'; end if;

  select * into v_bill from public.purchase_bills
  where id=v_return.original_bill_id and organization_id=v_return.organization_id for update;
  if not found or v_bill.status not in ('posted','partially_paid','paid') then raise exception 'Return requires a posted original purchase bill'; end if;
  if v_return.supplier_id<>v_bill.supplier_id then raise exception 'Supplier must match the original purchase bill'; end if;
  if v_return.currency_code<>v_bill.currency_code or v_return.exchange_rate<>v_bill.exchange_rate then
    raise exception 'Purchase return currency and exchange rate must match the original purchase bill';
  end if;

  select * into v_settings from public.organization_settings where organization_id = v_return.organization_id and activity_type_id = public.oday_current_activity_id(v_return.organization_id);
  if not found or v_settings.base_currency is null then raise exception 'Organization accounting settings are missing'; end if;
  if v_settings.purchase_returns_account_id is null then raise exception 'Configure the purchase return price variance account before posting returns'; end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_return.organization_id and activity_type_id = public.oday_current_activity_id(v_return.organization_id) and status='open'
    and v_return.return_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for purchase return date'; end if;

  if v_return.refund_method='cash' then
    select account_id into v_cash_account from public.cash_accounts
    where id=v_return.cash_account_id and organization_id=v_return.organization_id and is_active;
    if v_cash_account is null then raise exception 'Select an active cash or bank account for the supplier refund'; end if;
  else
    select payable_account_id into v_party_account from public.parties
    where id=v_return.supplier_id and organization_id=v_return.organization_id and is_active
      and party_type in ('supplier','both');
    if v_party_account is null then
      select id into v_party_account from public.chart_of_accounts
      where organization_id=v_return.organization_id and activity_type_id=public.oday_current_activity_id(v_return.organization_id) and account_code='2110' and is_active and not is_group;
    end if;
    if v_party_account is null then raise exception 'Supplier payable account is not configured'; end if;
  end if;

  for v_line in
    select rl.*,bl.quantity original_quantity,bl.unit_cost original_unit_cost,bl.discount original_discount,
      bl.tax_rate original_tax_rate,bl.tax_code_id original_tax_code_id,bl.warehouse_id original_warehouse_id,
      p.inventory_account_id,tc.rate configured_tax_rate,tc.is_recoverable,tc.purchase_tax_account_id,
      tc.is_active tax_is_active,tc.effective_from,tc.effective_to
    from public.purchase_return_lines rl
    join public.purchase_bill_lines bl on bl.id=rl.original_bill_line_id and bl.organization_id=rl.organization_id and bl.bill_id=v_bill.id
    join public.products p on p.id=bl.product_id and p.organization_id=bl.organization_id
    left join public.tax_codes tc on tc.id=bl.tax_code_id and tc.organization_id=bl.organization_id
    where rl.organization_id=v_return.organization_id and rl.purchase_return_id=v_return.id
    order by rl.line_number
  loop
    v_count:=v_count+1;
    if v_line.product_id is distinct from (select product_id from public.purchase_bill_lines where id=v_line.original_bill_line_id)
      or v_line.warehouse_id is distinct from v_line.original_warehouse_id then raise exception 'Returned product and warehouse must match original purchase line'; end if;
    if v_line.unit_cost<>v_line.original_unit_cost or v_line.tax_rate<>v_line.original_tax_rate
      or v_line.tax_code_id is distinct from v_line.original_tax_code_id
      or abs(v_line.discount-round(v_line.quantity*v_line.original_discount/v_line.original_quantity,6))>0.00001 then
      raise exception 'Return cost, discount, and tax must follow the original purchase line';
    end if;
    if coalesce((select sum(x.quantity) from public.purchase_return_lines x
      join public.purchase_returns h on h.id=x.purchase_return_id and h.organization_id=x.organization_id
      where x.organization_id=v_return.organization_id and x.original_bill_line_id=v_line.original_bill_line_id
        and (h.status='posted' or h.id=v_return.id)),0) > v_line.original_quantity then
      raise exception 'Returned quantity exceeds the quantity purchased on the original bill';
    end if;

    v_net:=round(v_line.quantity*v_line.unit_cost-v_line.discount,6);
    v_tax_amount:=round(v_net*v_line.tax_rate/100,6);
    if abs(v_line.line_total-v_net)>0.00001 then raise exception 'Purchase return line total is incorrect'; end if;
    if v_line.tax_rate>0 and (v_line.tax_code_id is null or v_line.configured_tax_rate<>v_line.tax_rate
      or not coalesce(v_line.tax_is_active,false) or v_return.return_date<v_line.effective_from
      or (v_line.effective_to is not null and v_return.return_date>v_line.effective_to)) then
      raise exception 'Purchase return tax configuration is invalid for the return date';
    end if;

    v_subtotal:=v_subtotal+v_line.quantity*v_line.unit_cost;
    v_discount:=v_discount+v_line.discount;
    v_tax:=v_tax+v_tax_amount;
    v_grand:=v_grand+v_net+v_tax_amount;
    if coalesce(v_line.is_recoverable,false) then
      if v_line.tax_account_id is null then raise exception 'Recoverable purchase tax requires a configured tax account'; end if;
      v_recoverable_tax:=v_recoverable_tax+round(v_tax_amount*v_return.exchange_rate,6);
    end if;

    perform pg_advisory_xact_lock(hashtextextended(v_return.organization_id::text||':'||v_line.warehouse_id::text||':'||v_line.product_id::text,0));
    select coalesce(sum(quantity_in-quantity_out),0),
      case when sum(quantity_in-quantity_out)>0
        then greatest(sum(quantity_in*unit_cost)-sum(quantity_out*unit_cost),0)/sum(quantity_in-quantity_out)
        else 0 end
    into v_qty,v_unit_cost
    from public.inventory_movements
    where organization_id=v_return.organization_id and warehouse_id=v_line.warehouse_id and product_id=v_line.product_id;
    if v_qty<v_line.quantity then raise exception 'Insufficient stock to return product %: available %, requested %',v_line.product_id,v_qty,v_line.quantity; end if;
    v_line_stock_cost:=round(v_line.quantity*v_unit_cost,6);
    v_stock_cost:=v_stock_cost+v_line_stock_cost;

    insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
      quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
    values(v_return.organization_id,v_return.branch_id,v_line.warehouse_id,v_line.product_id,
      v_return.return_date::timestamptz,'purchase_return',0,v_line.quantity,v_unit_cost,
      'purchase_return',v_return.id,auth.uid());
  end loop;

  if v_count=0 then raise exception 'Purchase return must contain at least one line'; end if;
  if abs(v_return.subtotal-v_subtotal)>0.00001 or abs(v_return.discount_total-v_discount)>0.00001
    or abs(v_return.tax_total-v_tax)>0.00001 or abs(v_return.grand_total-v_grand)>0.00001 then
    raise exception 'Purchase return header totals do not match its lines';
  end if;

  insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by)
  values(v_return.organization_id,v_return.branch_id,v_period_id,v_return.return_date,
    'PRT-'||v_return.return_number::text,'purchase_return',v_return.id,
    'Purchase return '||v_return.return_number,v_settings.base_currency,1,'draft',auth.uid())
  returning id into v_entry_id;

  for v_line in
    select rl.product_id,p.inventory_account_id,
      sum(round(rl.quantity * coalesce((select sum(m.quantity_out*m.unit_cost)/nullif(sum(m.quantity_out),0)
        from public.inventory_movements m where m.organization_id=rl.organization_id
          and m.source_module='purchase_return' and m.source_id=v_return.id
          and m.product_id=rl.product_id and m.warehouse_id=rl.warehouse_id),0),6)) as amount
    from public.purchase_return_lines rl join public.products p on p.id=rl.product_id and p.organization_id=rl.organization_id
    where rl.organization_id=v_return.organization_id and rl.purchase_return_id=v_return.id
    group by rl.product_id,p.inventory_account_id
  loop
    if v_line.amount>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_return.organization_id,v_entry_id,v_line_no,
        coalesce(v_line.inventory_account_id,(select id from public.chart_of_accounts where organization_id=v_return.organization_id and activity_type_id=public.oday_current_activity_id(v_return.organization_id) and account_code='1300' and is_active and not is_group)),
        'Inventory removed for purchase return',0,v_line.amount);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  for v_line in
    select tc.purchase_tax_account_id,sum(round((rl.quantity*rl.unit_cost-rl.discount)*rl.tax_rate/100*v_return.exchange_rate,6)) amount
    from public.purchase_return_lines rl join public.tax_codes tc on tc.id=rl.tax_code_id and tc.organization_id=rl.organization_id
    where rl.organization_id=v_return.organization_id and rl.purchase_return_id=v_return.id
      and tc.is_recoverable and rl.tax_rate>0
    group by tc.purchase_tax_account_id
  loop
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_return.organization_id,v_entry_id,v_line_no,v_line.tax_account_id,'Reverse recoverable purchase tax',0,v_line.amount);
    v_line_no:=v_line_no+1;
  end loop;

  v_base_total:=round(v_grand*v_return.exchange_rate,6);
  v_variance:=round(v_base_total-v_recoverable_tax-v_stock_cost,6);
  if v_variance>0 then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_return.organization_id,v_entry_id,v_line_no,v_settings.purchase_returns_account_id,'Purchase return cost variance',0,v_variance);
    v_line_no:=v_line_no+1;
  elsif v_variance<0 then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_return.organization_id,v_entry_id,v_line_no,v_settings.purchase_returns_account_id,'Purchase return cost variance',abs(v_variance),0);
    v_line_no:=v_line_no+1;
  end if;

  if v_return.refund_method='cash' then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_return.organization_id,v_entry_id,v_line_no,v_cash_account,'Cash received for purchase return',v_base_total,0);
  else
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_return.organization_id,v_entry_id,v_line_no,v_party_account,'Supplier credit note',v_base_total,0,v_return.supplier_id);
  end if;

  perform public.oday_post_journal_entry(v_entry_id);

  if v_return.refund_method='cash' then
    insert into public.cash_transactions(organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
      party_id,reference,description,journal_entry_id,counter_account_id,currency_code,exchange_rate,status,created_by)
    values(v_return.organization_id,v_return.branch_id,v_return.cash_account_id,v_return.return_date,'receipt',
      v_base_total,v_return.supplier_id,'PRT-'||v_return.return_number::text,
      'Cash received for purchase return '||v_return.return_number,v_entry_id,v_settings.purchase_returns_account_id,
      v_settings.base_currency,1,'posted',auth.uid());
  end if;

  update public.purchase_returns set status='posted',journal_entry_id=v_entry_id where id=v_return.id;
  return v_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_sales_invoice(p_invoice_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_invoice public.sales_invoices%rowtype;
  v_period_id uuid;
  v_customer_account uuid;
  v_cash_account uuid;
  v_base_currency char(3);
  v_expected_rate numeric(20,10);
  v_entry_id uuid;
  v_line record;
  v_count integer:=0;
  v_subtotal numeric(20,6):=0;
  v_discount numeric(20,6):=0;
  v_tax numeric(20,6):=0;
  v_grand numeric(20,6):=0;
  v_cogs numeric(20,6):=0;
  v_unit_cost numeric(20,6);
  v_qty numeric(20,6);
  v_net numeric(20,6);
  v_tax_amount numeric(20,6);
  v_revenue_account uuid;
  v_inventory_account uuid;
  v_cogs_account uuid;
  v_tax_account uuid;
  v_line_no integer:=1;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into v_invoice from public.sales_invoices where id=p_invoice_id for update;
  if not found then raise exception 'Sales invoice not found'; end if;
  if not public.oday_has_org_role(v_invoice.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_invoice.organization_id, 'sales') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_invoice.organization_id,v_invoice.branch_id) then raise exception 'Sales document belongs to another activity'; end if;  if v_invoice.status<>'draft' then raise exception 'Only draft sales invoices can be posted'; end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_invoice.organization_id and activity_type_id = public.oday_current_activity_id(v_invoice.organization_id) and status='open'
    and v_invoice.invoice_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for sales invoice date'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id = v_invoice.organization_id and activity_type_id = public.oday_current_activity_id(v_invoice.organization_id);
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;

  if btrim(v_invoice.currency_code::text)=btrim(v_base_currency::text) then
    if v_invoice.exchange_rate<>1 then raise exception 'Base-currency invoices must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and currency_code=v_invoice.currency_code and rate_date=v_invoice.invoice_date;
    if v_expected_rate is null or v_expected_rate<>v_invoice.exchange_rate then raise exception 'Sales invoice exchange rate is missing or not approved'; end if;
  end if;

  if v_invoice.payment_terms='credit' then
    if v_invoice.customer_id is null then raise exception 'Credit sales require a customer'; end if;
    select receivable_account_id into v_customer_account from public.parties
    where id=v_invoice.customer_id and organization_id=v_invoice.organization_id and is_active
      and party_type in ('customer','both');
    if v_customer_account is null then
      select id into v_customer_account from public.chart_of_accounts
      where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='1200' and is_active and not is_group;
    end if;
    if v_customer_account is null then raise exception 'Customer receivable account is not configured'; end if;
  else
    select account_id into v_cash_account from public.cash_accounts
    where id=v_invoice.cash_account_id and organization_id=v_invoice.organization_id and is_active;
    if v_cash_account is null then raise exception 'Select an active cash, bank, or visa account for cash sales'; end if;
  end if;

  for v_line in
    select l.*,p.product_type,p.revenue_account_id,p.inventory_account_id,p.cogs_account_id,
      tc.rate as configured_tax_rate,tc.is_inclusive,tc.sales_tax_account_id,
      tc.is_active as tax_is_active,tc.effective_from,tc.effective_to
    from public.sales_invoice_lines l
    join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    left join public.tax_codes tc on tc.id=l.tax_code_id and tc.organization_id=l.organization_id
    where l.organization_id=v_invoice.organization_id and l.invoice_id=v_invoice.id
    order by l.line_number
  loop
    v_count:=v_count+1;
    if v_line.discount>v_line.quantity*v_line.unit_price then raise exception 'Sales line discount exceeds gross line value'; end if;
    if v_line.tax_rate>0 then
      if v_line.tax_code_id is null or v_line.configured_tax_rate is null or v_line.configured_tax_rate<>v_line.tax_rate
        or v_line.is_inclusive or v_line.tax_account_id is null or not coalesce(v_line.tax_is_active,false)
        or v_invoice.invoice_date < v_line.effective_from
        or (v_line.effective_to is not null and v_invoice.invoice_date > v_line.effective_to) then
        raise exception 'Sales tax code must be active, exclusive, rate-matched, and linked to a tax account';
      end if;
    elsif v_line.tax_code_id is not null and v_line.configured_tax_rate<>0 then
      raise exception 'Sales line tax rate does not match its tax code';
    end if;
    v_net:=round(v_line.quantity*v_line.unit_price-v_line.discount,6);
    v_tax_amount:=round(v_net*v_line.tax_rate/100,6);
    if abs(v_line.line_total-v_net)>0.00001 then raise exception 'Sales line total must equal quantity times unit price less line discount'; end if;
    v_subtotal:=v_subtotal+v_line.quantity*v_line.unit_price;
    v_discount:=v_discount+v_line.discount;
    v_tax:=v_tax+v_tax_amount;
    v_grand:=v_grand+v_net+v_tax_amount;

    if v_line.product_type in ('stock','manufactured') then
      if v_line.warehouse_id is null then raise exception 'Stock sales line requires a warehouse'; end if;
      perform pg_advisory_xact_lock(hashtextextended(v_invoice.organization_id::text||':'||v_line.warehouse_id::text||':'||v_line.product_id::text,0));
      select coalesce(sum(quantity_in-quantity_out),0),
             case when sum(quantity_in-quantity_out)>0
               then (sum(quantity_in*unit_cost)-sum(quantity_out*unit_cost))/sum(quantity_in-quantity_out)
               else 0 end
      into v_qty,v_unit_cost
      from public.inventory_movements
      where organization_id=v_invoice.organization_id and warehouse_id=v_line.warehouse_id and product_id=v_line.product_id;
      if v_qty<v_line.quantity and not exists (
        select 1 from public.organization_settings where organization_id = v_invoice.organization_id and activity_type_id = public.oday_current_activity_id(v_invoice.organization_id) and allow_negative_stock
      ) then raise exception 'Insufficient stock for product %: available %, requested %',v_line.product_id,v_qty,v_line.quantity; end if;
      if v_qty<=0 and v_line.quantity>0 and v_unit_cost<=0 then raise exception 'No valid moving-average cost exists for this stock item'; end if;
      v_cogs:=v_cogs+round(v_line.quantity*v_unit_cost,6);
      v_inventory_account:=coalesce(v_line.inventory_account_id,
        (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='1300' and is_active and not is_group));
      v_cogs_account:=coalesce(v_line.cogs_account_id,
        (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='5100' and is_active and not is_group));
      if v_inventory_account is null or v_cogs_account is null then raise exception 'Inventory or cost-of-goods-sold account is not configured'; end if;
      insert into public.inventory_movements(
        organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
        quantity_in,quantity_out,unit_cost,source_module,source_id,created_by
      ) values (
        v_invoice.organization_id,v_invoice.branch_id,v_line.warehouse_id,v_line.product_id,
        v_invoice.invoice_date::timestamptz,'sale',0,v_line.quantity,v_unit_cost,
        'sales_invoice',v_invoice.id,auth.uid()
      );
    end if;
  end loop;

  if v_count=0 then raise exception 'Sales invoice must contain at least one line'; end if;
  if abs(v_invoice.subtotal-v_subtotal)>0.00001 or abs(v_invoice.discount_total-v_discount)>0.00001
    or abs(v_invoice.tax_total-v_tax)>0.00001 or abs(v_invoice.grand_total-v_grand)>0.00001 then
    raise exception 'Sales invoice header totals do not match calculated line totals';
  end if;

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_invoice.organization_id,v_invoice.branch_id,v_period_id,v_invoice.invoice_date,
    'SAL-'||v_invoice.invoice_number::text,'sales_invoice',v_invoice.id,
    'Sales invoice '||v_invoice.invoice_number,v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  if v_invoice.payment_terms='credit' then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_invoice.organization_id,v_entry_id,v_line_no,v_customer_account,'Customer receivable',round(v_grand*v_invoice.exchange_rate,6),0,v_invoice.customer_id);
  else
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_invoice.organization_id,v_entry_id,v_line_no,v_cash_account,'Cash sales receipt',round(v_grand*v_invoice.exchange_rate,6),0);
  end if;
  v_line_no:=v_line_no+1;

  for v_line in
    select coalesce(p.revenue_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='4100' and is_active and not is_group)) account_id,
      sum(round((l.quantity*l.unit_price-l.discount)*v_invoice.exchange_rate,6)) amount
    from public.sales_invoice_lines l join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    where l.organization_id=v_invoice.organization_id and l.invoice_id=v_invoice.id
    group by coalesce(p.revenue_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='4100' and is_active and not is_group))
  loop
    if v_line.account_id is null then raise exception 'Sales revenue account is not configured'; end if;
    if v_line.amount>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_invoice.organization_id,v_entry_id,v_line_no,v_line.account_id,'Sales revenue',0,v_line.amount);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  for v_line in
    select tc.sales_tax_account_id,sum(round((l.quantity*l.unit_price-l.discount)*l.tax_rate/100*v_invoice.exchange_rate,6)) amount
    from public.sales_invoice_lines l join public.tax_codes tc
      on tc.id=l.tax_code_id and tc.organization_id=l.organization_id
    where l.organization_id=v_invoice.organization_id and l.invoice_id=v_invoice.id and l.tax_rate>0
    group by tc.sales_tax_account_id
  loop
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_invoice.organization_id,v_entry_id,v_line_no,v_line.tax_account_id,'Sales tax payable',0,v_line.amount);
    v_line_no:=v_line_no+1;
  end loop;

  for v_line in
    select coalesce(p.cogs_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='5100' and is_active and not is_group)) as account_id,
      sum(im.quantity_out*im.unit_cost) as amount
    from public.inventory_movements im
    join public.products p on p.id=im.product_id and p.organization_id=im.organization_id
    where im.organization_id=v_invoice.organization_id
      and im.source_module='sales_invoice' and im.source_id=v_invoice.id
    group by coalesce(p.cogs_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='5100' and is_active and not is_group))
  loop
    if v_line.account_id is null then raise exception 'Cost-of-goods-sold account is not configured'; end if;
    if v_line.amount>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_invoice.organization_id,v_entry_id,v_line_no,v_line.account_id,'Cost of goods sold',round(v_line.amount,6),0);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  for v_line in
    select coalesce(p.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='1300' and is_active and not is_group)) as account_id,
      sum(im.quantity_out*im.unit_cost) as amount
    from public.inventory_movements im
    join public.products p on p.id=im.product_id and p.organization_id=im.organization_id
    where im.organization_id=v_invoice.organization_id
      and im.source_module='sales_invoice' and im.source_id=v_invoice.id
    group by coalesce(p.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and account_code='1300' and is_active and not is_group))
  loop
    if v_line.account_id is null then raise exception 'Inventory account is not configured'; end if;
    if v_line.amount>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_invoice.organization_id,v_entry_id,v_line_no,v_line.account_id,'Inventory cost relieved',0,round(v_line.amount,6));
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  perform public.oday_post_journal_entry(v_entry_id);

  if v_invoice.payment_terms='cash' then
    insert into public.cash_transactions(
      organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
      party_id,reference,description,journal_entry_id,created_by
    ) values (
      v_invoice.organization_id,v_invoice.branch_id,v_invoice.cash_account_id,v_invoice.invoice_date,'receipt',
      round(v_grand*v_invoice.exchange_rate,6),v_invoice.customer_id,'SAL-'||v_invoice.invoice_number::text,
      'Receipt for sales invoice '||v_invoice.invoice_number,v_entry_id,auth.uid()
    );
  end if;

  update public.sales_invoices set status='posted',journal_entry_id=v_entry_id where id=v_invoice.id;
  return v_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_post_sales_return(p_return_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_return public.sales_returns%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_settings public.organization_settings%rowtype;
  v_period_id uuid;
  v_party_account uuid;
  v_cogs_account uuid;
  v_cash_account uuid;
  v_entry_id uuid;
  v_base_currency char(3);
  v_line record;
  v_count integer:=0;
  v_subtotal numeric(20,6):=0;
  v_discount numeric(20,6):=0;
  v_tax numeric(20,6):=0;
  v_grand numeric(20,6):=0;
  v_tax_amount numeric(20,6);
  v_net numeric(20,6);
  v_cost numeric(20,6);
  v_qty numeric(20,6);
  v_unit_cost numeric(20,6);
  v_line_no integer:=1;
  v_base_total numeric(20,6);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_return from public.sales_returns where id=p_return_id for update;
  if not found then raise exception 'Sales return not found'; end if;
  if not public.oday_has_org_role(v_return.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_return.organization_id, 'sales_returns') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_return.organization_id,v_return.branch_id) then raise exception 'Sales return belongs to another activity'; end if;  if v_return.status<>'draft' then raise exception 'Only draft sales returns can be posted'; end if;

  select * into v_invoice from public.sales_invoices
  where id=v_return.original_invoice_id and organization_id=v_return.organization_id for update;
  if not found or v_invoice.status not in ('posted','partially_paid','paid') then raise exception 'Return requires a posted original sales invoice'; end if;
  if v_return.customer_id is distinct from v_invoice.customer_id then raise exception 'Sales return customer must match the original invoice'; end if;
  if v_return.currency_code<>v_invoice.currency_code or v_return.exchange_rate<>v_invoice.exchange_rate then
    raise exception 'Sales return currency and exchange rate must match the original invoice';
  end if;
  if v_return.refund_method='credit_note' and v_return.customer_id is null then raise exception 'A customer is required for a credit-note return'; end if;

  select * into v_settings from public.organization_settings where organization_id = v_return.organization_id and activity_type_id = public.oday_current_activity_id(v_return.organization_id);
  if not found or v_settings.base_currency is null then raise exception 'Organization accounting settings are missing'; end if;
  if v_settings.sales_returns_account_id is null then raise exception 'Configure the sales returns account before posting returns'; end if;

  select id into v_period_id from public.fiscal_periods where organization_id = v_return.organization_id and activity_type_id = public.oday_current_activity_id(v_return.organization_id) and status='open'
    and v_return.return_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for sales return date'; end if;

  if v_return.refund_method='cash' then
    select account_id into v_cash_account from public.cash_accounts
    where id=v_return.cash_account_id and organization_id=v_return.organization_id and is_active;
    if v_cash_account is null then raise exception 'Select an active cash or bank account for the refund'; end if;
  else
    select receivable_account_id into v_party_account from public.parties
    where id=v_return.customer_id and organization_id=v_return.organization_id and is_active
      and party_type in ('customer','both');
    if v_party_account is null then
      select id into v_party_account from public.chart_of_accounts
      where organization_id=v_return.organization_id and activity_type_id=public.oday_current_activity_id(v_return.organization_id) and account_code='1200' and is_active and not is_group;
    end if;
    if v_party_account is null then raise exception 'Customer receivable account is not configured'; end if;
  end if;

  for v_line in
    select rl.*,il.quantity as original_quantity,il.unit_price as original_unit_price,
      il.discount as original_discount,il.tax_rate as original_tax_rate,il.tax_code_id as original_tax_code_id,
      il.line_total as original_line_total,il.warehouse_id as original_warehouse_id,
      p.product_type,p.inventory_account_id,p.cogs_account_id,
      tc.rate as configured_tax_rate,tc.sales_tax_account_id,tc.is_active as tax_is_active,
      tc.effective_from,tc.effective_to
    from public.sales_return_lines rl
    join public.sales_invoice_lines il on il.id=rl.original_invoice_line_id and il.organization_id=rl.organization_id and il.invoice_id=v_invoice.id
    join public.products p on p.id=il.product_id and p.organization_id=il.organization_id
    left join public.tax_codes tc on tc.id=il.tax_code_id and tc.organization_id=il.organization_id
    where rl.organization_id=v_return.organization_id and rl.sales_return_id=v_return.id
    order by rl.line_number
  loop
    v_count:=v_count+1;
    if v_line.product_id is distinct from (select product_id from public.sales_invoice_lines where id=v_line.original_invoice_line_id) then raise exception 'Returned product does not match original invoice line'; end if;
    if v_line.warehouse_id is distinct from v_line.original_warehouse_id then raise exception 'Returned warehouse must match the original invoice line'; end if;
    if v_line.unit_price<>v_line.original_unit_price or v_line.tax_rate<>v_line.original_tax_rate
      or v_line.tax_code_id is distinct from v_line.original_tax_code_id
      or abs(v_line.discount-round(v_line.quantity*v_line.original_discount/v_line.original_quantity,6))>0.00001 then
      raise exception 'Return price, discount, and tax must follow the original invoice line';
    end if;
    if v_line.quantity<=0 then raise exception 'Return quantity must be positive'; end if;
    if coalesce((select sum(x.quantity) from public.sales_return_lines x
      join public.sales_returns h on h.id=x.sales_return_id and h.organization_id=x.organization_id
      where x.organization_id=v_return.organization_id and x.original_invoice_line_id=v_line.original_invoice_line_id
        and (h.status='posted' or h.id=v_return.id)),0) > v_line.original_quantity then
      raise exception 'Returned quantity exceeds the quantity sold on the original invoice';
    end if;

    v_net:=round(v_line.quantity*v_line.unit_price-v_line.discount,6);
    v_tax_amount:=round(v_net*v_line.tax_rate/100,6);
    if abs(v_line.line_total-v_net)>0.00001 then raise exception 'Sales return line total is incorrect'; end if;
    if v_line.tax_rate>0 and (v_line.tax_code_id is null or v_line.configured_tax_rate<>v_line.tax_rate
      or v_line.tax_account_id is null or not coalesce(v_line.tax_is_active,false)
      or v_return.return_date<v_line.effective_from
      or (v_line.effective_to is not null and v_return.return_date>v_line.effective_to)) then
      raise exception 'Sales return tax configuration is invalid for the return date';
    end if;

    v_subtotal:=v_subtotal+v_line.quantity*v_line.unit_price;
    v_discount:=v_discount+v_line.discount;
    v_tax:=v_tax+v_tax_amount;
    v_grand:=v_grand+v_net+v_tax_amount;

    if v_line.product_type in ('stock','manufactured') then
      perform pg_advisory_xact_lock(hashtextextended(v_return.organization_id::text||':'||v_line.warehouse_id::text||':'||v_line.product_id::text,0));
      select coalesce(sum(quantity_out),0),
        case when sum(quantity_out)>0 then sum(quantity_out*unit_cost)/sum(quantity_out) else 0 end
      into v_qty,v_unit_cost
      from public.inventory_movements
      where organization_id=v_return.organization_id and source_module='sales_invoice'
        and source_id=v_invoice.id and movement_type='sale'
        and warehouse_id=v_line.warehouse_id and product_id=v_line.product_id;
      if v_qty<=0 then raise exception 'Original sales inventory cost movement was not found'; end if;
      v_cost:=round(v_line.quantity*v_unit_cost,6);
      insert into public.inventory_movements(organization_id,branch_id,warehouse_id,product_id,movement_date,movement_type,
        quantity_in,quantity_out,unit_cost,source_module,source_id,created_by)
      values(v_return.organization_id,v_return.branch_id,v_line.warehouse_id,v_line.product_id,
        v_return.return_date::timestamptz,'sales_return',v_line.quantity,0,v_unit_cost,
        'sales_return',v_return.id,auth.uid());
    end if;
  end loop;

  if v_count=0 then raise exception 'Sales return must contain at least one line'; end if;
  if abs(v_return.subtotal-v_subtotal)>0.00001 or abs(v_return.discount_total-v_discount)>0.00001
    or abs(v_return.tax_total-v_tax)>0.00001 or abs(v_return.grand_total-v_grand)>0.00001 then
    raise exception 'Sales return header totals do not match its lines';
  end if;

  insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by)
  values(v_return.organization_id,v_return.branch_id,v_period_id,v_return.return_date,
    'SRT-'||v_return.return_number::text,'sales_return',v_return.id,
    'Sales return '||v_return.return_number,v_settings.base_currency,1,'draft',auth.uid())
  returning id into v_entry_id;

  -- Return inventory debit lines are added below from the movements at the same unit cost.
  for v_line in
    select rl.*,p.inventory_account_id,p.cogs_account_id,
      coalesce((select sum(m.quantity_in*m.unit_cost) from public.inventory_movements m
        where m.organization_id=rl.organization_id and m.source_module='sales_return' and m.source_id=v_return.id
          and m.product_id=rl.product_id and m.warehouse_id=rl.warehouse_id),0) as restored_cost
    from public.sales_return_lines rl join public.products p
      on p.id=rl.product_id and p.organization_id=rl.organization_id
    where rl.organization_id=v_return.organization_id and rl.sales_return_id=v_return.id
    order by rl.line_number
  loop
    if v_line.restored_cost>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_return.organization_id,v_entry_id,v_line_no,
        coalesce(v_line.inventory_account_id,(select id from public.chart_of_accounts where organization_id=v_return.organization_id and activity_type_id=public.oday_current_activity_id(v_return.organization_id) and account_code='1300' and is_active and not is_group)),
        'Inventory restored from sales return',v_line.restored_cost,0);
      v_line_no:=v_line_no+1;
      if v_line.cogs_account_id is null then
        select id into v_cogs_account from public.chart_of_accounts
        where organization_id=v_return.organization_id and activity_type_id=public.oday_current_activity_id(v_return.organization_id) and account_code='5100' and is_active and not is_group;
      else v_cogs_account:=v_line.cogs_account_id; end if;
      if v_cogs_account is null then raise exception 'Cost of goods sold account is not configured'; end if;
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_return.organization_id,v_entry_id,v_line_no,v_cogs_account,'Reverse cost of returned goods',0,v_line.restored_cost);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_return.organization_id,v_entry_id,v_line_no,v_settings.sales_returns_account_id,'Sales returns',round((v_subtotal-v_discount)*v_return.exchange_rate,6),0);
  v_line_no:=v_line_no+1;

  for v_line in
    select tc.sales_tax_account_id,sum(round((rl.quantity*rl.unit_price-rl.discount)*rl.tax_rate/100*v_return.exchange_rate,6)) amount
    from public.sales_return_lines rl join public.tax_codes tc on tc.id=rl.tax_code_id and tc.organization_id=rl.organization_id
    where rl.organization_id=v_return.organization_id and rl.sales_return_id=v_return.id and rl.tax_rate>0
    group by tc.sales_tax_account_id
  loop
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_return.organization_id,v_entry_id,v_line_no,v_line.tax_account_id,'Reverse output tax on sales return',v_line.amount,0);
    v_line_no:=v_line_no+1;
  end loop;

  v_base_total:=round(v_grand*v_return.exchange_rate,6);
  if v_return.refund_method='cash' then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_return.organization_id,v_entry_id,v_line_no,v_cash_account,'Cash refund for sales return',0,v_base_total);
  else
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit,party_id)
    values(v_return.organization_id,v_entry_id,v_line_no,v_party_account,'Customer credit note',0,v_base_total,v_return.customer_id);
  end if;

  perform public.oday_post_journal_entry(v_entry_id);

  if v_return.refund_method='cash' then
    insert into public.cash_transactions(organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
      party_id,reference,description,journal_entry_id,counter_account_id,currency_code,exchange_rate,status,created_by)
    values(v_return.organization_id,v_return.branch_id,v_return.cash_account_id,v_return.return_date,'payment',
      v_base_total,v_return.customer_id,'SRT-'||v_return.return_number::text,
      'Cash refund for sales return '||v_return.return_number,v_entry_id,v_settings.sales_returns_account_id,
      v_settings.base_currency,1,'posted',auth.uid());
  end if;

  update public.sales_returns set status='posted',journal_entry_id=v_entry_id where id=v_return.id;
  return v_entry_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.oday_rebuild_payroll_run(p_payroll_run_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_run public.payroll_runs%rowtype;
  v_employee record;
  v_input record;
  v_days numeric(20,6);
  v_units numeric(20,6);
  v_gross numeric(20,6);
  v_deductions numeric(20,6);
  v_allowances numeric(20,6);
  v_overtime numeric(20,6);
  v_base_pay numeric(20,6);
  v_items integer:=0;
  v_total_gross numeric(20,6):=0;
  v_total_deductions numeric(20,6):=0;
  v_total_net numeric(20,6):=0;
  v_effective_start date;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_run from public.payroll_runs where id=p_payroll_run_id for update;
  if not found then raise exception 'Payroll run not found'; end if;
  if not public.oday_has_org_role(v_run.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if not public.oday_has_module_access(v_run.organization_id, 'payroll') then raise exception 'Module access denied'; end if;

  if not public.oday_branch_matches_current_activity(v_run.organization_id,v_run.branch_id) then raise exception 'Payroll run belongs to another activity'; end if;  if v_run.status<>'draft' then raise exception 'Only draft payroll runs can be recalculated'; end if;

  delete from public.payroll_items
  where organization_id=v_run.organization_id and payroll_run_id=v_run.id;

  for v_employee in
    select e.* from public.employees e
    where e.organization_id=v_run.organization_id and e.is_active
      and (e.hire_date is null or e.hire_date<=v_run.period_end)
      and e.branch_id=v_run.branch_id
    order by e.full_name
  loop
    select * into v_input from public.payroll_work_inputs
    where organization_id=v_run.organization_id and payroll_run_id=v_run.id and employee_id=v_employee.id;

    v_effective_start:=greatest(v_run.period_start,coalesce(v_employee.hire_date,v_run.period_start));
    v_days:=(v_run.period_end-v_effective_start+1)::numeric;
    v_allowances:=coalesce(v_input.allowances,0);
    v_overtime:=coalesce(v_input.overtime_amount,0);
    v_deductions:=coalesce(v_input.deductions,0);
    v_base_pay:=v_employee.base_pay;

    if v_employee.pay_basis='daily' then
      if not found then raise exception 'Enter worked days for daily-paid employee % before recalculating payroll',v_employee.full_name; end if;
      v_units:=coalesce(v_input.worked_days,0);
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    elsif v_employee.pay_basis='hourly' then
      if not found then raise exception 'Enter worked hours for hourly-paid employee % before recalculating payroll',v_employee.full_name; end if;
      v_units:=coalesce(v_input.worked_hours,0);
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    elsif v_employee.pay_basis='weekly' then
      v_units:=round(v_days/7,6);
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    elsif v_employee.pay_basis='monthly' then
      select coalesce(sum(
        1.0 / extract(day from (date_trunc('month',d)::date + interval '1 month - 1 day'))
      ),0)
      into v_units
      from generate_series(v_effective_start::timestamp,v_run.period_end::timestamp,interval '1 day') d;
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    else
      raise exception 'Unsupported pay basis for employee %',v_employee.full_name;
    end if;

    if v_deductions>v_gross then
      raise exception 'Deductions exceed gross pay for employee %',v_employee.full_name;
    end if;

    insert into public.payroll_items(
      organization_id,payroll_run_id,employee_id,gross_pay,deductions,net_pay,notes,
      pay_basis,work_units,unit_rate,allowances,overtime_amount
    ) values (
      v_run.organization_id,v_run.id,v_employee.id,v_gross,v_deductions,
      round(v_gross-v_deductions,6),v_input.notes,v_employee.pay_basis,v_units,
      v_base_pay,v_allowances,v_overtime
    );

    v_items:=v_items+1;
    v_total_gross:=v_total_gross+v_gross;
    v_total_deductions:=v_total_deductions+v_deductions;
    v_total_net:=v_total_net+v_gross-v_deductions;
  end loop;

  if v_items=0 then raise exception 'No active employees were found for this payroll run'; end if;

  update public.payroll_runs
  set total_gross=round(v_total_gross,6),
      total_deductions=round(v_total_deductions,6),
      total_net=round(v_total_net,6)
  where id=v_run.id and organization_id=v_run.organization_id;

  return v_items;
end;
$function$;