-- Multi-activity workspace context and activity-bound branches.
-- Each member may select an active activity within an organization.
create table if not exists public.organization_activity_contexts (
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  activity_type_id uuid not null references public.activity_types(id) on delete restrict,
  updated_at timestamptz not null default now(),
  primary key (organization_id,user_id),
  constraint organization_activity_contexts_activity_fk
    foreign key (organization_id,activity_type_id)
    references public.organization_activities(organization_id,activity_type_id)
    on delete cascade
);

alter table public.organization_activity_contexts enable row level security;
drop policy if exists organization_activity_contexts_read_self on public.organization_activity_contexts;
create policy organization_activity_contexts_read_self
on public.organization_activity_contexts for select to authenticated
using (user_id = (select auth.uid()) and public.oday_is_org_member(organization_id));
grant select on public.organization_activity_contexts to authenticated;

create or replace function public.oday_set_current_activity(p_organization_id uuid,p_activity_type_id uuid)
returns uuid language plpgsql security definer set search_path=''
as $function$
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if not public.oday_is_org_member(p_organization_id) then raise exception 'ليس لديك عضوية نشطة في هذه المؤسسة'; end if;
  if not exists (
    select 1 from public.organizations o
    join public.organization_activities oa on oa.organization_id=o.id
    join public.activity_types a on a.id=oa.activity_type_id
    where o.id=p_organization_id and o.status='active'
      and oa.activity_type_id=p_activity_type_id and oa.status='active'
      and a.is_active=true and public.oday_has_valid_subscription(o.id)
  ) then raise exception 'النشاط غير مفعّل أو اشتراك المؤسسة غير صالح'; end if;
  insert into public.organization_activity_contexts(organization_id,user_id,activity_type_id,updated_at)
  values(p_organization_id,auth.uid(),p_activity_type_id,now())
  on conflict(organization_id,user_id)
  do update set activity_type_id=excluded.activity_type_id,updated_at=now();
  return p_activity_type_id;
end;
$function$;
revoke all on function public.oday_set_current_activity(uuid,uuid) from public,anon;
grant execute on function public.oday_set_current_activity(uuid,uuid) to authenticated;

create or replace function public.oday_get_current_activity(p_organization_id uuid)
returns table(activity_type_id uuid,activity_code text,activity_name_ar text,is_primary boolean)
language sql stable security definer set search_path=''
as $function$
  select a.id,a.code,a.name_ar,oa.is_primary
  from public.organization_activities oa
  join public.activity_types a on a.id=oa.activity_type_id
  where oa.organization_id=p_organization_id and oa.status='active' and a.is_active=true
    and public.oday_is_org_member(p_organization_id)
    and oa.activity_type_id=coalesce(
      (select c.activity_type_id from public.organization_activity_contexts c
       where c.organization_id=p_organization_id and c.user_id=auth.uid()),
      (select o.activity_type_id from public.organizations o where o.id=p_organization_id)
    )
  limit 1;
$function$;
revoke all on function public.oday_get_current_activity(uuid) from public,anon;
grant execute on function public.oday_get_current_activity(uuid) to authenticated;

alter table public.branches add column if not exists activity_type_id uuid;
update public.branches b set activity_type_id=o.activity_type_id
from public.organizations o where o.id=b.organization_id and b.activity_type_id is null;
alter table public.branches add constraint branches_org_activity_fk
foreign key(organization_id,activity_type_id)
references public.organization_activities(organization_id,activity_type_id) on delete restrict;
create index if not exists branches_org_activity_active_idx
on public.branches(organization_id,activity_type_id,is_active);

create or replace function public.oday_set_branch_activity()
returns trigger language plpgsql set search_path=''
as $function$
begin
  if new.activity_type_id is null then
    select o.activity_type_id into new.activity_type_id from public.organizations o where o.id=new.organization_id;
  end if;
  if not exists(select 1 from public.organization_activities oa
    where oa.organization_id=new.organization_id and oa.activity_type_id=new.activity_type_id and oa.status='active') then
    raise exception 'Branch activity is not active for this organization';
  end if;
  return new;
