
create or replace function public.oday_validate_organization_accounting_settings()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.costing_method<>'weighted_average' then
    raise exception 'Only weighted-average inventory costing is currently supported';
  end if;

  if tg_op='UPDATE' and new.base_currency is distinct from old.base_currency then
    if exists (select 1 from public.journal_entries where organization_id=old.organization_id and status='posted')
      or exists (select 1 from public.sales_invoices where organization_id=old.organization_id and status in ('posted','partially_paid','paid'))
      or exists (select 1 from public.purchase_bills where organization_id=old.organization_id and status in ('posted','partially_paid','paid'))
      or exists (select 1 from public.expenses where organization_id=old.organization_id and status='posted')
      or exists (select 1 from public.cash_transactions where organization_id=old.organization_id and status='posted')
      or exists (select 1 from public.sales_returns where organization_id=old.organization_id and status='posted')
      or exists (select 1 from public.purchase_returns where organization_id=old.organization_id and status='posted')
      then raise exception 'Base currency cannot be changed after accounting transactions have been posted';
    end if;
  end if;

  if new.sales_returns_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.sales_returns_account_id and account_type='revenue'
      and normal_balance='debit' and is_active and not is_group
  ) then raise exception 'Sales returns account must be an active debit-nature revenue account'; end if;

  if new.purchase_returns_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.purchase_returns_account_id and account_type='expense'
      and is_active and not is_group
  ) then raise exception 'Purchase returns variance account must be an active posting expense account'; end if;

  if new.fx_gain_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.fx_gain_account_id and account_type='revenue'
      and normal_balance='credit' and is_active and not is_group
  ) then raise exception 'Foreign exchange gain account must be an active credit-nature revenue account'; end if;

  if new.fx_loss_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.fx_loss_account_id and account_type='expense'
      and normal_balance='debit' and is_active and not is_group
  ) then raise exception 'Foreign exchange loss account must be an active debit-nature expense account'; end if;

  if new.payroll_expense_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.payroll_expense_account_id and account_type='expense'
      and normal_balance='debit' and is_active and not is_group
  ) then raise exception 'Payroll expense account must be an active debit-nature expense account'; end if;

  if new.payroll_payable_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.payroll_payable_account_id and account_type='liability'
      and normal_balance='credit' and is_active and not is_group
  ) then raise exception 'Payroll payable account must be an active credit-nature liability account'; end if;

  if new.payroll_deductions_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.payroll_deductions_account_id and account_type='liability'
      and normal_balance='credit' and is_active and not is_group
  ) then raise exception 'Payroll deductions account must be an active credit-nature liability account'; end if;

  if new.inventory_adjustment_account_id is not null and not exists (
    select 1 from public.chart_of_accounts where organization_id=new.organization_id
      and id=new.inventory_adjustment_account_id and account_type='expense'
      and normal_balance='debit' and is_active and not is_group
  ) then raise exception 'Inventory adjustment account must be an active debit-nature expense account'; end if;

  return new;
end;
$function$;

create or replace function public.oday_initialize_org_inventory_accounts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_expense_group uuid;
  v_adjustment_account uuid;
begin
  select id into v_expense_group from public.chart_of_accounts
  where organization_id=new.id and account_code='5000';

  insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
  values(new.id,v_expense_group,'5600','تسويات وفروقات المخزون','expense','debit',false,true)
  on conflict (organization_id,account_code) do nothing;

  select id into v_adjustment_account from public.chart_of_accounts
  where organization_id=new.id and account_code='5600' and is_active and not is_group;

  update public.organization_settings
  set inventory_adjustment_account_id=coalesce(inventory_adjustment_account_id,v_adjustment_account),
      updated_at=now()
  where organization_id=new.id;

  return new;
end;
$function$;

drop trigger if exists trg_organizations_initialize_inventory_accounts on public.organizations;
create trigger trg_organizations_initialize_inventory_accounts
after insert on public.organizations
for each row execute function public.oday_initialize_org_inventory_accounts();

insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
select o.id,e.id,'5600','تسويات وفروقات المخزون','expense','debit',false,true
from public.organizations o
join public.chart_of_accounts e on e.organization_id=o.id and e.account_code='5000'
on conflict (organization_id,account_code) do nothing;

update public.organization_settings s
set inventory_adjustment_account_id=coalesce(s.inventory_adjustment_account_id,
  (select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='5600' and a.is_active and not a.is_group)),
  updated_at=now();

revoke all on function public.oday_initialize_org_inventory_accounts() from public,anon,authenticated;
