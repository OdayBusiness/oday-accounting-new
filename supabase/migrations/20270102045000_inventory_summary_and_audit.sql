
create or replace view public.oday_inventory_stock_summary
with (security_invoker = true)
as
select m.organization_id,m.product_id,p.sku,p.barcode,p.name as product_name,p.unit_name,
  sum(m.quantity_in-m.quantity_out)::numeric(20,6) as quantity_on_hand,
  case when sum(m.quantity_in-m.quantity_out)>0
    then greatest(sum(m.quantity_in*m.unit_cost)-sum(m.quantity_out*m.unit_cost),0)
      / sum(m.quantity_in-m.quantity_out)
    else 0 end::numeric(20,6) as weighted_average_cost,
  greatest(sum(m.quantity_in*m.unit_cost)-sum(m.quantity_out*m.unit_cost),0)::numeric(20,6) as inventory_value,
  p.minimum_quantity,
  (sum(m.quantity_in-m.quantity_out)<=p.minimum_quantity) as below_minimum,
  p.is_visible_in_pos,p.is_active
from public.inventory_movements m
join public.products p on p.id=m.product_id and p.organization_id=m.organization_id
group by m.organization_id,m.product_id,p.sku,p.barcode,p.name,p.unit_name,p.minimum_quantity,p.is_visible_in_pos,p.is_active;

grant select on public.oday_inventory_stock_summary to authenticated;

drop trigger if exists audit_inventory_adjustments_posted on public.inventory_adjustments;
create trigger audit_inventory_adjustments_posted after insert or update of status on public.inventory_adjustments
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_inventory_transfers_posted on public.inventory_transfers;
create trigger audit_inventory_transfers_posted after insert or update of status on public.inventory_transfers
for each row execute function public.oday_audit_posted_financial_record();
