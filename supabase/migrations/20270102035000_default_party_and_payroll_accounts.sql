
create or replace function public.oday_assign_party_control_accounts()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_receivable uuid;
  v_payable uuid;
begin
  if new.party_type in ('customer','both') and new.receivable_account_id is null then
    select id into v_receivable from public.chart_of_accounts
    where organization_id=new.organization_id and account_code='1200'
      and account_type='asset' and normal_balance='debit' and is_active and not is_group;
    if v_receivable is null then raise exception 'Create or activate the customer receivable account before adding customers'; end if;
    new.receivable_account_id:=v_receivable;
  end if;

  if new.party_type in ('supplier','both') and new.payable_account_id is null then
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

drop trigger if exists parties_default_control_accounts on public.parties;
create trigger parties_default_control_accounts
before insert or update of party_type,receivable_account_id,payable_account_id,organization_id
on public.parties
for each row execute function public.oday_assign_party_control_accounts();

update public.parties p
set receivable_account_id=coalesce(p.receivable_account_id,(select id from public.chart_of_accounts a
  where a.organization_id=p.organization_id and a.account_code='1200' and a.is_active and not a.is_group)),
    payable_account_id=coalesce(p.payable_account_id,(select id from public.chart_of_accounts a
  where a.organization_id=p.organization_id and a.account_code='2110' and a.is_active and not a.is_group))
where (p.party_type in ('customer','both') and p.receivable_account_id is null)
   or (p.party_type in ('supplier','both') and p.payable_account_id is null);

create or replace function public.oday_initialize_org_payroll_accounts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_liability_group uuid;
  v_expense_group uuid;
  v_payroll_expense uuid;
  v_payroll_payable uuid;
  v_deductions_payable uuid;
begin
  select id into v_liability_group from public.chart_of_accounts
  where organization_id=new.id and account_code='2100';
  select id into v_expense_group from public.chart_of_accounts
  where organization_id=new.id and account_code='5000';

  insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
  values
    (new.id,v_liability_group,'2140','رواتب وأجور مستحقة','liability','credit',false,true),
    (new.id,v_liability_group,'2150','استقطاعات رواتب مستحقة','liability','credit',false,true)
  on conflict (organization_id,account_code) do nothing;

  select id into v_payroll_expense from public.chart_of_accounts
  where organization_id=new.id and account_code='5300' and is_active and not is_group;
  select id into v_payroll_payable from public.chart_of_accounts
  where organization_id=new.id and account_code='2140' and is_active and not is_group;
  select id into v_deductions_payable from public.chart_of_accounts
  where organization_id=new.id and account_code='2150' and is_active and not is_group;

  update public.organization_settings
  set payroll_expense_account_id=coalesce(payroll_expense_account_id,v_payroll_expense),
      payroll_payable_account_id=coalesce(payroll_payable_account_id,v_payroll_payable),
      payroll_deductions_account_id=coalesce(payroll_deductions_account_id,v_deductions_payable),
      updated_at=now()
  where organization_id=new.id;

  return new;
end;
$function$;

drop trigger if exists trg_organizations_initialize_payroll_accounts on public.organizations;
create trigger trg_organizations_initialize_payroll_accounts
after insert on public.organizations
for each row execute function public.oday_initialize_org_payroll_accounts();

insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
select o.id,l.id,v.code,v.label,'liability','credit',false,true
from public.organizations o
join public.chart_of_accounts l on l.organization_id=o.id and l.account_code='2100'
cross join (values ('2140','رواتب وأجور مستحقة'),('2150','استقطاعات رواتب مستحقة')) as v(code,label)
on conflict (organization_id,account_code) do nothing;

update public.organization_settings s
set payroll_expense_account_id=coalesce(s.payroll_expense_account_id,(select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='5300' and not a.is_group)),
    payroll_payable_account_id=coalesce(s.payroll_payable_account_id,(select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='2140' and not a.is_group)),
    payroll_deductions_account_id=coalesce(s.payroll_deductions_account_id,(select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='2150' and not a.is_group)),
    updated_at=now();

revoke all on function public.oday_assign_party_control_accounts() from public,anon,authenticated;
revoke all on function public.oday_initialize_org_payroll_accounts() from public,anon,authenticated;
