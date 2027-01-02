
drop trigger if exists audit_production_orders_posted on public.production_orders;
create trigger audit_production_orders_posted after insert or update of status on public.production_orders
for each row execute function public.oday_audit_posted_financial_record();
