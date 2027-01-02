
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
      or exists (select 1 from public.organization_currency_rates where organization_id=old.id)
      then raise exception 'Organization currency cannot be changed after accounting activity or exchange rates have been configured';
    end if;
  end if;

  if new.fiscal_year_start_month is distinct from old.fiscal_year_start_month
    and exists (select 1 from public.fiscal_years where organization_id=old.id) then
    raise exception 'Fiscal year start month cannot be changed after fiscal years have been initialized';
  end if;
  return new;
end;
$function$;
