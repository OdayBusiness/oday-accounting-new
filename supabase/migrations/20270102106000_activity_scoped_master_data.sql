-- Isolate organization master data by active business activity.
alter table public.chart_of_accounts add column if not exists activity_type_id uuid;
alter table public.products add column if not exists activity_type_id uuid;
alter table public.parties add column if not exists activity_type_id uuid;
alter table public.tax_codes add column if not exists activity_type_id uuid;
alter table public.organization_settings add column if not exists activity_type_id uuid;
alter table public.fiscal_years add column if not exists activity_type_id uuid;
alter table public.fiscal_periods add column if not exists activity_type_id uuid;

update public.chart_of_accounts x set activity_type_id=o.activity_type_id from public.organizations o where o.id=x.organization_id and x.activity_type_id is null;
update public.products x set activity_type_id=o.activity_type_id from public.organizations o where o.id=x.organization_id and x.activity_type_id is null;
update public.parties x set activity_type_id=o.activity_type_id from public.organizations o where o.id=x.organization_id and x.activity_type_id is null;
update public.tax_codes x set activity_type_id=o.activity_type_id from public.organizations o where o.id=x.organization_id and x.activity_type_id is null;
update public.organization_settings x set activity_type_id=o.activity_type_id from public.organizations o where o.id=x.organization_id and x.activity_type_id is null;
update public.fiscal_years x set activity_type_id=o.activity_type_id from public.organizations o where o.id=x.organization_id and x.activity_type_id is null;
update public.fiscal_periods x set activity_type_id=y.activity_type_id from public.fiscal_years y where y.organization_id=x.organization_id and y.id=x.fiscal_year_id and x.activity_type_id is null;

alter table public.chart_of_accounts alter column activity_type_id set not null;
alter table public.products alter column activity_type_id set not null;
alter table public.parties alter column activity_type_id set not null;
alter table public.tax_codes alter column activity_type_id set not null;
alter table public.organization_settings alter column activity_type_id set not null;
alter table public.fiscal_years alter column activity_type_id set not null;
alter table public.fiscal_periods alter column activity_type_id set not null;

