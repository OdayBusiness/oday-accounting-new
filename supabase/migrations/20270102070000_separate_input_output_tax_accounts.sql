
alter table public.tax_codes
  add column if not exists sales_tax_account_id uuid,
  add column if not exists purchase_tax_account_id uuid;

alter table public.tax_codes
  add constraint tax_codes_sales_tax_account_fk
  foreign key (organization_id,sales_tax_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict,
  add constraint tax_codes_purchase_tax_account_fk
  foreign key (organization_id,purchase_tax_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict;

update public.tax_codes t
set sales_tax_account_id=coalesce(t.sales_tax_account_id,
      case when exists(select 1 from public.chart_of_accounts a where a.organization_id=t.organization_id
        and a.id=t.tax_account_id and a.account_type='liability') then t.tax_account_id
      else (select id from public.chart_of_accounts where organization_id=t.organization_id and account_code='2120' and is_active and not is_group) end),
    purchase_tax_account_id=case when t.is_recoverable then coalesce(t.purchase_tax_account_id,
      case when exists(select 1 from public.chart_of_accounts a where a.organization_id=t.organization_id
        and a.id=t.tax_account_id and a.account_type='asset') then t.tax_account_id
      else (select id from public.chart_of_accounts where organization_id=t.organization_id and account_code='1400' and is_active and not is_group) end)
      else t.purchase_tax_account_id end;

create or replace function public.oday_validate_tax_code()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_sales_account uuid;
  v_purchase_account uuid;
begin
  if tg_op<>'DELETE' then
    if new.effective_to is not null and new.effective_to<new.effective_from then
      raise exception 'Tax code end date cannot precede its start date';
    end if;
    if new.is_inclusive then raise exception 'Inclusive tax calculation is not enabled; configure tax codes as exclusive'; end if;

    if new.sales_tax_account_id is null and new.rate>0 then
      if new.tax_account_id is not null and exists (
        select 1 from public.chart_of_accounts where organization_id=new.organization_id
          and id=new.tax_account_id and account_type='liability' and is_active and not is_group
      ) then
        new.sales_tax_account_id:=new.tax_account_id;
      else
        select id into new.sales_tax_account_id from public.chart_of_accounts
        where organization_id=new.organization_id and account_code='2120'
          and account_type='liability' and is_active and not is_group;
      end if;
    end if;

    if new.is_recoverable and new.rate>0 and new.purchase_tax_account_id is null then
      if new.tax_account_id is not null and exists (
        select 1 from public.chart_of_accounts where organization_id=new.organization_id
          and id=new.tax_account_id and account_type='asset' and is_active and not is_group
      ) then
        new.purchase_tax_account_id:=new.tax_account_id;
      else
        select id into new.purchase_tax_account_id from public.chart_of_accounts
        where organization_id=new.organization_id and account_code='1400'
          and account_type='asset' and is_active and not is_group;
      end if;
    end if;

    if new.rate>0 and (new.sales_tax_account_id is null or not exists (
      select 1 from public.chart_of_accounts where organization_id=new.organization_id
        and id=new.sales_tax_account_id and account_type='liability'
        and normal_balance='credit' and is_active and not is_group
    )) then raise exception 'Sales tax requires an active output-tax liability account'; end if;

    if new.is_recoverable and new.rate>0 and (new.purchase_tax_account_id is null or not exists (
      select 1 from public.chart_of_accounts where organization_id=new.organization_id
        and id=new.purchase_tax_account_id and account_type='asset'
        and normal_balance='debit' and is_active and not is_group
    )) then raise exception 'Recoverable purchase tax requires an active input-tax asset account'; end if;
  end if;

  if tg_op in ('UPDATE','DELETE') then
    if exists (
      select 1 from public.sales_invoice_lines l join public.sales_invoices h
        on h.organization_id=l.organization_id and h.id=l.invoice_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id
        and h.status in ('posted','partially_paid','paid')
    ) or exists (
      select 1 from public.purchase_bill_lines l join public.purchase_bills h
        on h.organization_id=l.organization_id and h.id=l.bill_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id
        and h.status in ('posted','partially_paid','paid')
    ) or exists (
      select 1 from public.sales_return_lines l join public.sales_returns h
        on h.organization_id=l.organization_id and h.id=l.sales_return_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id and h.status='posted'
    ) or exists (
      select 1 from public.purchase_return_lines l join public.purchase_returns h
        on h.organization_id=l.organization_id and h.id=l.purchase_return_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id and h.status='posted'
    ) then
      raise exception 'A tax code used by a posted document cannot be changed or deleted';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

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
grant execute on function public.oday_post_sales_invoice(uuid) to authenticated;create or replace function public.oday_post_sales_return(p_return_id uuid)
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


revoke all on function public.oday_validate_tax_code() from public,anon,authenticated;
