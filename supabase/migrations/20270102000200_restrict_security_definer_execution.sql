-- Restrict SECURITY DEFINER RPC execution to signed-in users.
-- Trigger-only profile creation is not an RPC endpoint.
REVOKE EXECUTE ON FUNCTION public.oday_accept_organization_invitation(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_activate_subscription(uuid, uuid, timestamptz, timestamptz) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_approve_application(uuid, text, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_approve_organization(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_confirm_subscription_payment(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_create_organization(text, uuid, text, text, uuid, text, text, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_create_profile() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.oday_has_org_role(uuid, text[]) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_has_valid_subscription(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_is_group_member(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_is_org_member(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_is_platform_admin() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_submit_organization_application(text, text, text, text, uuid, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.oday_suspend_organization(uuid, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.oday_accept_organization_invitation(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_activate_subscription(uuid, uuid, timestamptz, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_approve_application(uuid, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_approve_organization(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_confirm_subscription_payment(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_create_organization(text, uuid, text, text, uuid, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_has_org_role(uuid, text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_has_valid_subscription(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_is_group_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_is_org_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_is_platform_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_submit_organization_application(text, text, text, text, uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.oday_suspend_organization(uuid, text) TO authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
