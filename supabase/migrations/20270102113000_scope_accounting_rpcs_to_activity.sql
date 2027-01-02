-- Scope security-definer accounting RPC settings and fiscal period lookups to the selected activity.
do $block$
declare r record; v_def text; v_new text;
begin
 for r in
  select p.oid,p.proname,pg_get_functiondef(p.oid) as definition
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and p.prokind='f'
   and p.proname in ('oday_pay_payroll_run','oday_post_allocated_cash_transaction','oday_post_cash_transaction','oday_post_cash_transfer','oday_post_expense','oday_post_inventory_adjustment','oday_post_payroll_run','oday_post_production_order','oday_post_purchase_bill','oday_post_purchase_return','oday_post_sales_invoice','oday_post_sales_return')
 loop
  v_def:=r.definition;
  v_new:=regexp_replace(v_def,'from public\.organization_settings[[:space:]]+where organization_id[[:space:]]*=[[:space:]]*(v_[a-z_]+)\.organization_id',
   'from public.organization_settings where organization_id = \1.organization_id and activity_type_id = public.oday_current_activity_id(\1.organization_id)','gi');
  v_new:=regexp_replace(v_new,'from public\.fiscal_periods[[:space:]]+where organization_id[[:space:]]*=[[:space:]]*(v_[a-z_]+)\.organization_id',
   'from public.fiscal_periods where organization_id = \1.organization_id and activity_type_id = public.oday_current_activity_id(\1.organization_id)','gi');
  if v_new is distinct from v_def then execute v_new; end if;
 end loop;
end;
$block$;

create or replace function public.oday_guard_negative_inventory()
returns trigger language plpgsql set search_path=''
as $function$
declare v_allow_negative boolean; v_on_hand numeric(20,6); v_lock_key bigint; v_activity uuid;
begin
 if new.quantity_out<=0 then return new; end if;
 v_lock_key:=hashtextextended(new.organization_id::text||':'||new.warehouse_id::text||':'||new.product_id::text,0);
 perform pg_advisory_xact_lock(v_lock_key);
 select b.activity_type_id into v_activity from public.branches b where b.id=new.branch_id and b.organization_id=new.organization_id;
 select coalesce(os.allow_negative_stock,false) into v_allow_negative from public.organization_settings os
 where os.organization_id=new.organization_id and os.activity_type_id=v_activity;
 if coalesce(v_allow_negative,false) then return new; end if;
 select coalesce(sum(im.quantity_in-im.quantity_out),0) into v_on_hand from public.inventory_movements im
 where im.organization_id=new.organization_id and im.warehouse_id=new.warehouse_id and im.product_id=new.product_id;
 if new.quantity_out>v_on_hand then raise exception 'Insufficient stock: available %, requested %',v_on_hand,new.quantity_out; end if;
 return new;
end;
$function$;
