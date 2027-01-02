alter table public.tax_codes
  add column if not exists tax_account_id uuid;

alter table public.tax_codes
  add constraint tax_codes_tax_account_fk
  foreign key (organization_id,tax_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict;

alter table public.sales_invoices
  add column if not exists cash_account_id uuid;

alter table public.purchase_bills
  add column if not exists cash_account_id uuid;

alter table public.sales_invoices
  add constraint sales_invoices_cash_account_fk
  foreign key (organization_id,cash_account_id)
  references public.cash_accounts(organization_id,id) on delete restrict;

alter table public.purchase_bills
  add constraint purchase_bills_cash_account_fk
  foreign key (organization_id,cash_account_id)
  references public.cash_accounts(organization_id,id) on delete restrict;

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
  case
    when sum(m.quantity_in - m.quantity_out) > 0
    then greatest(sum(m.quantity_in * m.unit_cost) - sum(m.quantity_out * m.unit_cost),0)
         / sum(m.quantity_in - m.quantity_out)
    else 0::numeric
  end as weighted_average_cost,
  greatest(sum(m.quantity_in * m.unit_cost) - sum(m.quantity_out * m.unit_cost),0) as estimated_inventory_value,
  sum(m.quantity_in - m.quantity_out) < 0 as negative_stock_warning
from public.inventory_movements m
join public.warehouses w
  on w.id = m.warehouse_id and w.organization_id = m.organization_id
join public.products p
  on p.id = m.product_id and p.organization_id = m.organization_id
group by m.organization_id, m.branch_id, m.warehouse_id, w.name, m.product_id, p.sku, p.name;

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
    where organization_id=v_bill.organization_id and account_code='2100' and is_active and not is_group;
  end if;
  if v_bill.payment_terms='credit' and v_payable_account is null then raise exception 'Supplier payable account is not configured'; end if;

  if v_bill.payment_terms='cash' then
    select ca.account_id into v_cash_account from public.cash_accounts ca
    where ca.id=v_bill.cash_account_id and ca.organization_id=v_bill.organization_id and ca.is_active;
    if v_cash_account is null then raise exception 'Select an active cash or bank account for this cash purchase'; end if;
  end if;

  for v_line in
    select l.*, p.inventory_account_id, p.product_type, tc.rate as configured_tax_rate,
           tc.is_recoverable, tc.is_inclusive, tc.tax_account_id,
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
    select tc.tax_account_id, sum(round((l.quantity*l.unit_cost-l.discount)*l.tax_rate/100*v_bill.exchange_rate,6)) as amount
    from public.purchase_bill_lines l join public.tax_codes tc
      on tc.id=l.tax_code_id and tc.organization_id=l.organization_id
    where l.organization_id=v_bill.organization_id and l.bill_id=v_bill.id
      and tc.is_recoverable and l.tax_rate>0
    group by tc.tax_account_id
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

create or replace function public.oday_post_sales_invoice(
  p_invoice_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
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
  if v_invoice.status<>'draft' then raise exception 'Only draft sales invoices can be posted'; end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_invoice.organization_id and status='open'
    and v_invoice.invoice_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for sales invoice date'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id=v_invoice.organization_id;
  if v_base_currency is null then raise exception 'Organization base currency is not configured'; end if;

  if btrim(v_invoice.currency_code::text)=btrim(v_base_currency::text) then
    if v_invoice.exchange_rate<>1 then raise exception 'Base-currency invoices must use exchange rate 1'; end if;
  else
    select rate_to_base into v_expected_rate from public.organization_currency_rates
    where organization_id=v_invoice.organization_id and currency_code=v_invoice.currency_code and rate_date=v_invoice.invoice_date;
    if v_expected_rate is null or v_expected_rate<>v_invoice.exchange_rate then raise exception 'Sales invoice exchange rate is missing or not approved'; end if;
  end if;

  if v_invoice.payment_terms='credit' then
    if v_invoice.customer_id is null then raise exception 'Credit sales require a customer'; end if;
    select receivable_account_id into v_customer_account from public.parties
    where id=v_invoice.customer_id and organization_id=v_invoice.organization_id and is_active
      and party_type in ('customer','both');
    if v_customer_account is null then
      select id into v_customer_account from public.chart_of_accounts
      where organization_id=v_invoice.organization_id and account_code='1200' and is_active and not is_group;
    end if;
    if v_customer_account is null then raise exception 'Customer receivable account is not configured'; end if;
  else
    select account_id into v_cash_account from public.cash_accounts
    where id=v_invoice.cash_account_id and organization_id=v_invoice.organization_id and is_active;
    if v_cash_account is null then raise exception 'Select an active cash, bank, or visa account for cash sales'; end if;
  end if;

  for v_line in
    select l.*,p.product_type,p.revenue_account_id,p.inventory_account_id,p.cogs_account_id,
      tc.rate as configured_tax_rate,tc.is_inclusive,tc.tax_account_id,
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
        select 1 from public.organization_settings where organization_id=v_invoice.organization_id and allow_negative_stock
      ) then raise exception 'Insufficient stock for product %: available %, requested %',v_line.product_id,v_qty,v_line.quantity; end if;
      if v_qty<=0 and v_line.quantity>0 and v_unit_cost<=0 then raise exception 'No valid moving-average cost exists for this stock item'; end if;
      v_cogs:=v_cogs+round(v_line.quantity*v_unit_cost,6);
      v_inventory_account:=coalesce(v_line.inventory_account_id,
        (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='1300' and is_active and not is_group));
      v_cogs_account:=coalesce(v_line.cogs_account_id,
        (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='5100' and is_active and not is_group));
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
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='4100' and is_active and not is_group)) account_id,
      sum(round((l.quantity*l.unit_price-l.discount)*v_invoice.exchange_rate,6)) amount
    from public.sales_invoice_lines l join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    where l.organization_id=v_invoice.organization_id and l.invoice_id=v_invoice.id
    group by coalesce(p.revenue_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='4100' and is_active and not is_group))
  loop
    if v_line.account_id is null then raise exception 'Sales revenue account is not configured'; end if;
    if v_line.amount>0 then
      insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
      values(v_invoice.organization_id,v_entry_id,v_line_no,v_line.account_id,'Sales revenue',0,v_line.amount);
      v_line_no:=v_line_no+1;
    end if;
  end loop;

  for v_line in
    select tc.tax_account_id,sum(round((l.quantity*l.unit_price-l.discount)*l.tax_rate/100*v_invoice.exchange_rate,6)) amount
    from public.sales_invoice_lines l join public.tax_codes tc
      on tc.id=l.tax_code_id and tc.organization_id=l.organization_id
    where l.organization_id=v_invoice.organization_id and l.invoice_id=v_invoice.id and l.tax_rate>0
    group by tc.tax_account_id
  loop
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_invoice.organization_id,v_entry_id,v_line_no,v_line.tax_account_id,'Sales tax payable',0,v_line.amount);
    v_line_no:=v_line_no+1;
  end loop;

  for v_line in
    select coalesce(p.cogs_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='5100' and is_active and not is_group)) as account_id,
      sum(im.quantity_out*im.unit_cost) as amount
    from public.inventory_movements im
    join public.products p on p.id=im.product_id and p.organization_id=im.organization_id
    where im.organization_id=v_invoice.organization_id
      and im.source_module='sales_invoice' and im.source_id=v_invoice.id
    group by coalesce(p.cogs_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='5100' and is_active and not is_group))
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
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='1300' and is_active and not is_group)) as account_id,
      sum(im.quantity_out*im.unit_cost) as amount
    from public.inventory_movements im
    join public.products p on p.id=im.product_id and p.organization_id=im.organization_id
    where im.organization_id=v_invoice.organization_id
      and im.source_module='sales_invoice' and im.source_id=v_invoice.id
    group by coalesce(p.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_invoice.organization_id and account_code='1300' and is_active and not is_group))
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

revoke all on function public.oday_post_purchase_bill(uuid) from public,anon;
grant execute on function public.oday_post_purchase_bill(uuid) to authenticated;
revoke all on function public.oday_post_sales_invoice(uuid) from public,anon;
grant execute on function public.oday_post_sales_invoice(uuid) to authenticated;