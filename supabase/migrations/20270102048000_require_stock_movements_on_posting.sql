
create or replace function public.oday_guard_posted_source_document()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_old_status text;
  v_new_status text;
  v_expected_source text;
  v_expected_movements bigint;
  v_actual_movements bigint;
begin
  if tg_table_name in ('sales_invoices','purchase_bills','expenses') then
    if tg_op='DELETE' then
      if old.status<>'draft' then raise exception 'Posted or cancelled source documents are immutable; use a correcting document'; end if;
      return old;
    end if;
    if tg_op='UPDATE' and old.status<>'draft' then
      raise exception 'Posted or cancelled source documents are immutable; use a correcting document';
    end if;
    if new.status<>'draft' then
      v_expected_source:=case tg_table_name when 'sales_invoices' then 'sales_invoice'
        when 'purchase_bills' then 'purchase_bill' else 'expense' end;
      if new.journal_entry_id is null or not exists (
        select 1 from public.journal_entries j where j.id=new.journal_entry_id
          and j.organization_id=new.organization_id and j.status='posted'
          and j.source_module=v_expected_source and j.source_id=new.id
      ) then raise exception 'A source document can only be marked posted by its completed accounting entry'; end if;

      if tg_table_name='sales_invoices' then
        select count(*) into v_expected_movements
        from public.sales_invoice_lines l join public.products p
          on p.id=l.product_id and p.organization_id=l.organization_id
        where l.organization_id=new.organization_id and l.invoice_id=new.id
          and p.product_type in ('stock','manufactured');
        select count(*) into v_actual_movements from public.inventory_movements
        where organization_id=new.organization_id and source_module='sales_invoice'
          and source_id=new.id and movement_type='sale';
      elsif tg_table_name='purchase_bills' then
        select count(*) into v_expected_movements from public.purchase_bill_lines
        where organization_id=new.organization_id and bill_id=new.id;
        select count(*) into v_actual_movements from public.inventory_movements
        where organization_id=new.organization_id and source_module='purchase_bill'
          and source_id=new.id and movement_type='purchase';
      else
        v_expected_movements:=0;
        v_actual_movements:=0;
      end if;
      if v_expected_movements<>v_actual_movements then
        raise exception 'Posted document is missing one or more required inventory movements';
      end if;
    end if;
    return new;
  elsif tg_table_name='sales_invoice_lines' then
    if tg_op<>'INSERT' then
      select status into v_old_status from public.sales_invoices where organization_id=old.organization_id and id=old.invoice_id;
      if v_old_status is distinct from 'draft' then raise exception 'Lines of a posted sales invoice are immutable'; end if;
    end if;
    if tg_op<>'DELETE' then
      select status into v_new_status from public.sales_invoices where organization_id=new.organization_id and id=new.invoice_id;
      if v_new_status is distinct from 'draft' then raise exception 'Sales invoice lines can only be added to a draft invoice'; end if;
    end if;
  elsif tg_table_name='purchase_bill_lines' then
    if tg_op<>'INSERT' then
      select status into v_old_status from public.purchase_bills where organization_id=old.organization_id and id=old.bill_id;
      if v_old_status is distinct from 'draft' then raise exception 'Lines of a posted purchase bill are immutable'; end if;
    end if;
    if tg_op<>'DELETE' then
      select status into v_new_status from public.purchase_bills where organization_id=new.organization_id and id=new.bill_id;
      if v_new_status is distinct from 'draft' then raise exception 'Purchase bill lines can only be added to a draft bill'; end if;
    end if;
  elsif tg_table_name='inventory_movements' then
    raise exception 'Inventory movements are immutable; use a reversing movement';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create or replace function public.oday_guard_return_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_status text;
  v_org uuid;
  v_parent uuid;
  v_source text;
  v_expected bigint;
  v_actual bigint;
begin
  if tg_table_name in ('sales_returns','purchase_returns') then
    if tg_op='DELETE' then
      if old.status='posted' then raise exception 'Posted returns are immutable'; end if;
      return old;
    end if;
    if tg_op='UPDATE' and old.status='posted' then raise exception 'Posted returns are immutable'; end if;
    if new.status='posted' then
      v_source:=case when tg_table_name='sales_returns' then 'sales_return' else 'purchase_return' end;
      if new.journal_entry_id is null or not exists (
        select 1 from public.journal_entries j where j.id=new.journal_entry_id
          and j.organization_id=new.organization_id and j.status='posted'
          and j.source_module=v_source and j.source_id=new.id
      ) then raise exception 'A return can only be marked posted by its completed accounting entry'; end if;

      if tg_table_name='sales_returns' then
        select count(*) into v_expected from public.sales_return_lines rl
          join public.products p on p.id=rl.product_id and p.organization_id=rl.organization_id
          where rl.organization_id=new.organization_id and rl.sales_return_id=new.id
            and p.product_type in ('stock','manufactured');
      else
        select count(*) into v_expected from public.purchase_return_lines
          where organization_id=new.organization_id and purchase_return_id=new.id;
      end if;
      select count(*) into v_actual from public.inventory_movements
      where organization_id=new.organization_id and source_module=v_source and source_id=new.id;
      if v_expected<>v_actual then raise exception 'Posted return is missing one or more required inventory movements'; end if;
    end if;
    return new;
  elsif tg_table_name='sales_return_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.sales_return_id else new.sales_return_id end;
    select status into v_status from public.sales_returns where organization_id=v_org and id=v_parent;
    if v_status is distinct from 'draft' then raise exception 'Sales return lines can only be changed while the return is draft'; end if;
  elsif tg_table_name='purchase_return_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.purchase_return_id else new.purchase_return_id end;
    select status into v_status from public.purchase_returns where organization_id=v_org and id=v_parent;
    if v_status is distinct from 'draft' then raise exception 'Purchase return lines can only be changed while the return is draft'; end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create or replace function public.oday_guard_inventory_document()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_status text;
  v_org uuid;
  v_parent uuid;
  v_source text;
  v_expected bigint;
  v_actual bigint;
