
create or replace function public.oday_assign_party_control_accounts()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_receivable uuid;
  v_payable uuid;
begin
  if new.party_type not in ('customer','both') then
    new.receivable_account_id:=null;
  elsif new.receivable_account_id is null then
    select id into v_receivable from public.chart_of_accounts
    where organization_id=new.organization_id and account_code='1200'
      and account_type='asset' and normal_balance='debit' and is_active and not is_group;
    if v_receivable is null then raise exception 'Create or activate the customer receivable account before adding customers'; end if;
    new.receivable_account_id:=v_receivable;
  end if;

  if new.party_type not in ('supplier','both') then
    new.payable_account_id:=null;
  elsif new.payable_account_id is null then
    select id into v_payable from public.chart_of_accounts
    where organization_id=new.organization_id and account_code='2110'
      and account_type='liability' and normal_balance='credit' and is_active and not is_group;
    if v_payable is null then raise exception 'Create or activate the supplier payable account before adding suppliers'; end if;
    new.payable_account_id:=v_payable;
  end if;

  if new.receivable_account_id is not null and not exists (
    select 1 from public.chart_of_accounts
    where organization_id=new.organization_id and id=new.receivable_account_id
      and account_type='asset' and normal_balance='debit' and is_active and not is_group
  ) then raise exception 'Customer receivable account must be an active posting asset account'; end if;

  if new.payable_account_id is not null and not exists (
    select 1 from public.chart_of_accounts
    where organization_id=new.organization_id and id=new.payable_account_id
      and account_type='liability' and normal_balance='credit' and is_active and not is_group
  ) then raise exception 'Supplier payable account must be an active posting liability account'; end if;

  return new;
end;
$function$;
