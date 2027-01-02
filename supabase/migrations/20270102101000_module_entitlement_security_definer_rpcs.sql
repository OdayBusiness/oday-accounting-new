-- Ensure SECURITY DEFINER business RPCs also enforce module entitlements.
-- RLS alone cannot protect writes performed by owner-context functions.

do $patch$
declare
  r record;
  v_def text;
  v_old text;
  v_new text;
  v_count integer;
begin
  for r in
    select * from (values
      ('oday_apply_bom_to_production_order','v_order','production','simple'),
      ('oday_pay_payroll_run','v_run','payroll','simple'),
      ('oday_post_allocated_cash_transaction','v_tx','cash','simple'),
      ('oday_post_cash_transaction','v_tx','cash','simple'),
      ('oday_post_cash_transfer','p_organization_id','cash','param'),
      ('oday_post_expense','v_exp','expenses','simple'),
      ('oday_post_inventory_adjustment','v_adjustment','inventory','simple'),
      ('oday_post_inventory_transfer','v_transfer','inventory','simple'),
      ('oday_post_payroll_run','v_run','payroll','simple'),
      ('oday_post_production_order','v_order','production','simple'),
      ('oday_post_purchase_bill','v_bill','purchases','simple'),
      ('oday_post_purchase_return','v_return','purchase_returns','simple'),
      ('oday_post_sales_invoice','v_invoice','sales','simple'),
      ('oday_post_sales_return','v_return','sales_returns','simple'),
      ('oday_rebuild_payroll_run','v_run','payroll','simple'),
      ('oday_post_journal_entry','v_entry','journal_entries','multi'),
      ('oday_post_opening_balance','v_batch','opening_balances','multi'),
      ('oday_reverse_journal_entry','v_original','journal_entries','multi'),
      ('oday_set_fiscal_period_status','v_period','fiscal_periods','multi_period'),
      ('oday_set_fiscal_year_status','v_year','fiscal_periods','multi_year')
    ) as x(function_name, org_ref, module_code, guard_style)
  loop
    select pg_get_functiondef(p.oid)
      into v_def
    from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname=r.function_name
    order by p.oid
    limit 1;

    if v_def is null then
      raise exception 'Required function not found: %', r.function_name;
    end if;
    if position('oday_has_module_access' in v_def)>0 then continue; end if;

    if r.guard_style='simple' then
      v_old := format(
        '  if not public.oday_has_org_role(%s.organization_id,array[''owner'',''admin'',''accountant'']::text[]) then raise exception ''Access denied''; end if;',
        r.org_ref
      );
    elsif r.guard_style='param' then
      v_old := '  if not public.oday_has_org_role(p_organization_id,array[''owner'',''admin'',''accountant'']::text[]) then raise exception ''Access denied''; end if;';
    elsif r.guard_style='multi' then
      v_old := format(
        '  if not public.oday_has_org_role(%s.organization_id, array[''owner'',''admin'',''accountant'']::text[]) then' || chr(10) ||
        '    raise exception ''Access denied'';' || chr(10) ||
        '  end if;',
        r.org_ref
      );
    elsif r.guard_style='multi_period' then
      v_old := '  if not public.oday_has_org_role(v_period.organization_id,array[''owner'',''admin'']::text[]) then' || chr(10) ||
        '    raise exception ''Only organization owners or admins can change fiscal period status'';' || chr(10) ||
        '  end if;';
    elsif r.guard_style='multi_year' then
      v_old := '  if not public.oday_has_org_role(v_year.organization_id,array[''owner'',''admin'']::text[]) then' || chr(10) ||
        '    raise exception ''Only organization owners or admins can change fiscal year status'';' || chr(10) ||
        '  end if;';
    end if;

    if position(v_old in v_def)=0 and r.guard_style='multi' then
      v_old := replace(v_old, '.organization_id, array[', '.organization_id,array[');
    end if;

    if position(v_old in v_def)=0 then
      raise exception 'Expected role guard not found in function %', r.function_name;
    end if;

    if r.guard_style in ('multi_period','multi_year') then
      v_new := v_old || chr(10) ||
        format('  if not public.oday_has_module_access(%s.organization_id, %L) then raise exception ''Module access denied''; end if;',
          r.org_ref, r.module_code);
    elsif r.guard_style='param' then
      v_new := v_old || chr(10) ||
        format('  if not public.oday_has_module_access(p_organization_id, %L) then raise exception ''Module access denied''; end if;',
          r.module_code);
    else
      v_new := v_old || chr(10) ||
        format('  if not public.oday_has_module_access(%s.organization_id, %L) then raise exception ''Module access denied''; end if;',
          r.org_ref, r.module_code);
    end if;

    v_def := replace(v_def, v_old, v_new);
    execute v_def;
  end loop;
end;
$patch$;
