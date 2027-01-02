-- Fiscal closing must consider every draft operational document belonging to this activity.
do $block$
declare v_def text; v_new text; v_add text;
begin
 select pg_get_functiondef('public.oday_set_fiscal_period_status(uuid,text)'::regprocedure) into v_def;
 v_add:=
  '   or exists(select 1 from public.inventory_adjustments i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.adjustment_date between v_period.starts_on and v_period.ends_on and i.status=''draft'')' || chr(10) ||
  '   or exists(select 1 from public.inventory_transfers i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.transfer_date between v_period.starts_on and v_period.ends_on and i.status=''draft'')' || chr(10) ||
  '   or exists(select 1 from public.production_orders i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.order_date between v_period.starts_on and v_period.ends_on and i.status=''draft'')' || chr(10) ||
  '   or exists(select 1 from public.opening_balance_batches i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.effective_date between v_period.starts_on and v_period.ends_on and i.status=''draft'')' || chr(10);
 v_new:=replace(v_def,'   or exists(select 1 from public.purchase_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.return_date between v_period.starts_on and v_period.ends_on and i.status=''draft'')' || chr(10) || '  then raise exception',
 '   or exists(select 1 from public.purchase_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.return_date between v_period.starts_on and v_period.ends_on and i.status=''draft'')' || chr(10) || v_add || '  then raise exception');
 if v_new is distinct from v_def then execute v_new; end if;

 select pg_get_functiondef('public.oday_set_fiscal_year_status(uuid,text)'::regprocedure) into v_def;
 v_add:=
  '   or exists(select 1 from public.inventory_adjustments i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.adjustment_date between v_year.starts_on and v_year.ends_on and i.status=''draft'')' || chr(10) ||
  '   or exists(select 1 from public.inventory_transfers i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.transfer_date between v_year.starts_on and v_year.ends_on and i.status=''draft'')' || chr(10) ||
  '   or exists(select 1 from public.production_orders i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.order_date between v_year.starts_on and v_year.ends_on and i.status=''draft'')' || chr(10) ||
  '   or exists(select 1 from public.opening_balance_batches i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.effective_date between v_year.starts_on and v_year.ends_on and i.status=''draft'')' || chr(10);
 v_new:=replace(v_def,'   or exists(select 1 from public.purchase_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.return_date between v_year.starts_on and v_year.ends_on and i.status=''draft'')' || chr(10) || '  then raise exception',
 '   or exists(select 1 from public.purchase_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.return_date between v_year.starts_on and v_year.ends_on and i.status=''draft'')' || chr(10) || v_add || '  then raise exception');
 if v_new is distinct from v_def then execute v_new; end if;
end;
$block$;
