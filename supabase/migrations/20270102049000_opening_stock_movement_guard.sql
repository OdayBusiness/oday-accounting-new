
create or replace function public.oday_guard_opening_balance_batch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_expected bigint;
  v_actual bigint;
begin
  if tg_op='DELETE' then
    if old.status<>'draft' then raise exception 'Only draft opening balance batches can be deleted'; end if;
    return old;
  end if;
  if tg_op='UPDATE' then
    if old.status<>'draft' then raise exception 'Posted or cancelled opening balance batches are immutable'; end if;
    if new.organization_id<>old.organization_id or new.id<>old.id then
      raise exception 'Opening balance batch identity cannot be changed';
    end if;
  elsif tg_op='INSERT' and new.status<>'draft' then
    raise exception 'Opening balance batches must be created as drafts';
  end if;

  if new.status='posted' then
    if new.journal_entry_id is null or not exists (
      select 1 from public.journal_entries j
      where j.id=new.journal_entry_id and j.organization_id=new.organization_id
        and j.status='posted' and j.source_module='opening_balance' and j.source_id=new.id
    ) then raise exception 'Opening balances can only be posted by their completed accounting entry'; end if;

    select count(*) into v_expected from public.opening_balance_lines
    where organization_id=new.organization_id and batch_id=new.id and line_type='inventory';
    select count(*) into v_actual from public.inventory_movements
    where organization_id=new.organization_id and source_module='opening_balance'
      and source_id=new.id and movement_type='opening';
    if v_expected<>v_actual then raise exception 'Opening balance batch is missing required inventory movements'; end if;
  end if;
  return new;
end;
$function$;
