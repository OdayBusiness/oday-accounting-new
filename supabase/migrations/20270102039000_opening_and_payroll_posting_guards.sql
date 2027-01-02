
create or replace function public.oday_guard_opening_balance_batch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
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

  if new.status='posted' and (new.journal_entry_id is null or not exists (
    select 1 from public.journal_entries j
    where j.id=new.journal_entry_id and j.organization_id=new.organization_id
      and j.status='posted' and j.source_module='opening_balance' and j.source_id=new.id
  )) then
    raise exception 'Opening balances can only be posted by their completed accounting entry';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_guard_opening_balance_batches on public.opening_balance_batches;
create trigger trg_guard_opening_balance_batches
before insert or update or delete on public.opening_balance_batches
for each row execute function public.oday_guard_opening_balance_batch();

create or replace function public.oday_guard_posted_payroll_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_run_id uuid;
  v_status text;
begin
  if tg_table_name='payroll_runs' then
    if tg_op='DELETE' then
      if old.status in ('posted','cancelled') then raise exception 'Posted or cancelled payroll records are immutable'; end if;
      return old;
    end if;
    if tg_op='UPDATE' and old.status in ('posted','cancelled') then
      raise exception 'Posted or cancelled payroll records are immutable';
    end if;
    if tg_op='INSERT' and new.status<>'draft' then
      raise exception 'Payroll runs must be created as drafts';
    end if;
    if new.status='posted' and (new.journal_entry_id is null or not exists (
      select 1 from public.journal_entries j
      where j.id=new.journal_entry_id and j.organization_id=new.organization_id
        and j.status='posted' and j.source_module='payroll' and j.source_id=new.id
    )) then
      raise exception 'Payroll runs can only be posted by their completed accounting entry';
    end if;
    return new;
  else
    v_run_id:=case when tg_op='DELETE' then old.payroll_run_id else new.payroll_run_id end;
    select status into v_status from public.payroll_runs where id=v_run_id;
    if v_status in ('posted','cancelled') then
      raise exception 'Posted or cancelled payroll records are immutable';
    end if;
    if tg_op='DELETE' then return old; end if;
    return new;
  end if;
end;
$function$;

drop trigger if exists payroll_runs_posted_immutable on public.payroll_runs;
create trigger payroll_runs_posted_immutable
before insert or update or delete on public.payroll_runs
for each row execute function public.oday_guard_posted_payroll_mutation();

create or replace function public.oday_guard_fiscal_close_opening_batches()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.status='closed' then
    if tg_table_name='fiscal_periods' and exists (
      select 1 from public.opening_balance_batches b
      where b.organization_id=new.organization_id and b.effective_date between new.starts_on and new.ends_on
        and b.status='draft'
    ) then raise exception 'Cannot close a fiscal period while draft opening balance batches remain'; end if;

    if tg_table_name='fiscal_years' and exists (
      select 1 from public.opening_balance_batches b
      where b.organization_id=new.organization_id and b.effective_date between new.starts_on and new.ends_on
        and b.status='draft'
    ) then raise exception 'Cannot close a fiscal year while draft opening balance batches remain'; end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists fiscal_periods_opening_batch_close_guard on public.fiscal_periods;
create trigger fiscal_periods_opening_batch_close_guard
before update of status on public.fiscal_periods
for each row execute function public.oday_guard_fiscal_close_opening_batches();

drop trigger if exists fiscal_years_opening_batch_close_guard on public.fiscal_years;
create trigger fiscal_years_opening_batch_close_guard
before update of status on public.fiscal_years
for each row execute function public.oday_guard_fiscal_close_opening_batches();

revoke all on function public.oday_guard_opening_balance_batch() from public,anon,authenticated;
revoke all on function public.oday_guard_fiscal_close_opening_batches() from public,anon,authenticated;
