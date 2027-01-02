
alter table public.payroll_items
  add column if not exists pay_basis text,
  add column if not exists work_units numeric(20,6) not null default 0,
  add column if not exists unit_rate numeric(20,6) not null default 0,
  add column if not exists allowances numeric(20,6) not null default 0,
  add column if not exists overtime_amount numeric(20,6) not null default 0;

create table if not exists public.payroll_work_inputs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  payroll_run_id uuid not null,
  employee_id uuid not null,
  worked_days numeric(20,6) not null default 0 check (worked_days>=0),
  worked_hours numeric(20,6) not null default 0 check (worked_hours>=0),
  overtime_amount numeric(20,6) not null default 0 check (overtime_amount>=0),
  allowances numeric(20,6) not null default 0 check (allowances>=0),
  deductions numeric(20,6) not null default 0 check (deductions>=0),
  notes text,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,payroll_run_id,employee_id),
  foreign key (organization_id,payroll_run_id) references public.payroll_runs(organization_id,id) on delete restrict,
  foreign key (organization_id,employee_id) references public.employees(organization_id,id) on delete restrict
);

create or replace function public.oday_guard_payroll_work_input()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_status text;
  v_org uuid;
  v_run uuid;
begin
  v_org:=case when tg_op='DELETE' then old.organization_id else new.organization_id end;
  v_run:=case when tg_op='DELETE' then old.payroll_run_id else new.payroll_run_id end;
  select status into v_status from public.payroll_runs
  where organization_id=v_org and id=v_run;
  if v_status is distinct from 'draft' then
    raise exception 'Payroll work inputs can only be changed while the payroll run is draft';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$function$;

create trigger payroll_work_inputs_draft_only
before insert or update or delete on public.payroll_work_inputs
for each row execute function public.oday_guard_payroll_work_input();

create or replace function public.oday_rebuild_payroll_run(p_payroll_run_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_run public.payroll_runs%rowtype;
  v_employee record;
  v_input record;
  v_days numeric(20,6);
  v_units numeric(20,6);
  v_gross numeric(20,6);
  v_deductions numeric(20,6);
  v_allowances numeric(20,6);
  v_overtime numeric(20,6);
  v_base_pay numeric(20,6);
  v_items integer:=0;
  v_total_gross numeric(20,6):=0;
  v_total_deductions numeric(20,6):=0;
  v_total_net numeric(20,6):=0;
  v_effective_start date;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_run from public.payroll_runs where id=p_payroll_run_id for update;
  if not found then raise exception 'Payroll run not found'; end if;
  if not public.oday_has_org_role(v_run.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_run.status<>'draft' then raise exception 'Only draft payroll runs can be recalculated'; end if;

  delete from public.payroll_items
  where organization_id=v_run.organization_id and payroll_run_id=v_run.id;

  for v_employee in
    select e.* from public.employees e
    where e.organization_id=v_run.organization_id and e.is_active
      and (e.hire_date is null or e.hire_date<=v_run.period_end)
      and (v_run.branch_id is null or e.branch_id=v_run.branch_id or e.branch_id is null)
    order by e.full_name
  loop
    select * into v_input from public.payroll_work_inputs
    where organization_id=v_run.organization_id and payroll_run_id=v_run.id and employee_id=v_employee.id;

    v_effective_start:=greatest(v_run.period_start,coalesce(v_employee.hire_date,v_run.period_start));
    v_days:=(v_run.period_end-v_effective_start+1)::numeric;
    v_allowances:=coalesce(v_input.allowances,0);
    v_overtime:=coalesce(v_input.overtime_amount,0);
    v_deductions:=coalesce(v_input.deductions,0);
    v_base_pay:=v_employee.base_pay;

    if v_employee.pay_basis='daily' then
      if not found then raise exception 'Enter worked days for daily-paid employee % before recalculating payroll',v_employee.full_name; end if;
      v_units:=coalesce(v_input.worked_days,0);
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    elsif v_employee.pay_basis='hourly' then
      if not found then raise exception 'Enter worked hours for hourly-paid employee % before recalculating payroll',v_employee.full_name; end if;
      v_units:=coalesce(v_input.worked_hours,0);
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    elsif v_employee.pay_basis='weekly' then
      v_units:=round(v_days/7,6);
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    elsif v_employee.pay_basis='monthly' then
      select coalesce(sum(
        1.0 / extract(day from (date_trunc('month',d)::date + interval '1 month - 1 day'))
      ),0)
      into v_units
      from generate_series(v_effective_start::timestamp,v_run.period_end::timestamp,interval '1 day') d;
      v_gross:=round(v_base_pay*v_units+v_overtime+v_allowances,6);
    else
      raise exception 'Unsupported pay basis for employee %',v_employee.full_name;
    end if;

    if v_deductions>v_gross then
      raise exception 'Deductions exceed gross pay for employee %',v_employee.full_name;
    end if;

    insert into public.payroll_items(
      organization_id,payroll_run_id,employee_id,gross_pay,deductions,net_pay,notes,
      pay_basis,work_units,unit_rate,allowances,overtime_amount
    ) values (
      v_run.organization_id,v_run.id,v_employee.id,v_gross,v_deductions,
      round(v_gross-v_deductions,6),v_input.notes,v_employee.pay_basis,v_units,
      v_base_pay,v_allowances,v_overtime
    );

    v_items:=v_items+1;
    v_total_gross:=v_total_gross+v_gross;
    v_total_deductions:=v_total_deductions+v_deductions;
    v_total_net:=v_total_net+v_gross-v_deductions;
  end loop;

  if v_items=0 then raise exception 'No active employees were found for this payroll run'; end if;

  update public.payroll_runs
  set total_gross=round(v_total_gross,6),
      total_deductions=round(v_total_deductions,6),
      total_net=round(v_total_net,6)
  where id=v_run.id and organization_id=v_run.organization_id;

  return v_items;
end;
$function$;

alter table public.payroll_work_inputs enable row level security;
create policy payroll_work_inputs_read on public.payroll_work_inputs
for select to authenticated using (public.oday_is_org_member(organization_id));
create policy payroll_work_inputs_manage on public.payroll_work_inputs
for all to authenticated
using (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]))
with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select,insert,update,delete on public.payroll_work_inputs to authenticated;
revoke all on function public.oday_guard_payroll_work_input() from public,anon,authenticated;
revoke all on function public.oday_rebuild_payroll_run(uuid) from public,anon;
grant execute on function public.oday_rebuild_payroll_run(uuid) to authenticated;
