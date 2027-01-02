
insert into public.activity_modules(activity_type_id,module_code)
select id,'fiscal_periods' from public.activity_types where is_active
on conflict (activity_type_id,module_code) do nothing;
