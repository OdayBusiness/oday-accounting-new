create or replace function public.oday_guard_opening_balance_line_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_branch_id uuid;
begin
 if public.oday_is_platform_admin() then return new; end if;
 select b.branch_id into v_branch_id from public.opening_balance_batches b where b.id=new.batch_id and b.organization_id=new.organization_id;
 if not found or not public.oday_branch_matches_current_activity(new.organization_id,v_branch_id) then raise exception 'Opening balance line belongs to another activity'; end if;
 if new.account_id is not null and not exists(select 1 from public.chart_of_accounts a where a.id=new.account_id and a.organization_id=new.organization_id and a.activity_type_id=public.oday_current_activity_id(new.organization_id)) then raise exception 'Opening balance account belongs to another activity'; end if;
 if new.party_id is not null and not exists(select 1 from public.parties p where p.id=new.party_id and p.organization_id=new.organization_id and p.activity_type_id=public.oday_current_activity_id(new.organization_id)) then raise exception 'Opening balance party belongs to another activity'; end if;
 if new.product_id is not null and not exists(select 1 from public.products p where p.id=new.product_id and p.organization_id=new.organization_id and p.activity_type_id=public.oday_current_activity_id(new.organization_id)) then raise exception 'Opening balance product belongs to another activity'; end if;
 if new.cash_account_id is not null and not exists(select 1 from public.cash_accounts c where c.id=new.cash_account_id and c.organization_id=new.organization_id and public.oday_branch_matches_current_activity(c.organization_id,c.branch_id)) then raise exception 'Opening balance cash account belongs to another activity'; end if;
 if new.warehouse_id is not null and not exists(select 1 from public.warehouses w where w.id=new.warehouse_id and w.organization_id=new.organization_id and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id)) then raise exception 'Opening balance warehouse belongs to another activity'; end if;
 return new;
end;
$function$;
drop trigger if exists opening_balance_lines_activity_reference_guard on public.opening_balance_lines;
create trigger opening_balance_lines_activity_reference_guard before insert or update on public.opening_balance_lines for each row execute function public.oday_guard_opening_balance_line_activity();

create or replace function public.oday_guard_product_bom_line_activity()
returns trigger language plpgsql set search_path=''
as $function$
declare v_finished_product uuid;
begin
 if public.oday_is_platform_admin() then return new; end if;
 select b.finished_product_id into v_finished_product from public.product_boms b where b.id=new.bom_id and b.organization_id=new.organization_id;
 if not found or not exists(select 1 from public.products p where p.id=v_finished_product and p.organization_id=new.organization_id and p.activity_type_id=public.oday_current_activity_id(new.organization_id)) then raise exception 'Bill of materials belongs to another activity'; end if;
 if not exists(select 1 from public.products p where p.id=new.material_product_id and p.organization_id=new.organization_id and p.activity_type_id=public.oday_current_activity_id(new.organization_id)) then raise exception 'Bill of materials component belongs to another activity'; end if;
 if not exists(select 1 from public.warehouses w where w.id=new.warehouse_id and w.organization_id=new.organization_id and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id)) then raise exception 'Bill of materials warehouse belongs to another activity'; end if;
 return new;
end;
$function$;
drop trigger if exists product_bom_lines_activity_reference_guard on public.product_bom_lines;
create trigger product_bom_lines_activity_reference_guard before insert or update on public.product_bom_lines for each row execute function public.oday_guard_product_bom_line_activity();