end;
$function$;
drop trigger if exists branches_set_activity on public.branches;
create trigger branches_set_activity before insert or update of organization_id,activity_type_id
on public.branches for each row execute function public.oday_set_branch_activity();
alter table public.branches alter column activity_type_id set not null;

create or replace function public.oday_validate_branch_organization()
returns trigger language plpgsql set search_path=''
as $function$
declare v_branch_activity uuid; v_selected_activity uuid;
begin
  if new.branch_id is not null then
    select b.activity_type_id into v_branch_activity from public.branches b
    where b.id=new.branch_id and b.organization_id=new.organization_id and b.is_active=true;
    if not found then raise exception 'Selected branch does not belong to this organization or is inactive'; end if;
    if v_branch_activity is null then raise exception 'Selected branch is not assigned to a business activity'; end if;
    select c.activity_type_id into v_selected_activity from public.organization_activity_contexts c
    where c.organization_id=new.organization_id and c.user_id=auth.uid();
    if v_selected_activity is null then
      select o.activity_type_id into v_selected_activity from public.organizations o where o.id=new.organization_id;
    end if;
    if v_selected_activity is distinct from v_branch_activity then
      raise exception 'Selected branch belongs to a different business activity';
    end if;
  end if;
  return new;
end;
$function$;

create or replace function public.oday_review_activity_addition_request(
  p_request_id uuid,p_decision text,p_review_notes text default null
) returns uuid language plpgsql security definer set search_path=''
as $function$
declare v_req public.organization_activity_addition_requests%rowtype; v_activity_name text; v_branch_id uuid;
begin
  if not public.oday_is_platform_admin() then raise exception 'هذه العملية متاحة لمالك المنصة فقط'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'قرار المراجعة غير صالح'; end if;
  select * into v_req from public.organization_activity_addition_requests where id=p_request_id for update;
  if not found or v_req.status<>'pending' then raise exception 'طلب إضافة النشاط غير موجود أو تمت مراجعته مسبقاً'; end if;
  if p_decision='approved' then
    if not exists(select 1 from public.organizations o where o.id=v_req.organization_id
      and o.status='active' and public.oday_has_valid_subscription(o.id)) then
      raise exception 'لا يمكن إضافة نشاط لمؤسسة موقوفة أو اشتراكها غير صالح';
    end if;
    select a.name_ar into v_activity_name from public.activity_types a
    where a.id=v_req.requested_activity_type_id and a.is_active=true;
    if v_activity_name is null then raise exception 'النشاط المطلوب لم يعد متاحاً'; end if;
    insert into public.organization_activities(organization_id,activity_type_id,status,is_primary)
    values(v_req.organization_id,v_req.requested_activity_type_id,'active',false)
    on conflict(organization_id,activity_type_id)
    do update set status='active',is_primary=false,activated_at=now();
    select b.id into v_branch_id from public.branches b
    where b.organization_id=v_req.organization_id and b.activity_type_id=v_req.requested_activity_type_id
      and b.is_active=true order by b.is_main desc,b.created_at limit 1;
    if v_branch_id is null then
      insert into public.branches(organization_id,name,branch_code,is_main,is_active,activity_type_id)
      values(v_req.organization_id,v_activity_name,'ACT-'||upper(substr(v_req.requested_activity_type_id::text,1,8)),
        false,true,v_req.requested_activity_type_id) returning id into v_branch_id;
    end if;
  end if;
  update public.organization_activity_addition_requests set status=p_decision,reviewed_by=auth.uid(),
    reviewed_at=now(),review_notes=nullif(trim(coalesce(p_review_notes,'')),''),updated_at=now()
  where id=p_request_id;
  insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
  values(v_req.organization_id,auth.uid(),'activity_addition_'||p_decision,
    'organization_activity_addition_request',p_request_id::text,
    jsonb_build_object('requested_activity_type_id',v_req.requested_activity_type_id,
      'branch_id',v_branch_id,'review_notes',p_review_notes));
  return p_request_id;
