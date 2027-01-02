create or replace function public.oday_validate_cash_transaction_account_branch()
returns trigger
language plpgsql
set search_path to ''
as $function$
declare
 v_account_branch_id uuid;
begin
 if new.cash_account_id is null then
  raise exception 'A cash or bank account is required for every cash transaction';
 end if;

 select ca.branch_id into v_account_branch_id
 from public.cash_accounts ca
 where ca.id=new.cash_account_id
  and ca.organization_id=new.organization_id;

 if not found or v_account_branch_id is null then
  raise exception 'Cash or bank account must belong to the same organization and an assigned branch';
 end if;

 if v_account_branch_id is distinct from new.branch_id then
  raise exception 'Cash or bank account must belong to the same branch as the transaction';
 end if;

 return new;
end;
$function$;

drop trigger if exists cash_transactions_z_cash_account_branch_guard on public.cash_transactions;

create trigger cash_transactions_z_cash_account_branch_guard
before insert or update of organization_id, branch_id, cash_account_id
on public.cash_transactions
for each row
execute function public.oday_validate_cash_transaction_account_branch();