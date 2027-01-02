-- Cash transfers must use the active activity branch, cash accounts, settings and fiscal period.
create or replace function public.oday_post_cash_transfer(
 p_organization_id uuid,p_branch_id uuid,p_from_cash_account_id uuid,p_to_cash_account_id uuid,
 p_transfer_date date,p_amount numeric,p_description text
) returns uuid language plpgsql security definer set search_path=''
as $function$
declare v_from_account uuid; v_to_account uuid; v_base_currency char(3); v_period_id uuid; v_entry_id uuid; v_transfer_ref text; v_out_id uuid; v_in_id uuid; v_activity uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if not public.oday_has_org_role(p_organization_id,array['owner','admin','accountant']::text[]) then raise exception 'Access denied'; end if;
 if not public.oday_has_module_access(p_organization_id,'cash') then raise exception 'Module access denied'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Transfer amount must be greater than zero'; end if;
 if p_from_cash_account_id=p_to_cash_account_id then raise exception 'Source and destination cash accounts must be different'; end if;
 if p_description is null or btrim(p_description)='' then raise exception 'Transfer description is required'; end if;
 v_activity:=public.oday_current_activity_id(p_organization_id);
 if p_branch_id is null or not exists(select 1 from public.branches b where b.id=p_branch_id and b.organization_id=p_organization_id and b.is_active and b.activity_type_id=v_activity) then raise exception 'Branch does not belong to the selected activity or is inactive'; end if;
 select ca.account_id into v_from_account from public.cash_accounts ca join public.branches b on b.id=ca.branch_id where ca.id=p_from_cash_account_id and ca.organization_id=p_organization_id and ca.is_active and b.activity_type_id=v_activity;
 if v_from_account is null then raise exception 'Source cash account is inactive or belongs to another activity'; end if;
 select ca.account_id into v_to_account from public.cash_accounts ca join public.branches b on b.id=ca.branch_id where ca.id=p_to_cash_account_id and ca.organization_id=p_organization_id and ca.is_active and b.activity_type_id=v_activity;
 if v_to_account is null then raise exception 'Destination cash account is inactive or belongs to another activity'; end if;
 select base_currency into v_base_currency from public.organization_settings where organization_id=p_organization_id and activity_type_id=v_activity;
 if v_base_currency is null then raise exception 'Activity base currency is not configured'; end if;
 select id into v_period_id from public.fiscal_periods where organization_id=p_organization_id and activity_type_id=v_activity and status='open' and p_transfer_date between starts_on and ends_on limit 1;
 if v_period_id is null then raise exception 'No open fiscal period for transfer date'; end if;
 v_transfer_ref:='TRF-'||gen_random_uuid()::text;
 insert into public.journal_entries(organization_id,branch_id,fiscal_period_id,entry_date,reference,source_module,description,currency_code,exchange_rate,status,created_by)
 values(p_organization_id,p_branch_id,v_period_id,p_transfer_date,v_transfer_ref,'cash_transfer',p_description,v_base_currency,1,'draft',auth.uid()) returning id into v_entry_id;
 insert into public.journal_lines(organization_id,journal_entry_id,line_number,account_id,description,debit,credit)
 values(p_organization_id,v_entry_id,1,v_to_account,p_description,p_amount,0),(p_organization_id,v_entry_id,2,v_from_account,p_description,0,p_amount);
 perform public.oday_post_journal_entry(v_entry_id);
 insert into public.cash_transactions(organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,reference,description,journal_entry_id,created_by,counter_account_id,currency_code,exchange_rate,status)
 values(p_organization_id,p_branch_id,p_from_cash_account_id,p_transfer_date,'transfer_out',p_amount,v_transfer_ref,p_description,v_entry_id,auth.uid(),v_to_account,v_base_currency,1,'posted') returning id into v_out_id;
 insert into public.cash_transactions(organization_id,branch_id,cash_account_id,transaction_date,transaction_type,amount,reference,description,journal_entry_id,created_by,counter_account_id,currency_code,exchange_rate,status)
 values(p_organization_id,p_branch_id,p_to_cash_account_id,p_transfer_date,'transfer_in',p_amount,v_transfer_ref,p_description,v_entry_id,auth.uid(),v_from_account,v_base_currency,1,'posted') returning id into v_in_id;
 return v_entry_id;
end;
$function$;
