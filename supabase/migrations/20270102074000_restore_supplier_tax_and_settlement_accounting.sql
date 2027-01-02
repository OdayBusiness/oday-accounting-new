create or replace function public.oday_post_purchase_bill(
  p_bill_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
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
  if v_bill.status <> 'draft' then raise exception 'Only draft purchase bills can be posted'; end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_bill.organization_id and status='open'
    and v_bill.bill_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for purchase bill date'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id=v_bill.organization_id;
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;

  if btrim(v_bill.currency_code::text)=btrim(v_base_currency::text) then
    if v_bill.exchange_rate<>1 then raise exception 'Base-currency bills must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_bill.organization_id and currency_code=v_bill.currency_code and rate_date=v_bill.bill_date;
    if v_expected_rate is null or v_expected_rate<>v_bill.exchange_rate then raise exception 'Purchase bill exchange rate is missing or not approved'; end if;
  end if;

  select payable_account_id into v_payable_account from public.parties
  where id=v_bill.supplier_id and organization_id=v_bill.organization_id and is_active
    and party_type in ('supplier','both');
  if v_payable_account is null then
    select id into v_payable_account from public.chart_of_accounts
    where organization_id=v_bill.organization_id and account_code='2110' and is_active and not is_group;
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
      (select id from public.chart_of_accounts where organization_id=v_bill.organization_id and account_code='1300' and is_active and not is_group))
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
      coalesce(p.inventory_account_id,(select id from public.chart_of_accounts where organization_id=v_bill.organization_id and account_code='1300' and is_active and not is_group)) as account_id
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


create or replace function public.oday_post_purchase_return(p_return_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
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
  if v_return.status<>'draft' then raise exception 'Only draft purchase returns can be posted'; end if;

  select * into v_bill from public.purchase_bills
  where id=v_return.original_bill_id and organization_id=v_return.organization_id for update;
  if not found or v_bill.status not in ('posted','partially_paid','paid') then raise exception 'Return requires a posted original purchase bill'; end if;
  if v_return.supplier_id<>v_bill.supplier_id then raise exception 'Supplier must match the original purchase bill'; end if;
  if v_return.currency_code<>v_bill.currency_code or v_return.exchange_rate<>v_bill.exchange_rate then
    raise exception 'Purchase return currency and exchange rate must match the original purchase bill';
  end if;

  select * into v_settings from public.organization_settings where organization_id=v_return.organization_id;
  if not found or v_settings.base_currency is null then raise exception 'Organization accounting settings are missing'; end if;
  if v_settings.purchase_returns_account_id is null then raise exception 'Configure the purchase return price variance account before posting returns'; end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_return.organization_id and status='open'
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
      where organization_id=v_return.organization_id and account_code='2110' and is_active and not is_group;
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
        coalesce(v_line.inventory_account_id,(select id from public.chart_of_accounts where organization_id=v_return.organization_id and account_code='1300' and is_active and not is_group)),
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
      if v_allocation.sales_invoice_id is null or v_allocation.purchase_bill_id is not null then
        raise exception 'Customer receipts can only be allocated to sales invoices';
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
    else
      if v_allocation.purchase_bill_id is null or v_allocation.sales_invoice_id is not null then
        raise exception 'Supplier payments can only be allocated to purchase bills';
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

