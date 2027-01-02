
create or replace function public.oday_initialize_org_accounting()
returns trigger
language plpgsql
security definer
set search_path = ''
as $init$
declare
  v_asset_id uuid;
  v_current_asset_id uuid;
  v_liability_id uuid;
  v_equity_id uuid;
  v_revenue_id uuid;
  v_expense_id uuid;
  v_year_id uuid;
  v_year_start date;
  v_year_end date;
  v_cash_account_id uuid;
  v_year_name text;
begin
  insert into public.organization_settings(organization_id,base_currency,fiscal_year_start_month)
  values(new.id,new.currency_code,new.fiscal_year_start_month)
  on conflict (organization_id) do nothing;

  insert into public.chart_of_accounts(organization_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
  values
    (new.id,'1000','الأصول','asset','debit',true,false),
    (new.id,'2000','الالتزامات','liability','credit',true,false),
    (new.id,'3000','حقوق الملكية','equity','credit',true,false),
    (new.id,'4000','الإيرادات','revenue','credit',true,false),
    (new.id,'5000','المصروفات والتكاليف','expense','debit',true,false)
  on conflict (organization_id,account_code) do nothing;

  select id into v_asset_id from public.chart_of_accounts where organization_id=new.id and account_code='1000';
  select id into v_liability_id from public.chart_of_accounts where organization_id=new.id and account_code='2000';
  select id into v_equity_id from public.chart_of_accounts where organization_id=new.id and account_code='3000';
  select id into v_revenue_id from public.chart_of_accounts where organization_id=new.id and account_code='4000';
  select id into v_expense_id from public.chart_of_accounts where organization_id=new.id and account_code='5000';

  insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
  values
    (new.id,v_asset_id,'1100','الأصول المتداولة','asset','debit',true,false),
    (new.id,v_liability_id,'2100','الالتزامات المتداولة','liability','credit',true,false),
    (new.id,v_equity_id,'3100','رأس المال والأرباح','equity','credit',true,false)
  on conflict (organization_id,account_code) do nothing;

  select id into v_current_asset_id from public.chart_of_accounts where organization_id=new.id and account_code='1100';

  insert into public.chart_of_accounts(organization_id,parent_id,account_code,name_ar,account_type,normal_balance,is_group,allow_manual_entries)
  values
    (new.id,v_current_asset_id,'1110','الصندوق','asset','debit',false,true),
    (new.id,v_current_asset_id,'1120','البنوك','asset','debit',false,true),
    (new.id,v_current_asset_id,'1130','حسابات بطاقات الدفع','asset','debit',false,true),
    (new.id,v_current_asset_id,'1200','العملاء والذمم المدينة','asset','debit',false,true),
    (new.id,v_current_asset_id,'1300','المخزون','asset','debit',false,true),
    (new.id,v_current_asset_id,'1400','ضريبة القيمة المضافة المدخلة','asset','debit',false,true),
    (new.id,v_liability_id,'2110','الموردون والذمم الدائنة','liability','credit',false,true),
    (new.id,v_liability_id,'2120','ضريبة القيمة المضافة المستحقة','liability','credit',false,true),
    (new.id,v_equity_id,'3110','رأس المال','equity','credit',false,true),
    (new.id,v_equity_id,'3120','الأرباح المحتجزة','equity','credit',false,true),
    (new.id,v_revenue_id,'4100','المبيعات','revenue','credit',false,true),
    (new.id,v_revenue_id,'4200','مردودات ومسموحات المبيعات','revenue','debit',false,true),
    (new.id,v_expense_id,'5100','تكلفة البضاعة المباعة','expense','debit',false,true),
    (new.id,v_expense_id,'5200','المصروفات التشغيلية','expense','debit',false,true),
    (new.id,v_expense_id,'5300','الرواتب والأجور','expense','debit',false,true)
  on conflict (organization_id,account_code) do nothing;

  v_year_start := make_date(
    extract(year from current_date)::integer
      - case when extract(month from current_date)::integer < new.fiscal_year_start_month then 1 else 0 end,
    new.fiscal_year_start_month,1
  );
  v_year_end := (v_year_start + interval '1 year - 1 day')::date;
  v_year_name := case
    when extract(year from v_year_start)=extract(year from v_year_end)
      then extract(year from v_year_start)::text
    else extract(year from v_year_start)::text||'/'||extract(year from v_year_end)::text
  end;

  insert into public.fiscal_years(organization_id,name,starts_on,ends_on,status)
  values(new.id,v_year_name,v_year_start,v_year_end,'open')
  on conflict (organization_id,name) do nothing
  returning id into v_year_id;

  if v_year_id is null then
    select id into v_year_id from public.fiscal_years
    where organization_id=new.id and name=v_year_name;
  end if;

  insert into public.fiscal_periods(organization_id,fiscal_year_id,name,starts_on,ends_on,status)
  select new.id,v_year_id,to_char(v_year_start + (g.n || ' months')::interval,'YYYY-MM'),
         (v_year_start + (g.n || ' months')::interval)::date,
         (v_year_start + ((g.n + 1) || ' months')::interval - interval '1 day')::date,
         'open'
  from generate_series(0,11) as g(n)
  on conflict (organization_id,fiscal_year_id,name) do nothing;

  insert into public.warehouses(organization_id,code,name,is_default,is_active)
  values(new.id,'MAIN','المستودع الرئيسي',true,true)
  on conflict (organization_id,code) do nothing;

  select id into v_cash_account_id from public.chart_of_accounts
  where organization_id=new.id and account_code='1110';

  insert into public.cash_accounts(organization_id,account_id,code,name,account_kind,is_active)
  values(new.id,v_cash_account_id,'CASH-001','الصندوق الرئيسي','cash',true)
  on conflict (organization_id,code) do nothing;

  return new;
end;
$init$;

drop trigger if exists trg_organizations_initialize_accounting on public.organizations;
create trigger trg_organizations_initialize_accounting
after insert on public.organizations
for each row execute function public.oday_initialize_org_accounting();

revoke all on function public.oday_initialize_org_accounting() from public, anon, authenticated;
