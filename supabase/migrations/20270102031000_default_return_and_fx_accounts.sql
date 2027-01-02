
create or replace function public.oday_initialize_org_accounting_extensions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_revenue_group uuid;
  v_expense_group uuid;
  v_sales_returns uuid;
  v_purchase_returns uuid;
  v_fx_gain uuid;
  v_fx_loss uuid;
begin
  select id into v_revenue_group from public.chart_of_accounts
  where organization_id=new.id and account_code='4000';
  select id into v_expense_group from public.chart_of_accounts
  where organization_id=new.id and account_code='5000';

  insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
  values
    (new.id,v_revenue_group,'4300','أرباح فروقات العملة','revenue','credit',false,true),
    (new.id,v_expense_group,'5400','خسائر فروقات العملة','expense','debit',false,true),
    (new.id,v_expense_group,'5500','فروقات تكلفة مردودات المشتريات','expense','debit',false,true)
  on conflict (organization_id,account_code) do nothing;

  select id into v_sales_returns from public.chart_of_accounts
  where organization_id=new.id and account_code='4200' and is_active and not is_group;
  select id into v_purchase_returns from public.chart_of_accounts
  where organization_id=new.id and account_code='5500' and is_active and not is_group;
  select id into v_fx_gain from public.chart_of_accounts
  where organization_id=new.id and account_code='4300' and is_active and not is_group;
  select id into v_fx_loss from public.chart_of_accounts
  where organization_id=new.id and account_code='5400' and is_active and not is_group;

  update public.organization_settings
  set sales_returns_account_id=coalesce(sales_returns_account_id,v_sales_returns),
      purchase_returns_account_id=coalesce(purchase_returns_account_id,v_purchase_returns),
      fx_gain_account_id=coalesce(fx_gain_account_id,v_fx_gain),
      fx_loss_account_id=coalesce(fx_loss_account_id,v_fx_loss),
      updated_at=now()
  where organization_id=new.id;

  return new;
end;
$function$;

drop trigger if exists trg_organizations_initialize_accounting_extensions on public.organizations;
create trigger trg_organizations_initialize_accounting_extensions
after insert on public.organizations
for each row execute function public.oday_initialize_org_accounting_extensions();

revoke all on function public.oday_initialize_org_accounting_extensions() from public,anon,authenticated;

insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
select o.id,r.id,'4300','أرباح فروقات العملة','revenue','credit',false,true
from public.organizations o
join public.chart_of_accounts r on r.organization_id=o.id and r.account_code='4000'
on conflict (organization_id,account_code) do nothing;

insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
select o.id,e.id,v.code,v.label,'expense','debit',false,true
from public.organizations o
join public.chart_of_accounts e on e.organization_id=o.id and e.account_code='5000'
cross join (values ('5400','خسائر فروقات العملة'),('5500','فروقات تكلفة مردودات المشتريات')) as v(code,label)
on conflict (organization_id,account_code) do nothing;

update public.organization_settings s
set sales_returns_account_id=coalesce(s.sales_returns_account_id,(select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='4200' and not a.is_group)),
    purchase_returns_account_id=coalesce(s.purchase_returns_account_id,(select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='5500' and not a.is_group)),
    fx_gain_account_id=coalesce(s.fx_gain_account_id,(select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='4300' and not a.is_group)),
    fx_loss_account_id=coalesce(s.fx_loss_account_id,(select id from public.chart_of_accounts a where a.organization_id=s.organization_id and a.account_code='5400' and not a.is_group)),
    updated_at=now();