begin
  if tg_table_name in ('inventory_adjustments','inventory_transfers') then
    if tg_op='DELETE' then
      if old.status='posted' then raise exception 'Posted inventory documents are immutable'; end if;
      return old;
    end if;
    if tg_op='UPDATE' and old.status='posted' then raise exception 'Posted inventory documents are immutable'; end if;
    if tg_op='INSERT' and new.status<>'draft' then raise exception 'Inventory documents must be created as drafts'; end if;
    if new.status='posted' then
      if tg_table_name='inventory_adjustments' then
        if new.journal_entry_id is null or not exists (
          select 1 from public.journal_entries j where j.id=new.journal_entry_id
            and j.organization_id=new.organization_id and j.status='posted'
            and j.source_module='inventory_adjustment' and j.source_id=new.id
        ) then raise exception 'Inventory adjustment requires its completed accounting entry'; end if;
        select count(*) into v_expected from public.inventory_adjustment_lines
        where organization_id=new.organization_id and adjustment_id=new.id;
        select count(*) into v_actual from public.inventory_movements
        where organization_id=new.organization_id and source_module='inventory_adjustment'
          and source_id=new.id and movement_type='adjustment';
      else
        select count(*)*2 into v_expected from public.inventory_transfer_lines
        where organization_id=new.organization_id and transfer_id=new.id;
        select count(*) into v_actual from public.inventory_movements
        where organization_id=new.organization_id and source_module='inventory_transfer'
          and source_id=new.id and movement_type in ('transfer_in','transfer_out');
      end if;
      if v_expected=0 or v_expected<>v_actual then raise exception 'Inventory document is missing required stock movements'; end if;
    end if;
    return new;
  elsif tg_table_name='inventory_adjustment_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.adjustment_id else new.adjustment_id end;
    select status into v_status from public.inventory_adjustments where organization_id=v_org and id=v_parent;
  elsif tg_table_name='inventory_transfer_lines' then
    v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
    v_parent:=case when tg_op='DELETE' then old.transfer_id else new.transfer_id end;
    select status into v_status from public.inventory_transfers where organization_id=v_org and id=v_parent;
  end if;
  if v_status is distinct from 'draft' then raise exception 'Inventory document lines can only be changed while the document is draft'; end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create or replace function public.oday_guard_production_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare v_status text; v_org uuid; v_parent uuid; v_expected bigint; v_actual bigint;
begin
  if tg_table_name='production_orders' then
    if tg_op='DELETE' then
      if old.status='posted' then raise exception 'Posted production orders are immutable'; end if;
      return old;
    end if;
    if tg_op='UPDATE' and old.status='posted' then raise exception 'Posted production orders are immutable'; end if;
    if tg_op='INSERT' and new.status<>'draft' then raise exception 'Production orders must be created as drafts'; end if;
    if new.status='posted' then
      if new.journal_entry_id is null or not exists (
        select 1 from public.journal_entries j where j.id=new.journal_entry_id
          and j.organization_id=new.organization_id and j.status='posted'
          and j.source_module='production_order' and j.source_id=new.id
      ) then raise exception 'Production order requires its completed accounting entry'; end if;
      select count(*)+1 into v_expected from public.production_order_lines
      where organization_id=new.organization_id and production_order_id=new.id;
      select count(*) into v_actual from public.inventory_movements
      where organization_id=new.organization_id and source_module='production_order'
        and source_id=new.id and movement_type in ('production_in','production_out');
      if v_expected<2 or v_expected<>v_actual then raise exception 'Production order is missing required material or finished goods movements'; end if;
    end if;
    return new;
  end if;
  v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
  v_parent:=case when tg_op='DELETE' then old.production_order_id else new.production_order_id end;
  select status into v_status from public.production_orders where organization_id=v_org and id=v_parent;
  if v_status is distinct from 'draft' then raise exception 'Production order lines can only be changed while the order is draft'; end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;
