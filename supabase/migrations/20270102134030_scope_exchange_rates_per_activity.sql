alter table public.organization_currency_rates add column if not exists activity_type_id uuid;
update public.organization_currency_rates r set activity_type_id=o.activity_type_id
from public.organizations o where o.id=r.organization_id and r.activity_type_id is null;
alter table public.organization_currency_rates alter column activity_type_id set not null;
do $$
begin
 if not exists(select 1 from pg_constraint where conname='organization_currency_rates_org_activity_fk' and conrelid='public.organization_currency_rates'::regclass) then
  alter table public.organization_currency_rates add constraint organization_currency_rates_org_activity_fk
   foreign key (organization_id,activity_type_id) references public.organization_activities(organization_id,activity_type_id) on delete restrict;
 end if;
 if exists(select 1 from pg_constraint where conname='organization_currency_rates_organization_id_currency_code_r_key' and conrelid='public.organization_currency_rates'::regclass) then
  alter table public.organization_currency_rates drop constraint organization_currency_rates_organization_id_currency_code_r_key;
 end if;
 if not exists(select 1 from pg_constraint where conname='organization_currency_rates_org_activity_currency_date_key' and conrelid='public.organization_currency_rates'::regclass) then
  alter table public.organization_currency_rates add constraint organization_currency_rates_org_activity_currency_date_key unique(organization_id,activity_type_id,currency_code,rate_date);
 end if;
end $$;
drop policy if exists organization_currency_rates_selected_activity_enforced on public.organization_currency_rates;
create policy organization_currency_rates_selected_activity_enforced on public.organization_currency_rates as restrictive for all to authenticated
using (public.oday_is_platform_admin() or activity_type_id=public.oday_current_activity_id(organization_id))
with check (public.oday_is_platform_admin() or activity_type_id=public.oday_current_activity_id(organization_id));

do $$
declare v_signature text; v_definition text;
begin
 foreach v_signature in array array[
  'public.oday_post_allocated_cash_transaction(uuid)',
  'public.oday_post_cash_transaction(uuid)',
  'public.oday_post_expense(uuid)',
  'public.oday_post_purchase_bill(uuid)',
  'public.oday_post_sales_invoice(uuid)'
 ] loop
  v_definition:=pg_get_functiondef(to_regprocedure(v_signature));
  v_definition:=replace(v_definition,'where organization_id=v_tx.organization_id and currency_code=',
   'where organization_id=v_tx.organization_id and activity_type_id=public.oday_current_activity_id(v_tx.organization_id) and currency_code=');
  v_definition:=replace(v_definition,'where organization_id=v_exp.organization_id and currency_code=',
   'where organization_id=v_exp.organization_id and activity_type_id=public.oday_current_activity_id(v_exp.organization_id) and currency_code=');
  v_definition:=replace(v_definition,'where organization_id=v_bill.organization_id and currency_code=',
   'where organization_id=v_bill.organization_id and activity_type_id=public.oday_current_activity_id(v_bill.organization_id) and currency_code=');
  v_definition:=replace(v_definition,'where organization_id=v_invoice.organization_id and currency_code=',
   'where organization_id=v_invoice.organization_id and activity_type_id=public.oday_current_activity_id(v_invoice.organization_id) and currency_code=');
  execute v_definition;
 end loop;
 v_definition:=pg_get_functiondef('public.oday_post_journal_entry(uuid)'::regprocedure);
 v_definition:=replace(v_definition,'where cr.organization_id = v_entry.organization_id',
  'where cr.organization_id = v_entry.organization_id' || chr(10) || '      and cr.activity_type_id = public.oday_current_activity_id(v_entry.organization_id)');
 v_definition:=replace(v_definition,'where os.organization_id = v_entry.organization_id;',
  'where os.organization_id = v_entry.organization_id and os.activity_type_id = public.oday_current_activity_id(v_entry.organization_id);');
 v_definition:=replace(v_definition,'and fp.organization_id = v_entry.organization_id',
  'and fp.organization_id = v_entry.organization_id and fp.activity_type_id = public.oday_current_activity_id(v_entry.organization_id)');
 v_definition:=replace(v_definition,'on ca.organization_id = jl.organization_id and ca.id = jl.account_id',
  'on ca.organization_id = jl.organization_id and ca.id = jl.account_id and ca.activity_type_id = public.oday_current_activity_id(v_entry.organization_id)');
 execute v_definition;
end $$;
