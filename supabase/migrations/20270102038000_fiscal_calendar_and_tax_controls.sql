
create or replace function public.oday_guard_fiscal_calendar_overlap()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_table_name='fiscal_years' then
    if tg_op='INSERT' and new.status<>'open' then
      raise exception 'New fiscal years must start open';
    end if;
    if exists (
      select 1 from public.fiscal_years y
      where y.organization_id=new.organization_id
        and y.id is distinct from new.id
        and daterange(y.starts_on,y.ends_on,'[]') && daterange(new.starts_on,new.ends_on,'[]')
    ) then raise exception 'Fiscal years for the same organization cannot overlap'; end if;
  elsif tg_table_name='fiscal_periods' then
    if tg_op='INSERT' and new.status<>'open' then
      raise exception 'New fiscal periods must start open';
    end if;
    if exists (
      select 1 from public.fiscal_periods p
      where p.organization_id=new.organization_id
        and p.id is distinct from new.id
        and daterange(p.starts_on,p.ends_on,'[]') && daterange(new.starts_on,new.ends_on,'[]')
    ) then raise exception 'Fiscal periods for the same organization cannot overlap'; end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists fiscal_years_no_overlap on public.fiscal_years;
create trigger fiscal_years_no_overlap before insert or update on public.fiscal_years
for each row execute function public.oday_guard_fiscal_calendar_overlap();
drop trigger if exists fiscal_periods_no_overlap on public.fiscal_periods;
create trigger fiscal_periods_no_overlap before insert or update on public.fiscal_periods
for each row execute function public.oday_guard_fiscal_calendar_overlap();

create or replace function public.oday_validate_tax_code()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.effective_to is not null and new.effective_to<new.effective_from then
    raise exception 'Tax code end date cannot precede its start date';
  end if;
  if new.is_inclusive then
    raise exception 'Inclusive tax calculation is not enabled; configure tax codes as exclusive';
  end if;
  if new.rate>0 and new.tax_account_id is null then
    raise exception 'Tax codes with a positive rate require a configured VAT control account';
  end if;
  if new.tax_account_id is not null and not exists (
    select 1 from public.chart_of_accounts a
    where a.organization_id=new.organization_id and a.id=new.tax_account_id
      and a.account_type in ('asset','liability') and a.is_active and not a.is_group
  ) then raise exception 'Tax account must be an active posting asset or liability account'; end if;

  if tg_op='UPDATE' or tg_op='DELETE' then
    if exists (
      select 1 from public.sales_invoice_lines l join public.sales_invoices h
        on h.organization_id=l.organization_id and h.id=l.invoice_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id
        and h.status in ('posted','partially_paid','paid')
    ) or exists (
      select 1 from public.purchase_bill_lines l join public.purchase_bills h
        on h.organization_id=l.organization_id and h.id=l.bill_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id
        and h.status in ('posted','partially_paid','paid')
    ) or exists (
      select 1 from public.sales_return_lines l join public.sales_returns h
        on h.organization_id=l.organization_id and h.id=l.sales_return_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id and h.status='posted'
    ) or exists (
      select 1 from public.purchase_return_lines l join public.purchase_returns h
        on h.organization_id=l.organization_id and h.id=l.purchase_return_id
      where l.organization_id=old.organization_id and l.tax_code_id=old.id and h.status='posted'
    ) then
      raise exception 'A tax code used by a posted document cannot be changed or deleted';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

drop trigger if exists tax_codes_validation on public.tax_codes;
create trigger tax_codes_validation before insert or update or delete on public.tax_codes
for each row execute function public.oday_validate_tax_code();

revoke all on function public.oday_guard_fiscal_calendar_overlap() from public,anon,authenticated;
revoke all on function public.oday_validate_tax_code() from public,anon,authenticated;
