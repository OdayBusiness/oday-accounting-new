create or replace function public.oday_validate_opening_balance_line_branch()
returns trigger
language plpgsql
set search_path to ''
as $function$
declare
 v_batch_branch_id uuid;
begin
 select b.branch_id into v_batch_branch_id
 from public.opening_balance_batches b
 where b.id=new.batch_id and b.organization_id=new.organization_id;

 if not found or v_batch_branch_id is null then
  raise exception 'Opening balance line requires a batch assigned to an active branch';
 end if;

 if new.cash_account_id is not null and not exists(
  select 1 from public.cash_accounts ca
  where ca.id=new.cash_account_id
   and ca.organization_id=new.organization_id
   and ca.branch_id=v_batch_branch_id
 ) then
  raise exception 'Opening balance cash account must belong to the batch branch';
 end if;

 if new.warehouse_id is not null and not exists(
  select 1 from public.warehouses w
  where w.id=new.warehouse_id
   and w.organization_id=new.organization_id
   and w.branch_id=v_batch_branch_id
   and w.is_active
 ) then
  raise exception 'Opening inventory warehouse must belong to the batch branch';
 end if;

 return new;
end;
$function$;

drop trigger if exists opening_balance_lines_branch_reference_guard on public.opening_balance_lines;

create trigger opening_balance_lines_branch_reference_guard
before insert or update of organization_id, batch_id, cash_account_id, warehouse_id
on public.opening_balance_lines
for each row
execute function public.oday_validate_opening_balance_line_branch();