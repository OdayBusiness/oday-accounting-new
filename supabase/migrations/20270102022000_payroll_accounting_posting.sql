alter table public.organization_settings
  add column if not exists payroll_expense_account_id uuid,
  add column if not exists payroll_payable_account_id uuid,
  add column if not exists payroll_deductions_account_id uuid;

alter table public.organization_settings
  add constraint organization_settings_payroll_expense_fk
  foreign key (organization_id,payroll_expense_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict;

alter table public.organization_settings
  add constraint organization_settings_payroll_payable_fk
  foreign key (organization_id,payroll_payable_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict;

alter table public.organization_settings
  add constraint organization_settings_payroll_deductions_fk
  foreign key (organization_id,payroll_deductions_account_id)
  references public.chart_of_accounts(organization_id,id) on delete restrict;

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
    v_status:=old.status;
  else
    v_run_id:=case when tg_op='DELETE' then old.payroll_run_id else new.payroll_run_id end;
    select status into v_status from public.payroll_runs where id=v_run_id;
  end if;
  if v_status in ('posted','cancelled') then
    raise exception 'Posted or cancelled payroll records are immutable';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

drop trigger if exists payroll_runs_posted_immutable on public.payroll_runs;
create trigger payroll_runs_posted_immutable
before update or delete on public.payroll_runs
for each row execute function public.oday_guard_posted_payroll_mutation();

drop trigger if exists payroll_items_posted_immutable on public.payroll_items;
create trigger payroll_items_posted_immutable
before insert or update or delete on public.payroll_items
for each row execute function public.oday_guard_posted_payroll_mutation();

create or replace function public.oday_post_payroll_run(p_payroll_run_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_run public.payroll_runs%rowtype;
  v_settings public.organization_settings%rowtype;
  v_base_currency char(3);
  v_period_id uuid;
  v_entry_id uuid;
  v_gross numeric(20,6);
  v_deductions numeric(20,6);
  v_net numeric(20,6);
  v_count integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_run from public.payroll_runs where id=p_payroll_run_id for update;
  if not found then raise exception 'Payroll run not found'; end if;
  if not public.oday_has_org_role(v_run.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_run.status<>'draft' then raise exception 'Only draft payroll runs can be posted'; end if;

  select * into v_settings from public.organization_settings where organization_id=v_run.organization_id;
  if not found then raise exception 'Organization accounting settings are missing'; end if;
  if v_settings.payroll_expense_account_id is null or v_settings.payroll_payable_account_id is null then
    raise exception 'Configure payroll expense and salary payable accounts before posting payroll';
  end if;

  if v_run.period_end<v_run.period_start then raise exception 'Invalid payroll period'; end if;
  select id into v_period_id from public.fiscal_periods
  where organization_id=v_run.organization_id and status='open'
    and v_run.period_end between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for payroll end date'; end if;

  select count(*),coalesce(sum(gross_pay),0),coalesce(sum(deductions),0),coalesce(sum(net_pay),0)
  into v_count,v_gross,v_deductions,v_net
  from public.payroll_items
  where organization_id=v_run.organization_id and payroll_run_id=v_run.id;

  if v_count=0 then raise exception 'Payroll run must contain at least one employee'; end if;
  if v_gross<=0 or v_net<0 or round(v_gross-v_deductions,6)<>v_net then
    raise exception 'Payroll totals are invalid or unbalanced';
  end if;
  if abs(v_run.total_gross-v_gross)>0.00001 or abs(v_run.total_deductions-v_deductions)>0.00001
    or abs(v_run.total_net-v_net)>0.00001 then
    raise exception 'Payroll run totals do not match payroll item totals';
  end if;
  if v_deductions>0 and v_settings.payroll_deductions_account_id is null then
    raise exception 'Configure the payroll deductions payable account';
  end if;

  if not exists (
    select 1 from public.chart_of_accounts ca
    where ca.id=v_settings.payroll_expense_account_id and ca.organization_id=v_run.organization_id
      and ca.is_active and not ca.is_group
  ) or not exists (
    select 1 from public.chart_of_accounts ca
    where ca.id=v_settings.payroll_payable_account_id and ca.organization_id=v_run.organization_id
      and ca.is_active and not ca.is_group
  ) then raise exception 'Payroll ledger accounts must be active posting accounts'; end if;

  if v_deductions>0 and not exists (
    select 1 from public.chart_of_accounts ca
    where ca.id=v_settings.payroll_deductions_account_id and ca.organization_id=v_run.organization_id
      and ca.is_active and not ca.is_group
  ) then raise exception 'Payroll deductions account must be an active posting account'; end if;

  select base_currency into v_base_currency from public.organization_settings where organization_id=v_run.organization_id;

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_run.organization_id,v_run.branch_id,v_period_id,v_run.period_end,
    'PAY-'||v_run.id::text,'payroll',v_run.id,
    'Payroll for '||v_run.period_start::text||' to '||v_run.period_end::text,
    v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,1,v_settings.payroll_expense_account_id,'Gross payroll expense',v_gross,0);

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,2,v_settings.payroll_payable_account_id,'Net salaries payable',0,v_net);

  if v_deductions>0 then
    insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
    values(v_run.organization_id,v_entry_id,3,v_settings.payroll_deductions_account_id,'Payroll deductions payable',0,v_deductions);
  end if;

  perform public.oday_post_journal_entry(v_entry_id);
  update public.payroll_runs set status='posted',journal_entry_id=v_entry_id,
    total_gross=v_gross,total_deductions=v_deductions,total_net=v_net
  where id=v_run.id;
  return v_entry_id;
end;
$function$;

revoke all on function public.oday_post_payroll_run(uuid) from public,anon;
grant execute on function public.oday_post_payroll_run(uuid) to authenticated;