end;
$function$;
revoke all on function public.oday_review_activity_addition_request(uuid,text,text) from public,anon;
grant execute on function public.oday_review_activity_addition_request(uuid,text,text) to authenticated;

-- Module entitlements are evaluated against the member's selected active activity,
-- not the union of modules across every activity owned by the organization.
create or replace function public.oday_has_module_access(
  p_organization_id uuid,
  p_module_code text
) returns boolean
language sql
stable
security definer
set search_path=''
as $function$
  select coalesce(public.oday_is_platform_admin(),false)
    or exists (
      select 1
      from public.organizations o
      join public.organization_members m
        on m.organization_id=o.id
       and m.user_id=(select auth.uid())
       and m.status='active'
      join public.organization_activities oa
        on oa.organization_id=o.id
       and oa.activity_type_id=coalesce(
         (select c.activity_type_id
          from public.organization_activity_contexts c
          where c.organization_id=o.id and c.user_id=(select auth.uid())),
         o.activity_type_id
       )
       and oa.status='active'
      join public.activity_types a
        on a.id=oa.activity_type_id and a.is_active=true
      join public.activity_modules am
        on am.activity_type_id=oa.activity_type_id
       and am.module_code=p_module_code
       and am.is_enabled=true
      where o.id=p_organization_id
        and o.status='active'
        and public.oday_has_valid_subscription(o.id)
    );
$function$;
revoke all on function public.oday_has_module_access(uuid,text) from public,anon;
grant execute on function public.oday_has_module_access(uuid,text) to authenticated;

-- Resolve the selected activity for the signed-in organization member.
create or replace function public.oday_current_activity_id(p_organization_id uuid)
returns uuid language sql stable security definer set search_path=''
as $function$
  select coalesce(
    (select c.activity_type_id from public.organization_activity_contexts c
     where c.organization_id=p_organization_id and c.user_id=(select auth.uid())),
    (select o.activity_type_id from public.organizations o where o.id=p_organization_id and o.status='active')
  )
  where auth.uid() is not null
    and public.oday_is_org_member(p_organization_id)
    and public.oday_has_valid_subscription(p_organization_id)
    and exists(
      select 1 from public.organization_activities oa
      where oa.organization_id=p_organization_id
        and oa.activity_type_id=coalesce(
          (select c.activity_type_id from public.organization_activity_contexts c
           where c.organization_id=p_organization_id and c.user_id=(select auth.uid())),
          (select o.activity_type_id from public.organizations o where o.id=p_organization_id)
        ) and oa.status='active'
    );
$function$;
revoke all on function public.oday_current_activity_id(uuid) from public,anon;
grant execute on function public.oday_current_activity_id(uuid) to authenticated;

create or replace function public.oday_branch_matches_current_activity(p_organization_id uuid,p_branch_id uuid)
returns boolean language sql stable security definer set search_path=''
as $function$
  select coalesce(public.oday_is_platform_admin(),false)
    or (p_branch_id is not null and exists(
      select 1 from public.branches b
      where b.id=p_branch_id and b.organization_id=p_organization_id and b.is_active=true
        and b.activity_type_id=public.oday_current_activity_id(p_organization_id)
    ));
$function$;
revoke all on function public.oday_branch_matches_current_activity(uuid,uuid) from public,anon;
grant execute on function public.oday_branch_matches_current_activity(uuid,uuid) to authenticated;

drop policy if exists branches_selected_activity_scope on public.branches;
create policy branches_selected_activity_scope on public.branches as restrictive for all to authenticated
using (public.oday_is_platform_admin() or activity_type_id=public.oday_current_activity_id(organization_id))
with check (public.oday_is_platform_admin() or activity_type_id=public.oday_current_activity_id(organization_id));

