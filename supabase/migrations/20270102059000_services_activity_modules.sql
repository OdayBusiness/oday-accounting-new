
insert into public.activity_modules(activity_type_id,module_code)
select a.id,m.module_code
from public.activity_types a
cross join lateral unnest(array['products','sales']) as m(module_code)
where a.is_active and a.code='services'
on conflict (activity_type_id,module_code) do nothing;
