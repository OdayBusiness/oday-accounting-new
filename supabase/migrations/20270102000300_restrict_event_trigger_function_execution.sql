-- This event-trigger function is invoked by PostgreSQL's DDL event trigger,
-- not by application RPC calls. Remove API execution privileges.
REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated;
