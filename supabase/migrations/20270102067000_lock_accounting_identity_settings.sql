
create or replace function public.oday_guard_organization_accounting_identity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.currency_code is distinct from old.currency_code then
    if exists (select 1 from public.journal_entries where organization_id=old.id and status='posted')
      or exists (select 1 from public.sales_invoices where organization_id=old.id and status in ('posted','partially_paid','paid'))
      or exists (select 1 from public.purchase_bills where organization_id=old.id and status in ('posted','partially_paid','paid'))
      or exists (select 1 from public.expenses where organization_id=old.id and status='posted')
      or exists (select 1 from public.cash_transactions where organization_id=old.id and status='posted')
      or exists (select 1 from public.sales_returns where organization_id=old.id and status='posted')
      or exists (select 1 from public.purchase_returns where organization_id=old.id and status='posted')
      then raise exception 'Organization currency cannot be changed after accounting transactions have been posted';
    end if;
  end if;

  if new.fiscal_year_start_month is distinct from old.fiscal_year_start_month
    and exists (select 1 from public.fiscal_years where organization_id=old.id) then
    raise exception 'Fiscal year start month cannot be changed after fiscal years have been initialized';
  end if;
  return new;
end;
$function$;

create or replace function public.oday_sync_organization_base_currency()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.currency_code is distinct from old.currency_code then
    update public.organization_settings
    set base_currency=new.currency_code
    where organization_id=new.id;
  end if;
  return new;
end;
$function$;

create or replace function public.oday_validate_settings_base_currency()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if not exists (
    select 1 from public.organizations o
    where o.id=new.organization_id and btrim(o.currency_code)=btrim(new.base_currency::text)
  ) then
    raise exception 'Accounting base currency must match the organization currency';
  end if;
  return new;
end;
$function$;

create trigger organizations_accounting_identity_guard
before update of currency_code,fiscal_year_start_month on public.organizations
for each row execute function public.oday_guard_organization_accounting_identity();

create trigger organizations_sync_base_currency
after update of currency_code on public.organizations
for each row execute function public.oday_sync_organization_base_currency();

create trigger organization_settings_base_currency_guard
before insert or update of organization_id,base_currency on public.organization_settings
for each row execute function public.oday_validate_settings_base_currency();

revoke all on function public.oday_guard_organization_accounting_identity() from public,anon,authenticated;
revoke all on function public.oday_sync_organization_base_currency() from public,anon,authenticated;
revoke all on function public.oday_validate_settings_base_currency() from public,anon,authenticated;
