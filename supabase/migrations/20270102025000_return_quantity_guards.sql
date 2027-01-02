create or replace function public.oday_post_sales_return(p_return_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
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
  if v_return.status<>'draft' then raise exception 'Only draft sales returns can be posted'; end if;

  select * into v_invoice from public.sales_invoices
  where id=v_return.original_invoice_id and organization_id=v_return.organization_id for update;
  if not found or v_invoice.status not in ('posted','partially_paid','paid') then raise exception 'Return requires a posted original sales invoice'; end if;
  if v_return.customer_id is distinct from v_invoice.customer_id then raise exception 'Sales return customer must match the original invoice'; end if;
  if v_return.currency_code<>v_invoice.currency_code or v_return.exchange_rate<>v_invoice.exchange_rate then
    raise exception 'Sales return currency and exchange rate must match the original invoice';
  end if;
  if v_return.refund_method='credit_note' and v_return.customer_id is null then raise exception 'A customer is required for a credit-note return'; end if;

  select * into v_settings from public.organization_settings where organization_id=v_return.organization_id;
  if not found or v_settings.base_currency is null then raise exception 'Organization accounting settings are missing'; end if;
  if v_settings.sales_returns_account_id is null then raise exception 'Configure the sales returns account before posting returns'; end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_return.organization_id and status='open'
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
      where organization_id=v_return.organization_id and account_code='1200' and is_active and not is_group;
    end if;
    if v_party_account is null then raise exception 'Customer receivable account is not configured'; end if;
  end if;

  for v_line in
    select rl.*,il.quantity as original_quantity,il.unit_price as original_unit_price,
      il.discount as original_discount,il.tax_rate as original_tax_rate,il.tax_code_id as original_tax_code_id,
      il.line_total as original_line_total,il.warehouse_id as original_warehouse_id,
      p.product_type,p.inventory_account_id,p.cogs_account_id,
      tc.rate as configured_tax_rate,tc.tax_account_id,tc.is_active as tax_is_active,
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
        coalesce(v_line.inventory_account_id,(select id from public.chart_of_accounts where organization_id=v_return.organization_id and account_code='1300' and is_active and not is_group)),
        'Inventory restored from sales return',v_line.restored_cost,0);
      v_line_no:=v_line_no+1;
      if v_line.cogs_account_id is null then
        select id into v_cogs_account from public.chart_of_accounts
        where organization_id=v_return.organization_id and account_code='5100' and is_active and not is_group;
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
    select tc.tax_account_id,sum(round((rl.quantity*rl.unit_price-rl.discount)*rl.tax_rate/100*v_return.exchange_rate,6)) amount
    from public.sales_return_lines rl join public.tax_codes tc on tc.id=rl.tax_code_id and tc.organization_id=rl.organization_id
    where rl.organization_id=v_return.organization_id and rl.sales_return_id=v_return.id and rl.tax_rate>0
    group by tc.tax_account_id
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
      where organization_id=v_return.organization_id and account_code='2100' and is_active and not is_group;
    end if;
    if v_party_account is null then raise exception 'Supplier payable account is not configured'; end if;
  end if;

  for v_line in
    select rl.*,bl.quantity original_quantity,bl.unit_cost original_unit_cost,bl.discount original_discount,
      bl.tax_rate original_tax_rate,bl.tax_code_id original_tax_code_id,bl.warehouse_id original_warehouse_id,
      p.inventory_account_id,tc.rate configured_tax_rate,tc.is_recoverable,tc.tax_account_id,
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
    select tc.tax_account_id,sum(round((rl.quantity*rl.unit_cost-rl.discount)*rl.tax_rate/100*v_return.exchange_rate,6)) amount
    from public.purchase_return_lines rl join public.tax_codes tc on tc.id=rl.tax_code_id and tc.organization_id=rl.organization_id
    where rl.organization_id=v_return.organization_id and rl.purchase_return_id=v_return.id
      and tc.is_recoverable and rl.tax_rate>0
    group by tc.tax_account_id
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