do $block$
declare t text;
begin
  foreach t in array array[
    'cash_accounts','cash_transactions','document_sequences','employees','expenses',
    'inventory_adjustments','inventory_movements','inventory_transfers','journal_entries',
    'opening_balance_batches','payroll_runs','production_orders','purchase_bills',
    'purchase_returns','sales_invoices','sales_returns','warehouses'
  ] loop
    execute format('drop policy if exists %I on public.%I',t||'_selected_activity_scope',t);
    execute format(
      'create policy %I on public.%I as restrictive for all to authenticated using (public.oday_branch_matches_current_activity(organization_id,branch_id)) with check (public.oday_branch_matches_current_activity(organization_id,branch_id))',
      t||'_selected_activity_scope',t
    );
  end loop;
end
$block$;

do $block$
declare r record;
begin
  for r in
    select * from (values
      ('cash_transaction_allocations','cash_transactions','cash_transaction_id'),
      ('inventory_adjustment_lines','inventory_adjustments','adjustment_id'),
      ('inventory_transfer_lines','inventory_transfers','transfer_id'),
      ('journal_lines','journal_entries','journal_entry_id'),
      ('opening_balance_lines','opening_balance_batches','batch_id'),
      ('payroll_items','payroll_runs','payroll_run_id'),
      ('payroll_run_payments','payroll_runs','payroll_run_id'),
      ('production_order_lines','production_orders','production_order_id'),
      ('purchase_bill_lines','purchase_bills','bill_id'),
      ('purchase_return_lines','purchase_returns','purchase_return_id'),
      ('sales_invoice_lines','sales_invoices','invoice_id'),
      ('sales_return_lines','sales_returns','sales_return_id')
    ) as x(child_table,parent_table,parent_fk)
  loop
    execute format('drop policy if exists %I on public.%I',r.child_table||'_selected_activity_scope',r.child_table);
    execute format(
      'create policy %I on public.%I as restrictive for all to authenticated using (public.oday_is_platform_admin() or exists (select 1 from public.%I p where p.id=%I.%I and p.organization_id=%I.organization_id and public.oday_branch_matches_current_activity(p.organization_id,p.branch_id))) with check (public.oday_is_platform_admin() or exists (select 1 from public.%I p where p.id=%I.%I and p.organization_id=%I.organization_id and public.oday_branch_matches_current_activity(p.organization_id,p.branch_id)))',
      r.child_table||'_selected_activity_scope',r.child_table,r.parent_table,r.child_table,r.parent_fk,r.child_table,
      r.parent_table,r.child_table,r.parent_fk,r.child_table
    );
  end loop;
end
$block$;

-- Financial statements are calculated from journal entries belonging to the selected activity branch.
create or replace function public.oday_report_trial_balance(
  p_organization_id uuid,p_from date,p_to date
) returns table(
  account_id uuid,account_code text,account_name text,account_type text,
  opening_debit numeric,opening_credit numeric,period_debit numeric,period_credit numeric,
  closing_debit numeric,closing_credit numeric
)
language plpgsql set search_path=''
as $function$
begin
  if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then raise exception 'Access denied'; end if;
  if p_from is null or p_to is null or p_to<p_from then raise exception 'Invalid report date range'; end if;
  return query
  select ca.id,ca.account_code,ca.name_ar,ca.account_type,
    greatest(coalesce(sum(case when je.entry_date<p_from then jl.debit-jl.credit else 0 end),0),0),
    greatest(coalesce(sum(case when je.entry_date<p_from then jl.credit-jl.debit else 0 end),0),0),
    coalesce(sum(case when je.entry_date between p_from and p_to then jl.debit else 0 end),0),
    coalesce(sum(case when je.entry_date between p_from and p_to then jl.credit else 0 end),0),
    greatest(coalesce(sum(case when je.entry_date<=p_to then jl.debit-jl.credit else 0 end),0),0),
    greatest(coalesce(sum(case when je.entry_date<=p_to then jl.credit-jl.debit else 0 end),0),0)
  from public.chart_of_accounts ca
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
    and je.status='posted' and je.entry_date<=p_to
    and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
  where ca.organization_id=p_organization_id and ca.is_group=false
  group by ca.id,ca.account_code,ca.name_ar,ca.account_type
  order by ca.account_code;
