
create table if not exists public.payroll_run_payments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  payroll_run_id uuid not null,
  cash_transaction_id uuid not null references public.cash_transactions(id) on delete restrict,
  payment_date date not null,
  amount numeric(20,6) not null check (amount>0),
  journal_entry_id uuid not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (organization_id,id),
  unique (organization_id,cash_transaction_id),
  foreign key (organization_id,payroll_run_id) references public.payroll_runs(organization_id,id) on delete restrict,
  foreign key (organization_id,journal_entry_id) references public.journal_entries(organization_id,id) on delete restrict
);

create index if not exists payroll_run_payments_run_idx
on public.payroll_run_payments(organization_id,payroll_run_id,payment_date);

create or replace function public.oday_guard_payroll_run_payment()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_op in ('UPDATE','DELETE') then
    raise exception 'Payroll payment records are immutable';
  end if;
  if not exists (
    select 1 from public.cash_transactions t
    join public.journal_entries j on j.id=t.journal_entry_id and j.organization_id=t.organization_id
    where t.id=new.cash_transaction_id and t.organization_id=new.organization_id
      and t.status='posted' and j.status='posted' and j.id=new.journal_entry_id
  ) then raise exception 'Payroll payment must reference a posted cash transaction and journal entry'; end if;
  return new;
end;
$function$;

create trigger payroll_run_payments_immutable
before insert or update or delete on public.payroll_run_payments
for each row execute function public.oday_guard_payroll_run_payment();

create or replace function public.oday_pay_payroll_run(
  p_payroll_run_id uuid,
  p_cash_account_id uuid,
  p_amount numeric,
  p_payment_date date,
  p_description text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_run public.payroll_runs%rowtype;
  v_settings public.organization_settings%rowtype;
  v_cash_account uuid;
  v_period_id uuid;
  v_paid numeric(20,6);
  v_outstanding numeric(20,6);
  v_payment_id uuid:=gen_random_uuid();
  v_entry_id uuid;
  v_base_currency char(3);
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'Payment amount must be greater than zero'; end if;
  if p_payment_date is null then raise exception 'Payment date is required'; end if;

  select * into v_run from public.payroll_runs where id=p_payroll_run_id for update;
  if not found then raise exception 'Payroll run not found'; end if;
  if not public.oday_has_org_role(v_run.organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
  if v_run.status<>'posted' then raise exception 'Only posted payroll runs can be paid'; end if;

  select * into v_settings from public.organization_settings where organization_id=v_run.organization_id;
  if not found or v_settings.payroll_payable_account_id is null then raise exception 'Payroll payable account is not configured'; end if;
  v_base_currency:=v_settings.base_currency;

  select account_id into v_cash_account from public.cash_accounts
  where id=p_cash_account_id and organization_id=v_run.organization_id and is_active;
  if v_cash_account is null then raise exception 'Select an active cash or bank account'; end if;

  select id into v_period_id from public.fiscal_periods
  where organization_id=v_run.organization_id and status='open'
    and p_payment_date between starts_on and ends_on limit 1;
  if v_period_id is null then raise exception 'No open fiscal period for payroll payment date'; end if;

  select coalesce(sum(amount),0) into v_paid
  from public.payroll_run_payments
  where organization_id=v_run.organization_id and payroll_run_id=v_run.id;
  v_outstanding:=round(v_run.total_net-v_paid,6);
  if p_amount>v_outstanding+0.00001 then
    raise exception 'Payroll payment exceeds outstanding net salaries: outstanding %',v_outstanding;
  end if;

  insert into public.journal_entries(
    organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,source_id,
    description,currency_code,exchange_rate,status,created_by
  ) values (
    v_run.organization_id,v_run.branch_id,v_period_id,p_payment_date,
    'PAYROLL-PAY-'||v_payment_id::text,'payroll_payment',v_payment_id,
    coalesce(nullif(btrim(p_description),''),'Payroll payment for run '||v_run.id::text),
    v_base_currency,1,'draft',auth.uid()
  ) returning id into v_entry_id;

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,1,v_settings.payroll_payable_account_id,'Settle payroll payable',p_amount,0);

  insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
  values(v_run.organization_id,v_entry_id,2,v_cash_account,'Payroll cash payment',0,p_amount);

  perform public.oday_post_journal_entry(v_entry_id);

  insert into public.cash_transactions(
    organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,
    reference,description,journal_entry_id,created_by,counter_account_id,currency_code,exchange_rate,status
  ) values (
    v_run.organization_id,v_run.branch_id,p_cash_account_id,p_payment_date,'payment',
    p_amount,'PAYROLL-PAY-'||v_payment_id::text,
    coalesce(nullif(btrim(p_description),''),'Payroll payment'),v_entry_id,auth.uid(),
    v_settings.payroll_payable_account_id,v_base_currency,1,'posted'
  );

  insert into public.payroll_run_payments(
    id,organization_id,payroll_run_id,cash_transaction_id,payment_date,amount,journal_entry_id,created_by
  ) select v_payment_id,v_run.organization_id,v_run.id,t.id,p_payment_date,p_amount,v_entry_id,auth.uid()
    from public.cash_transactions t
    where t.organization_id=v_run.organization_id and t.journal_entry_id=v_entry_id;

  return v_payment_id;
end;
$function$;

create or replace view public.oday_payroll_payment_status
with (security_invoker = true)
as
select r.organization_id,r.id as payroll_run_id,r.period_start,r.period_end,r.total_net,
  coalesce(sum(p.amount),0)::numeric(20,6) as paid_amount,
  greatest(r.total_net-coalesce(sum(p.amount),0),0)::numeric(20,6) as outstanding_amount,
  case when coalesce(sum(p.amount),0)>=r.total_net then 'paid'
       when coalesce(sum(p.amount),0)>0 then 'partially_paid'
       else 'unpaid' end as payment_status
from public.payroll_runs r
left join public.payroll_run_payments p on p.organization_id=r.organization_id and p.payroll_run_id=r.id
where r.status='posted'
group by r.organization_id,r.id,r.period_start,r.period_end,r.total_net;

alter table public.payroll_run_payments enable row level security;
create policy payroll_run_payments_read on public.payroll_run_payments
for select to authenticated using (public.oday_is_org_member(organization_id));
create policy payroll_run_payments_manage on public.payroll_run_payments
for insert to authenticated with check (public.oday_has_org_role(organization_id,array['owner','admin','accountant']::text[]));

grant select,insert on public.payroll_run_payments to authenticated;
grant select on public.oday_payroll_payment_status to authenticated;
revoke all on function public.oday_guard_payroll_run_payment() from public,anon,authenticated;
revoke all on function public.oday_pay_payroll_run(uuid,uuid,numeric,date,text) from public,anon;
grant execute on function public.oday_pay_payroll_run(uuid,uuid,numeric,date,text) to authenticated;
