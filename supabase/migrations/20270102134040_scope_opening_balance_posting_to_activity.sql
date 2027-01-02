do $$
declare v_definition text;
begin
 v_definition:=pg_get_functiondef('public.oday_post_opening_balance(uuid)'::regprocedure);
 v_definition:=replace(v_definition,
  'if v_batch.branch_id is not null and not exists (' || chr(10) ||
  '    select 1 from public.branches b where b.id=v_batch.branch_id and b.organization_id=v_batch.organization_id' || chr(10) ||
  '  ) then raise exception ''Branch does not belong to this organization''; end if;',
  'if v_batch.branch_id is null then' || chr(10) ||
  '    select b.id into v_batch.branch_id from public.branches b where b.organization_id=v_batch.organization_id and b.activity_type_id=public.oday_current_activity_id(v_batch.organization_id) and b.is_active order by b.is_main desc,b.created_at limit 1;' || chr(10) ||
  '    if v_batch.branch_id is null then raise exception ''No active branch for selected activity''; end if;' || chr(10) ||
  '    update public.opening_balance_batches set branch_id=v_batch.branch_id where id=v_batch.id;' || chr(10) ||
  '  end if;' || chr(10) ||
  '  if not public.oday_branch_matches_current_activity(v_batch.organization_id,v_batch.branch_id) then raise exception ''Opening balance batch belongs to another activity''; end if;');
 v_definition:=replace(v_definition,
  'select currency_code into v_currency from public.organizations where id=v_batch.organization_id;',
  'select base_currency into v_currency from public.organization_settings where organization_id=v_batch.organization_id and activity_type_id=public.oday_current_activity_id(v_batch.organization_id);');
 v_definition:=replace(v_definition,
  'where organization_id=v_batch.organization_id' || chr(10) || '    and v_batch.effective_date between starts_on and ends_on',
  'where organization_id=v_batch.organization_id and activity_type_id=public.oday_current_activity_id(v_batch.organization_id)' || chr(10) || '    and v_batch.effective_date between starts_on and ends_on');
 v_definition:=replace(v_definition,
  'on ca.organization_id=l.organization_id and ca.id=l.account_id',
  'on ca.organization_id=l.organization_id and ca.id=l.account_id and ca.activity_type_id=public.oday_current_activity_id(v_batch.organization_id)');
 v_definition:=replace(v_definition,
  'where id=v_line.party_id and organization_id=v_batch.organization_id and is_active;',
  'where id=v_line.party_id and organization_id=v_batch.organization_id and activity_type_id=public.oday_current_activity_id(v_batch.organization_id) and is_active;');
 v_definition:=replace(v_definition,
  'where id=v_line.party_id and organization_id=v_batch.organization_id',
  'where id=v_line.party_id and organization_id=v_batch.organization_id and activity_type_id=public.oday_current_activity_id(v_batch.organization_id)');
 v_definition:=replace(v_definition,
  'where c.id=v_line.cash_account_id and c.organization_id=v_batch.organization_id',
  'where c.id=v_line.cash_account_id and c.organization_id=v_batch.organization_id and public.oday_branch_matches_current_activity(c.organization_id,c.branch_id)');
 v_definition:=replace(v_definition,
  'where organization_id=v_batch.organization_id and account_code=''1300''',
  'where organization_id=v_batch.organization_id and activity_type_id=public.oday_current_activity_id(v_batch.organization_id) and account_code=''1300''');
 v_definition:=replace(v_definition,
  'where p.id=v_line.product_id and p.organization_id=v_batch.organization_id and p.is_active',
  'where p.id=v_line.product_id and p.organization_id=v_batch.organization_id and p.activity_type_id=public.oday_current_activity_id(v_batch.organization_id) and p.is_active');
 v_definition:=replace(v_definition,
  'where w.id=v_line.warehouse_id and w.organization_id=v_batch.organization_id and w.is_active',
  'where w.id=v_line.warehouse_id and w.organization_id=v_batch.organization_id and public.oday_branch_matches_current_activity(w.organization_id,w.branch_id) and w.is_active');
 execute v_definition;
end $$;