end;
$function$;

create or replace function public.oday_report_income_statement(
  p_organization_id uuid,p_from date,p_to date
) returns table(account_id uuid,account_code text,account_name text,account_type text,amount numeric)
language plpgsql set search_path=''
as $function$
begin
  if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then raise exception 'Access denied'; end if;
  if p_from is null or p_to is null or p_to<p_from then raise exception 'Invalid report date range'; end if;
  return query
  select ca.id,ca.account_code,ca.name_ar,ca.account_type,
    case when ca.account_type='revenue'
      then coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0)
      else coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)
    end
  from public.chart_of_accounts ca
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
    and je.status='posted' and je.entry_date between p_from and p_to
    and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
  where ca.organization_id=p_organization_id and ca.is_group=false
    and ca.account_type in ('revenue','expense')
  group by ca.id,ca.account_code,ca.name_ar,ca.account_type
  order by ca.account_type,ca.account_code;
end;
$function$;

create or replace function public.oday_report_balance_sheet(
  p_organization_id uuid,p_as_of date
) returns table(account_id uuid,account_code text,account_name text,account_type text,balance numeric)
language plpgsql set search_path=''
as $function$
begin
  if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then raise exception 'Access denied'; end if;
  if p_as_of is null then raise exception 'Balance sheet date is required'; end if;
  return query
  select ca.id,ca.account_code,ca.name_ar,ca.account_type,
    case when ca.normal_balance='debit'
      then coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)
      else coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0)
    end
  from public.chart_of_accounts ca
  left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
  left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
    and je.status='posted' and je.entry_date<=p_as_of
    and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
  where ca.organization_id=p_organization_id and ca.is_group=false
    and ca.account_type in ('asset','liability','equity')
  group by ca.id,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance
  order by ca.account_type,ca.account_code;
end;
$function$;

-- Keep the activity catalog exposed by the module view aligned with each activity,
-- and execute through caller permissions so underlying RLS remains effective.
create or replace view public.oday_organization_modules
with (security_invoker = true)
as
with enabled_activities as (
  select o.id as organization_id, o.activity_type_id
  from public.organizations o where o.status = 'active'
  union
  select oa.organization_id, oa.activity_type_id
  from public.organization_activities oa
  join public.organizations o on o.id = oa.organization_id
  where o.status = 'active' and oa.status = 'active'
)
select distinct o.id as organization_id, ea.activity_type_id,
  effective_activity.code as activity_code, effective_activity.name_ar as activity_name_ar,
  am.module_code, am.is_enabled
from public.organizations o
join enabled_activities ea on ea.organization_id = o.id
join public.activity_types effective_activity
  on effective_activity.id = ea.activity_type_id and effective_activity.is_active = true
join public.activity_modules am
  on am.activity_type_id = effective_activity.id and am.is_enabled = true
where o.status = 'active';

-- Financial reports only expose the selected activity's accounts and journal activity.
create or replace function public.oday_report_trial_balance(
  p_organization_id uuid,p_from date,p_to date
) returns table(account_id uuid,account_code text,account_name text,account_type text,
 opening_debit numeric,opening_credit numeric,period_debit numeric,period_credit numeric,
 closing_debit numeric,closing_credit numeric)
