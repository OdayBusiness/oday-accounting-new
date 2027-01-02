create or replace function public.oday_post_inventory_adjustment(p_adjustment_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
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
  if v_adjustment.status<>'draft' then raise exception 'Only draft inventory adjustments can be posted'; end if;

  select * into v_settings from public.organization_settings where organization_id=v_adjustment.organization_id;
  if not found or v_settings.inventory_adjustment_account_id is null then
    raise exception 'Configure the inventory adjustment account before posting';
  end if;
  select id into v_period_id from public.fiscal_periods
  where organization_id=v_adjustment.organization_id and status='open'
    and v_adjustment.adjustment_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for inventory adjustment date'; end if;

  insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by)
  values(v_adjustment.organization_id,v_adjustment.branch_id,v_period_id,v_adjustment.adjustment_date,
    'ADJ-'||v_adjustment.adjustment_number::text,'inventory_adjustment',v_adjustment.id,
    v_adjustment.reason,v_settings.base_currency,1,'draft',auth.uid())
  returning id into v_entry_id;

  for v_line in
    select l.*,p.product_type,p.inventory_account_id
    from public.inventory_adjustment_lines l
    join public.products p on p.id=l.product_id and p.organization_id=l.organization_id
    where l.organization_id=v_adjustment.organization_id and l.adjustment_id=v_adjustment.id
    order by l.line_number
  loop
    v_count:=v_count+1;
    if v_line.product_type not in ('stock','manufactured') then raise exception 'Only stock or manufactured products can be adjusted'; end if;
    perform pg_advisory_xact_lock(hashtextextended(v_adjustment.organization_id::text||':'||v_adjustment.warehouse_id::text||':'||v_line.product_id::text,0));
    select coalesce(sum(quantity_in-quantity_out),0),
      case when sum(quantity_in-quantity_out)>0
        then greatest(sum(quantity_in*unit_cost)-sum(quantity_out*unit_cost),0)/sum(quantity_in-quantity_out)
        else 0 end
    into v_qty,v_avg_cost
    from public.inventory_movements
    where organization_id=v_adjustment.organization_id and warehouse_id=v_adjustment.warehouse_id and product_id=v_line.product_id;

    v_inventory_account:=coalesce(v_line.inventory_account_id,
      (select id from public.chart_of_accounts where organization_id=v_adjustment.organization_id and account_code='1300' and is_active and not is_group));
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