alter table public.chart_of_accounts drop constraint if exists chart_of_accounts_organization_id_account_code_key;
alter table public.chart_of_accounts add constraint chart_of_accounts_org_activity_code_key unique(organization_id,activity_type_id,account_code);
alter table public.chart_of_accounts add constraint chart_of_accounts_org_activity_id_key unique(organization_id,activity_type_id,id);
alter table public.chart_of_accounts drop constraint if exists chart_of_accounts_organization_id_parent_id_fkey;
alter table public.chart_of_accounts add constraint chart_of_accounts_parent_activity_fk foreign key(organization_id,activity_type_id,parent_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;

alter table public.products drop constraint if exists products_organization_id_sku_key;
alter table public.products drop constraint if exists products_organization_id_barcode_key;
alter table public.products add constraint products_org_activity_sku_key unique(organization_id,activity_type_id,sku);
alter table public.products add constraint products_org_activity_barcode_key unique(organization_id,activity_type_id,barcode);
alter table public.products add constraint products_org_activity_id_key unique(organization_id,activity_type_id,id);
alter table public.products drop constraint if exists products_organization_id_inventory_account_id_fkey;
alter table public.products drop constraint if exists products_organization_id_revenue_account_id_fkey;
alter table public.products drop constraint if exists products_organization_id_cogs_account_id_fkey;
alter table public.products add constraint products_inventory_account_activity_fk foreign key(organization_id,activity_type_id,inventory_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.products add constraint products_revenue_account_activity_fk foreign key(organization_id,activity_type_id,revenue_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.products add constraint products_cogs_account_activity_fk foreign key(organization_id,activity_type_id,cogs_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;

alter table public.parties drop constraint if exists parties_organization_id_party_code_key;
alter table public.parties add constraint parties_org_activity_code_key unique(organization_id,activity_type_id,party_code);
alter table public.parties add constraint parties_org_activity_id_key unique(organization_id,activity_type_id,id);
alter table public.parties drop constraint if exists parties_organization_id_receivable_account_id_fkey;
alter table public.parties drop constraint if exists parties_organization_id_payable_account_id_fkey;
alter table public.parties add constraint parties_receivable_account_activity_fk foreign key(organization_id,activity_type_id,receivable_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.parties add constraint parties_payable_account_activity_fk foreign key(organization_id,activity_type_id,payable_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;

alter table public.tax_codes drop constraint if exists tax_codes_organization_id_code_key;
alter table public.tax_codes add constraint tax_codes_org_activity_code_key unique(organization_id,activity_type_id,code);
alter table public.tax_codes add constraint tax_codes_org_activity_id_key unique(organization_id,activity_type_id,id);
alter table public.tax_codes drop constraint if exists tax_codes_tax_account_fk;
alter table public.tax_codes drop constraint if exists tax_codes_sales_tax_account_fk;
alter table public.tax_codes drop constraint if exists tax_codes_purchase_tax_account_fk;
alter table public.tax_codes add constraint tax_codes_tax_account_activity_fk foreign key(organization_id,activity_type_id,tax_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.tax_codes add constraint tax_codes_sales_account_activity_fk foreign key(organization_id,activity_type_id,sales_tax_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.tax_codes add constraint tax_codes_purchase_account_activity_fk foreign key(organization_id,activity_type_id,purchase_tax_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;

alter table public.organization_settings drop constraint if exists organization_settings_organization_id_key;
alter table public.organization_settings add constraint organization_settings_org_activity_key unique(organization_id,activity_type_id);
alter table public.organization_settings drop constraint if exists organization_settings_fx_gain_account_fk;
alter table public.organization_settings drop constraint if exists organization_settings_fx_loss_account_fk;
alter table public.organization_settings drop constraint if exists organization_settings_inventory_adjustment_account_fk;
alter table public.organization_settings drop constraint if exists organization_settings_payroll_deductions_fk;
alter table public.organization_settings drop constraint if exists organization_settings_payroll_expense_fk;
alter table public.organization_settings drop constraint if exists organization_settings_payroll_payable_fk;
alter table public.organization_settings drop constraint if exists organization_settings_purchase_returns_account_fk;
alter table public.organization_settings drop constraint if exists organization_settings_sales_returns_account_fk;
alter table public.organization_settings add constraint org_settings_fx_gain_activity_fk foreign key(organization_id,activity_type_id,fx_gain_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.organization_settings add constraint org_settings_fx_loss_activity_fk foreign key(organization_id,activity_type_id,fx_loss_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.organization_settings add constraint org_settings_inventory_adjustment_activity_fk foreign key(organization_id,activity_type_id,inventory_adjustment_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.organization_settings add constraint org_settings_payroll_deductions_activity_fk foreign key(organization_id,activity_type_id,payroll_deductions_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.organization_settings add constraint org_settings_payroll_expense_activity_fk foreign key(organization_id,activity_type_id,payroll_expense_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.organization_settings add constraint org_settings_payroll_payable_activity_fk foreign key(organization_id,activity_type_id,payroll_payable_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.organization_settings add constraint org_settings_purchase_returns_activity_fk foreign key(organization_id,activity_type_id,purchase_returns_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;
alter table public.organization_settings add constraint org_settings_sales_returns_activity_fk foreign key(organization_id,activity_type_id,sales_returns_account_id) references public.chart_of_accounts(organization_id,activity_type_id,id) on delete restrict;

alter table public.fiscal_years drop constraint if exists fiscal_years_organization_id_name_key;
alter table public.fiscal_years add constraint fiscal_years_org_activity_name_key unique(organization_id,activity_type_id,name);
alter table public.fiscal_years add constraint fiscal_years_org_activity_id_key unique(organization_id,activity_type_id,id);
alter table public.fiscal_periods drop constraint if exists fiscal_periods_organization_id_fiscal_year_id_name_key;
alter table public.fiscal_periods add constraint fiscal_periods_org_activity_year_name_key unique(organization_id,activity_type_id,fiscal_year_id,name);
alter table public.fiscal_periods add constraint fiscal_periods_org_activity_id_key unique(organization_id,activity_type_id,id);
alter table public.fiscal_periods drop constraint if exists fiscal_periods_organization_id_fiscal_year_id_fkey;
alter table public.fiscal_periods add constraint fiscal_periods_year_activity_fk foreign key(organization_id,activity_type_id,fiscal_year_id) references public.fiscal_years(organization_id,activity_type_id,id) on delete restrict;

create or replace function public.oday_set_master_activity_scope()
returns trigger language plpgsql set search_path=''
as $function$
declare v_activity uuid;
begin
 if new.activity_type_id is null then
  v_activity:=public.oday_current_activity_id(new.organization_id);
  if v_activity is null then select o.activity_type_id into v_activity from public.organizations o where o.id=new.organization_id; end if;
  new.activity_type_id:=v_activity;
 end if;
 if new.activity_type_id is null or not exists(select 1 from public.organization_activities oa where oa.organization_id=new.organization_id and oa.activity_type_id=new.activity_type_id and oa.status='active') then
  raise exception 'السجل مرتبط بنشاط غير مفعّل للمؤسسة';
 end if;
 if not public.oday_is_platform_admin() and new.activity_type_id is distinct from public.oday_current_activity_id(new.organization_id) then
  raise exception 'لا يمكن إنشاء أو تعديل بيانات نشاط آخر من مساحة النشاط الحالية';
 end if;
 return new;
end;
$function$;

do $block$
declare t text;
begin
 foreach t in array array['chart_of_accounts','products','parties','tax_codes','organization_settings','fiscal_years','fiscal_periods'] loop
  execute format('drop trigger if exists %I on public.%I',t||'_set_activity_scope',t);
  execute format('create trigger %I before insert or update of organization_id,activity_type_id on public.%I for each row execute function public.oday_set_master_activity_scope()',t||'_set_activity_scope',t);
 end loop;
end;
$block$;

do $block$
declare t text;
begin
 foreach t in array array['chart_of_accounts','products','parties','tax_codes','organization_settings','fiscal_years','fiscal_periods'] loop
  execute format('drop policy if exists %I on public.%I',t||'_selected_activity_scope',t);
  execute format('create policy %I on public.%I as restrictive for all to authenticated using (oday_is_platform_admin() or activity_type_id=oday_current_activity_id(organization_id)) with check (oday_is_platform_admin() or activity_type_id=oday_current_activity_id(organization_id))',t||'_selected_activity_scope',t);
 end loop;
end;
$block$;

create index if not exists chart_accounts_activity_idx on public.chart_of_accounts(organization_id,activity_type_id,is_active,account_code);
create index if not exists products_activity_idx on public.products(organization_id,activity_type_id,is_active);
create index if not exists parties_activity_idx on public.parties(organization_id,activity_type_id,is_active);
create index if not exists tax_codes_activity_idx on public.tax_codes(organization_id,activity_type_id,is_active);
create index if not exists fiscal_years_activity_idx on public.fiscal_years(organization_id,activity_type_id,starts_on);
create index if not exists fiscal_periods_activity_idx on public.fiscal_periods(organization_id,activity_type_id,starts_on);
