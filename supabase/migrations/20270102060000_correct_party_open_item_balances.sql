
create or replace view public.oday_party_open_items
with (security_invoker = true)
as
select i.organization_id,i.branch_id,'receivable'::text as item_type,i.id as source_document_id,
  i.invoice_number as document_number,i.invoice_date as document_date,i.customer_id as party_id,
  i.currency_code,i.grand_total as document_total,
  case when i.payment_terms='cash' then i.grand_total
    else coalesce(a.allocated_total,0) end::numeric(20,6) as allocated_total,
  greatest(i.grand_total
    - case when i.payment_terms='cash' then i.grand_total else coalesce(a.allocated_total,0) end
    - coalesce(r.returned_total,0),0)::numeric(20,6) as open_amount,
  coalesce(r.returned_total,0)::numeric(20,6) as returned_total
from public.sales_invoices i
left join (
  select a.organization_id,a.sales_invoice_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a
  join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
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
  b.bill_number as document_number,b.bill_date as document_date,b.supplier_id as party_id,
  b.currency_code,b.grand_total as document_total,
  case when b.payment_terms='cash' then b.grand_total
    else coalesce(a.allocated_total,0) end::numeric(20,6) as allocated_total,
  greatest(b.grand_total
    - case when b.payment_terms='cash' then b.grand_total else coalesce(a.allocated_total,0) end
    - coalesce(r.returned_total,0),0)::numeric(20,6) as open_amount,
  coalesce(r.returned_total,0)::numeric(20,6) as returned_total
from public.purchase_bills b
left join (
  select a.organization_id,a.purchase_bill_id,sum(a.allocated_amount) allocated_total
  from public.cash_transaction_allocations a
  join public.cash_transactions t on t.id=a.cash_transaction_id and t.organization_id=a.organization_id
  where t.status='posted' and a.purchase_bill_id is not null
  group by a.organization_id,a.purchase_bill_id
) a on a.organization_id=b.organization_id and a.purchase_bill_id=b.id
left join (
  select organization_id,original_bill_id,sum(grand_total) returned_total
  from public.purchase_returns where status='posted' and refund_method='supplier_credit'
  group by organization_id,original_bill_id
) r on r.organization_id=b.organization_id and r.original_bill_id=b.id
where b.status in ('posted','partially_paid','paid');

grant select on public.oday_party_open_items to authenticated;
