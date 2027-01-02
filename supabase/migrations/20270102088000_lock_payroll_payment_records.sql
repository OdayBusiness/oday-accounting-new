
drop policy if exists payroll_run_payments_manage on public.payroll_run_payments;
revoke insert,update,delete on public.payroll_run_payments from authenticated;
grant select on public.payroll_run_payments to authenticated;
