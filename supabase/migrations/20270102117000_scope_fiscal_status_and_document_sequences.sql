-- Prevent security-definer fiscal and numbering RPCs from crossing activity boundaries.
create or replace function public.oday_set_fiscal_period_status(p_period_id uuid,p_status text)
returns void language plpgsql security definer set search_path=''
as $function$
declare v_period public.fiscal_periods%rowtype; v_year_status text; v_activity uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if p_status not in ('open','closed') then raise exception 'Fiscal period status must be open or closed'; end if;
 select * into v_period from public.fiscal_periods where id=p_period_id for update;
 if not found then raise exception 'Fiscal period not found'; end if;
 v_activity:=public.oday_current_activity_id(v_period.organization_id);
 if v_period.activity_type_id is distinct from v_activity then raise exception 'Fiscal period belongs to another activity'; end if;
 if not public.oday_has_org_role(v_period.organization_id,array['owner','admin']::text[]) then raise exception 'Only organization owners or admins can change fiscal period status'; end if;
 if not public.oday_has_module_access(v_period.organization_id,'fiscal_periods') then raise exception 'Module access denied'; end if;
 select status into v_year_status from public.fiscal_years where organization_id=v_period.organization_id and activity_type_id=v_activity and id=v_period.fiscal_year_id for update;
 if p_status='open' and v_year_status<>'open' then raise exception 'Reopen the fiscal year before reopening one of its periods'; end if;
 if p_status='closed' then
  if exists(select 1 from public.journal_entries where organization_id=v_period.organization_id and fiscal_period_id=v_period.id and status='draft')
   or exists(select 1 from public.sales_invoices i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.invoice_date between v_period.starts_on and v_period.ends_on and i.status='draft')
   or exists(select 1 from public.purchase_bills i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.bill_date between v_period.starts_on and v_period.ends_on and i.status='draft')
   or exists(select 1 from public.expenses i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.expense_date between v_period.starts_on and v_period.ends_on and i.status='draft')
   or exists(select 1 from public.cash_transactions i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.transaction_date between v_period.starts_on and v_period.ends_on and i.status='draft')
   or exists(select 1 from public.payroll_runs i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.period_start<=v_period.ends_on and i.period_end>=v_period.starts_on and i.status='draft')
   or exists(select 1 from public.sales_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.return_date between v_period.starts_on and v_period.ends_on and i.status='draft')
   or exists(select 1 from public.purchase_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_period.organization_id and b.activity_type_id=v_activity and i.return_date between v_period.starts_on and v_period.ends_on and i.status='draft')
  then raise exception 'Cannot close a fiscal period while draft documents or entries remain in its date range'; end if;
  update public.fiscal_periods set status='closed',closed_at=now(),closed_by=auth.uid() where id=v_period.id and activity_type_id=v_activity;
 else update public.fiscal_periods set status='open',reopened_at=now(),reopened_by=auth.uid() where id=v_period.id and activity_type_id=v_activity;
 end if;
end;
$function$;

create or replace function public.oday_set_fiscal_year_status(p_fiscal_year_id uuid,p_status text)
returns void language plpgsql security definer set search_path=''
as $function$
declare v_year public.fiscal_years%rowtype; v_activity uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if p_status not in ('open','closed') then raise exception 'Fiscal year status must be open or closed'; end if;
 select * into v_year from public.fiscal_years where id=p_fiscal_year_id for update;
 if not found then raise exception 'Fiscal year not found'; end if;
 v_activity:=public.oday_current_activity_id(v_year.organization_id);
 if v_year.activity_type_id is distinct from v_activity then raise exception 'Fiscal year belongs to another activity'; end if;
 if not public.oday_has_org_role(v_year.organization_id,array['owner','admin']::text[]) then raise exception 'Only organization owners or admins can change fiscal year status'; end if;
 if not public.oday_has_module_access(v_year.organization_id,'fiscal_periods') then raise exception 'Module access denied'; end if;
 if p_status='closed' then
  if exists(select 1 from public.fiscal_periods where organization_id=v_year.organization_id and activity_type_id=v_activity and fiscal_year_id=v_year.id and status<>'closed') then raise exception 'All fiscal periods must be closed before closing the fiscal year'; end if;
  if exists(select 1 from public.journal_entries i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.entry_date between v_year.starts_on and v_year.ends_on and i.status='draft')
   or exists(select 1 from public.sales_invoices i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.invoice_date between v_year.starts_on and v_year.ends_on and i.status='draft')
   or exists(select 1 from public.purchase_bills i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.bill_date between v_year.starts_on and v_year.ends_on and i.status='draft')
   or exists(select 1 from public.expenses i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.expense_date between v_year.starts_on and v_year.ends_on and i.status='draft')
   or exists(select 1 from public.cash_transactions i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.transaction_date between v_year.starts_on and v_year.ends_on and i.status='draft')
   or exists(select 1 from public.payroll_runs i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.period_start<=v_year.ends_on and i.period_end>=v_year.starts_on and i.status='draft')
   or exists(select 1 from public.sales_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.return_date between v_year.starts_on and v_year.ends_on and i.status='draft')
   or exists(select 1 from public.purchase_returns i join public.branches b on b.id=i.branch_id where i.organization_id=v_year.organization_id and b.activity_type_id=v_activity and i.return_date between v_year.starts_on and v_year.ends_on and i.status='draft')
  then raise exception 'Cannot close a fiscal year while draft documents or entries remain'; end if;
  update public.fiscal_years set status='closed',closed_at=now(),closed_by=auth.uid() where id=v_year.id and activity_type_id=v_activity;
 else update public.fiscal_years set status='open',reopened_at=now(),reopened_by=auth.uid() where id=v_year.id and activity_type_id=v_activity;
 end if;
end;
$function$;

create or replace function public.oday_next_document_number(p_organization_id uuid,p_document_type text,p_branch_id uuid default null)
returns bigint language plpgsql security definer set search_path=''
as $function$
declare v_number bigint; v_module_code text; v_activity uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not public.oday_has_org_role(p_organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
 v_module_code:=case p_document_type when 'journal' then 'journal_entries' when 'sales_invoice' then 'sales' when 'purchase_bill' then 'purchases' when 'expense' then 'expenses' when 'receipt' then 'cash' when 'payment' then 'cash' when 'sales_return' then 'sales_returns' when 'purchase_return' then 'purchase_returns' when 'inventory_adjustment' then 'inventory' when 'inventory_transfer' then 'inventory' when 'production_order' then 'production' else null end;
 if v_module_code is null then raise exception 'Unsupported document type'; end if;
 if not public.oday_has_module_access(p_organization_id,v_module_code) then raise exception 'Module access denied'; end if;
 v_activity:=public.oday_current_activity_id(p_organization_id);
 if p_branch_id is null or not exists(select 1 from public.branches b where b.id=p_branch_id and b.organization_id=p_organization_id and b.is_active and b.activity_type_id=v_activity) then raise exception 'Branch does not belong to the selected activity or is inactive'; end if;
 insert into public.document_sequences(organization_id,branch_id,document_type,next_value) values(p_organization_id,p_branch_id,p_document_type,2)
 on conflict(organization_id,(coalesce(branch_id,'00000000-0000-0000-0000-000000000000'::uuid)),document_type)
 do update set next_value=public.document_sequences.next_value+1,updated_at=now()
 returning next_value-1 into v_number;
 return v_number;
end;
$function$;
revoke all on function public.oday_next_document_number(uuid,text,uuid) from public,anon;
grant execute on function public.oday_next_document_number(uuid,text,uuid) to authenticated;
