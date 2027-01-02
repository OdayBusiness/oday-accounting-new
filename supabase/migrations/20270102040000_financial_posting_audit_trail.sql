
create index if not exists audit_logs_org_created_idx
on public.audit_logs(organization_id,created_at desc);

create or replace function public.oday_audit_posted_financial_record()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_status text;
  v_old_status text;
  v_action text;
  v_entity text;
  v_entity_id text;
  v_org uuid;
begin
  v_status:=new.status;
  if tg_op='UPDATE' then v_old_status:=old.status; end if;
  if v_status<>'posted' or (tg_op='UPDATE' and v_old_status='posted') then
    return new;
  end if;

  v_org:=new.organization_id;
  v_entity:=tg_table_name;
  v_entity_id:=new.id::text;
  v_action:=replace(tg_table_name,'_','_')||'_posted';

  insert into public.audit_logs(organization_id,user_id,action,entity_type,entity_id,details)
  values(v_org,auth.uid(),v_action,v_entity,v_entity_id,
    jsonb_build_object('status','posted','record_id',v_entity_id));

  return new;
end;
$function$;

drop trigger if exists audit_journal_entries_posted on public.journal_entries;
create trigger audit_journal_entries_posted after insert or update of status on public.journal_entries
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_sales_invoices_posted on public.sales_invoices;
create trigger audit_sales_invoices_posted after insert or update of status on public.sales_invoices
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_purchase_bills_posted on public.purchase_bills;
create trigger audit_purchase_bills_posted after insert or update of status on public.purchase_bills
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_expenses_posted on public.expenses;
create trigger audit_expenses_posted after insert or update of status on public.expenses
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_cash_transactions_posted on public.cash_transactions;
create trigger audit_cash_transactions_posted after insert or update of status on public.cash_transactions
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_sales_returns_posted on public.sales_returns;
create trigger audit_sales_returns_posted after insert or update of status on public.sales_returns
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_purchase_returns_posted on public.purchase_returns;
create trigger audit_purchase_returns_posted after insert or update of status on public.purchase_returns
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_payroll_runs_posted on public.payroll_runs;
create trigger audit_payroll_runs_posted after insert or update of status on public.payroll_runs
for each row execute function public.oday_audit_posted_financial_record();

drop trigger if exists audit_opening_balances_posted on public.opening_balance_batches;
create trigger audit_opening_balances_posted after insert or update of status on public.opening_balance_batches
for each row execute function public.oday_audit_posted_financial_record();

revoke all on function public.oday_audit_posted_financial_record() from public,anon,authenticated;
