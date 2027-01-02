
create or replace function public.oday_validate_cash_allocation_party_type(p_party_type text,p_transaction_type text)
returns boolean
language sql
immutable
as $function$
  select case
    when p_transaction_type='receipt' then p_party_type in ('customer','both')
    when p_transaction_type='payment' then p_party_type in ('supplier','both')
    else false
  end;
$function$;