language plpgsql set search_path=''
as $function$
begin
 if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then raise exception 'Access denied'; end if;
 if p_from is null or p_to is null or p_to<p_from then raise exception 'Invalid report date range'; end if;
 return query
 select ca.id,ca.account_code,ca.name_ar,ca.account_type,
  greatest(coalesce(sum(case when je.entry_date<p_from then jl.debit-jl.credit else 0 end),0),0),
  greatest(coalesce(sum(case when je.entry_date<p_from then jl.credit-jl.debit else 0 end),0),0),
  coalesce(sum(case when je.entry_date between p_from and p_to then jl.debit else 0 end),0),
  coalesce(sum(case when je.entry_date between p_from and p_to then jl.credit else 0 end),0),
  greatest(coalesce(sum(case when je.entry_date<=p_to then jl.debit-jl.credit else 0 end),0),0),
  greatest(coalesce(sum(case when je.entry_date<=p_to then jl.credit-jl.debit else 0 end),0),0)
 from public.chart_of_accounts ca
 left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
 left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
  and je.status='posted' and je.entry_date<=p_to
  and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
 where ca.organization_id=p_organization_id and ca.is_group=false
  and (ca.activity_type_id=public.oday_current_activity_id(p_organization_id) or public.oday_is_platform_admin())
 group by ca.id,ca.account_code,ca.name_ar,ca.account_type order by ca.account_code;
end;
$function$;

create or replace function public.oday_report_income_statement(
 p_organization_id uuid,p_from date,p_to date
) returns table(account_id uuid,account_code text,account_name text,account_type text,amount numeric)
language plpgsql set search_path=''
as $function$
begin
 if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then raise exception 'Access denied'; end if;
 if p_from is null or p_to is null or p_to<p_from then raise exception 'Invalid report date range'; end if;
 return query
 select ca.id,ca.account_code,ca.name_ar,ca.account_type,
  case when ca.account_type='revenue'
   then coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0)
   else coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0) end
 from public.chart_of_accounts ca
 left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
 left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
  and je.status='posted' and je.entry_date between p_from and p_to
  and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
 where ca.organization_id=p_organization_id and ca.is_group=false
  and ca.account_type in ('revenue','expense')
  and (ca.activity_type_id=public.oday_current_activity_id(p_organization_id) or public.oday_is_platform_admin())
 group by ca.id,ca.account_code,ca.name_ar,ca.account_type order by ca.account_type,ca.account_code;
end;
$function$;

create or replace function public.oday_report_balance_sheet(
 p_organization_id uuid,p_as_of date
) returns table(account_id uuid,account_code text,account_name text,account_type text,balance numeric)
language plpgsql set search_path=''
as $function$
begin
 if auth.uid() is null or not public.oday_is_org_member(p_organization_id) then raise exception 'Access denied'; end if;
 if p_as_of is null then raise exception 'Balance sheet date is required'; end if;
 return query
 select ca.id,ca.account_code,ca.name_ar,ca.account_type,
  case when ca.normal_balance='debit'
   then coalesce(sum(case when je.id is not null then jl.debit-jl.credit else 0 end),0)
   else coalesce(sum(case when je.id is not null then jl.credit-jl.debit else 0 end),0) end
 from public.chart_of_accounts ca
 left join public.journal_lines jl on jl.organization_id=ca.organization_id and jl.account_id=ca.id
 left join public.journal_entries je on je.organization_id=jl.organization_id and je.id=jl.journal_entry_id
  and je.status='posted' and je.entry_date<=p_as_of
  and public.oday_branch_matches_current_activity(je.organization_id,je.branch_id)
 where ca.organization_id=p_organization_id and ca.is_group=false
  and ca.account_type in ('asset','liability','equity')
  and (ca.activity_type_id=public.oday_current_activity_id(p_organization_id) or public.oday_is_platform_admin())
 group by ca.id,ca.account_code,ca.name_ar,ca.account_type,ca.normal_balance
 order by ca.account_type,ca.account_code;
end;
$function$;
