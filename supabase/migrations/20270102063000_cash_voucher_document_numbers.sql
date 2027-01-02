
create or replace function public.oday_assign_cash_voucher_reference()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_type text;
  v_number bigint;
begin
  if new.reference is null and new.transaction_type in ('receipt','payment') then
    v_type:=new.transaction_type;
    v_number:=public.oday_next_document_number(new.organization_id,v_type,new.branch_id);
    new.reference:=case when v_type='receipt' then 'REC-' else 'PAY-' end||v_number::text;
  end if;
  return new;
end;
$function$;

drop trigger if exists cash_transactions_auto_reference on public.cash_transactions;
create trigger cash_transactions_auto_reference
before insert on public.cash_transactions
for each row execute function public.oday_assign_cash_voucher_reference();

revoke all on function public.oday_assign_cash_voucher_reference() from public,anon,authenticated;
