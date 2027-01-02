
create or replace function public.oday_validate_return_refund_method()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_payment_terms text;
begin
  if tg_table_name='sales_returns' then
    select payment_terms into v_payment_terms from public.sales_invoices
    where id=new.original_invoice_id and organization_id=new.organization_id;
    if not found then raise exception 'Original sales invoice was not found'; end if;
    if new.refund_method='cash' and v_payment_terms='credit' then
      raise exception 'Credit sales returns must first be issued as a customer credit note; cash refunds require a cash-sale source document';
    end if;
  elsif tg_table_name='purchase_returns' then
    select payment_terms into v_payment_terms from public.purchase_bills
    where id=new.original_bill_id and organization_id=new.organization_id;
    if not found then raise exception 'Original purchase bill was not found'; end if;
    if new.refund_method='cash' and v_payment_terms='credit' then
      raise exception 'Credit purchase returns must first be issued as a supplier credit note; cash refunds require a cash-purchase source document';
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists sales_returns_refund_method_check on public.sales_returns;
create trigger sales_returns_refund_method_check
before insert or update on public.sales_returns
for each row execute function public.oday_validate_return_refund_method();

drop trigger if exists purchase_returns_refund_method_check on public.purchase_returns;
create trigger purchase_returns_refund_method_check
before insert or update on public.purchase_returns
for each row execute function public.oday_validate_return_refund_method();

create or replace view public.oday_sales_returnable_lines
with (security_invoker = true)
as
select i.organization_id,i.id as invoice_id,i.invoice_number,i.invoice_date,i.customer_id,
  l.id as invoice_line_id,l.product_id,p.name as product_name,p.sku,l.warehouse_id,
  l.quantity as sold_quantity,coalesce(r.returned_quantity,0)::numeric(20,6) as returned_quantity,
  greatest(l.quantity-coalesce(r.returned_quantity,0),0)::numeric(20,6) as remaining_quantity,
  l.unit_price,l.discount,l.tax_rate,l.tax_code_id,l.line_total
from public.sales_invoices i
join public.sales_invoice_lines l on l.organization_id=i.organization_id and l.invoice_id=i.id
join public.products p on p.organization_id=l.organization_id and p.id=l.product_id
left join (
  select rl.organization_id,rl.original_invoice_line_id,sum(rl.quantity) returned_quantity
  from public.sales_return_lines rl
  join public.sales_returns h on h.organization_id=rl.organization_id and h.id=rl.sales_return_id
  where h.status='posted'
  group by rl.organization_id,rl.original_invoice_line_id
) r on r.organization_id=l.organization_id and r.original_invoice_line_id=l.id
where i.status in ('posted','partially_paid','paid');

create or replace view public.oday_purchase_returnable_lines
with (security_invoker = true)
as
select b.organization_id,b.id as bill_id,b.bill_number,b.bill_date,b.supplier_id,
  l.id as bill_line_id,l.product_id,p.name as product_name,p.sku,l.warehouse_id,
  l.quantity as purchased_quantity,coalesce(r.returned_quantity,0)::numeric(20,6) as returned_quantity,
  greatest(l.quantity-coalesce(r.returned_quantity,0),0)::numeric(20,6) as remaining_quantity,
  l.unit_cost,l.discount,l.tax_rate,l.tax_code_id,l.line_total
from public.purchase_bills b
join public.purchase_bill_lines l on l.organization_id=b.organization_id and l.bill_id=b.id
join public.products p on p.organization_id=l.organization_id and p.id=l.product_id
left join (
  select rl.organization_id,rl.original_bill_line_id,sum(rl.quantity) returned_quantity
  from public.purchase_return_lines rl
  join public.purchase_returns h on h.organization_id=rl.organization_id and h.id=rl.purchase_return_id
  where h.status='posted'
  group by rl.organization_id,rl.original_bill_line_id
) r on r.organization_id=l.organization_id and r.original_bill_line_id=l.id
where b.status in ('posted','partially_paid','paid');

grant select on public.oday_sales_returnable_lines,public.oday_purchase_returnable_lines to authenticated;
revoke all on function public.oday_validate_return_refund_method() from public,anon,authenticated;
