create or replace function public.oday_guard_document_line_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_data jsonb:=to_jsonb(new); v_kind text; v_parent_id uuid;
begin
 if public.oday_is_platform_admin() then return new; end if;
 case tg_table_name
  when 'sales_invoice_lines' then v_kind:='sales_invoice'; v_parent_id:=(v_data->>'invoice_id')::uuid;
  when 'purchase_bill_lines' then v_kind:='purchase_bill'; v_parent_id:=(v_data->>'bill_id')::uuid;
  when 'sales_return_lines' then v_kind:='sales_return'; v_parent_id:=(v_data->>'sales_return_id')::uuid;
  when 'purchase_return_lines' then v_kind:='purchase_return'; v_parent_id:=(v_data->>'purchase_return_id')::uuid;
  else raise exception 'Unsupported document line table';
 end case;
 if not public.oday_document_line_matches_current_activity(new.organization_id,v_kind,v_parent_id,
  nullif(v_data->>'product_id','')::uuid,nullif(v_data->>'warehouse_id','')::uuid,nullif(v_data->>'tax_code_id','')::uuid) then
  raise exception 'Document line references data from another activity';
 end if;
 return new;
end;
$function$;
do $$
declare t text;
begin
 foreach t in array array['sales_invoice_lines','purchase_bill_lines','sales_return_lines','purchase_return_lines'] loop
  execute format('drop trigger if exists %I on public.%I',t||'_activity_reference_guard',t);
  execute format('create trigger %I before insert or update on public.%I for each row execute function public.oday_guard_document_line_activity()',t||'_activity_reference_guard',t);
 end loop;
end $$;
create or replace function public.oday_guard_journal_line_activity()
returns trigger language plpgsql set search_path=''
as $function$
begin
 if public.oday_is_platform_admin() then return new; end if;
 if not exists(select 1 from public.journal_entries e where e.id=new.journal_entry_id and e.organization_id=new.organization_id and public.oday_branch_matches_current_activity(e.organization_id,e.branch_id)) then
  raise exception 'Journal line belongs to another activity';
 end if;
 if not exists(select 1 from public.chart_of_accounts a where a.id=new.account_id and a.organization_id=new.organization_id and a.activity_type_id=public.oday_current_activity_id(new.organization_id) and a.is_active and not a.is_group) then
  raise exception 'Journal account does not belong to the selected activity';
 end if;
 if new.party_id is not null and not exists(select 1 from public.parties p where p.id=new.party_id and p.organization_id=new.organization_id and p.activity_type_id=public.oday_current_activity_id(new.organization_id) and p.is_active) then
  raise exception 'Journal party does not belong to the selected activity';
 end if;
 return new;
end;
$function$;
drop trigger if exists journal_lines_activity_reference_guard on public.journal_lines;
create trigger journal_lines_activity_reference_guard before insert or update on public.journal_lines for each row execute function public.oday_guard_journal_line_activity();
