
create or replace function public.oday_validate_return_source_date()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_source_date date;
begin
  if tg_table_name='sales_returns' then
    select invoice_date into v_source_date from public.sales_invoices
    where organization_id=new.organization_id and id=new.original_invoice_id;
  else
    select bill_date into v_source_date from public.purchase_bills
    where organization_id=new.organization_id and id=new.original_bill_id;
  end if;
  if v_source_date is null then raise exception 'Original source document was not found'; end if;
  if new.return_date<v_source_date then raise exception 'Return date cannot precede the original document date'; end if;
  return new;
end;
$function$;

create trigger sales_returns_source_date_guard
before insert or update of organization_id,original_invoice_id,return_date on public.sales_returns
for each row execute function public.oday_validate_return_source_date();

create trigger purchase_returns_source_date_guard
before insert or update of organization_id,original_bill_id,return_date on public.purchase_returns
for each row execute function public.oday_validate_return_source_date();

revoke all on function public.oday_validate_return_source_date() from public,anon,authenticated;
