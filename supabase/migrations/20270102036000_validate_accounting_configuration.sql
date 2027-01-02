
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

  return new;
end;
$function$;

drop trigger if exists organization_settings_accounting_validation on public.organization_settings;
create trigger organization_settings_accounting_validation
before insert or update on public.organization_settings
for each row execute function public.oday_validate_organization_accounting_settings();

create or replace function public.oday_validate_cash_account_ledger()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if not exists (
    select 1 from public.chart_of_accounts a
    where a.organization_id=new.organization_id and a.id=new.account_id
      and a.account_type='asset' and a.normal_balance='debit'
      and a.is_active and not a.is_group
  ) then raise exception 'Cash, bank, card, and wallet accounts must link to an active posting asset account'; end if;
  return new;
end;
$function$;

drop trigger if exists cash_accounts_ledger_validation on public.cash_accounts;
create trigger cash_accounts_ledger_validation
before insert or update of organization_id,account_id on public.cash_accounts
for each row execute function public.oday_validate_cash_account_ledger();

create or replace function public.oday_validate_product_ledger_accounts()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.inventory_account_id is not null and not exists (
    select 1 from public.chart_of_accounts a where a.organization_id=new.organization_id
      and a.id=new.inventory_account_id and a.account_type='asset'
      and a.normal_balance='debit' and a.is_active and not a.is_group
  ) then raise exception 'Product inventory account must be an active posting asset account'; end if;

  if new.revenue_account_id is not null and not exists (
    select 1 from public.chart_of_accounts a where a.organization_id=new.organization_id
      and a.id=new.revenue_account_id and a.account_type='revenue'
      and a.normal_balance='credit' and a.is_active and not a.is_group
  ) then raise exception 'Product revenue account must be an active posting revenue account'; end if;

  if new.cogs_account_id is not null and not exists (
    select 1 from public.chart_of_accounts a where a.organization_id=new.organization_id
      and a.id=new.cogs_account_id and a.account_type='expense'
      and a.normal_balance='debit' and a.is_active and not a.is_group
  ) then raise exception 'Product cost account must be an active posting expense account'; end if;

  return new;
end;
$function$;

drop trigger if exists products_ledger_validation on public.products;
create trigger products_ledger_validation
before insert or update of organization_id,inventory_account_id,revenue_account_id,cogs_account_id
on public.products
for each row execute function public.oday_validate_product_ledger_accounts();

revoke all on function public.oday_validate_organization_accounting_settings() from public,anon,authenticated;
revoke all on function public.oday_validate_cash_account_ledger() from public,anon,authenticated;
revoke all on function public.oday_validate_product_ledger_accounts() from public,anon,authenticated;
