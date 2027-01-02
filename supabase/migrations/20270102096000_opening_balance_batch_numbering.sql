
alter table public.document_sequences
  drop constraint if exists document_sequences_document_type_check;
alter table public.document_sequences
  add constraint document_sequences_document_type_check
  check (document_type = any(array[
    'journal','sales_invoice','purchase_bill','expense','receipt','payment',
    'sales_return','purchase_return','opening_balance'
  ]::text[]));

create or replace function public.oday_assign_opening_balance_number()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.batch_number is null then
    new.batch_number:=public.oday_next_document_number(
      new.organization_id,new.branch_id,'opening_balance'
    );
  end if;
  return new;
end;
$function$;

create trigger opening_balance_batches_number
before insert on public.opening_balance_batches
for each row execute function public.oday_assign_opening_balance_number();

revoke all on function public.oday_assign_opening_balance_number() from public,anon,authenticated;
