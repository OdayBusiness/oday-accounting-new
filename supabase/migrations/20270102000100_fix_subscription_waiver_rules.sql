-- Correct subscription exemption semantics:
-- Only the explicitly named free plan may be waived.
-- Zero-priced commercial plans remain unpaid until their pricing is configured.
CREATE OR REPLACE FUNCTION public.oday_approve_application(
    p_application_id uuid,
    p_group_name text DEFAULT NULL::text,
    p_branch_name text DEFAULT 'الفرع الرئيسي'::text,
    p_plan_code text DEFAULT 'free'::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_app public.organization_applications%rowtype;
    v_group_id uuid;
    v_org_id uuid;
    v_plan_id uuid;
    v_plan_price numeric;
    v_payment_status text;
    v_plan_code text;
BEGIN
    IF NOT public.oday_is_platform_admin() THEN
        RAISE EXCEPTION 'Access denied';
    END IF;

    SELECT *
    INTO v_app
    FROM public.organization_applications
    WHERE id = p_application_id
    FOR UPDATE;

    IF NOT FOUND OR v_app.status <> 'pending' THEN
        RAISE EXCEPTION 'Application not found or not pending';
    END IF;

    SELECT id, price, code
    INTO v_plan_id, v_plan_price, v_plan_code
    FROM public.subscription_plans
    WHERE code = p_plan_code
      AND is_active = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Plan not found or inactive';
    END IF;

    IF v_plan_price < 0 THEN
        RAISE EXCEPTION 'Invalid subscription price';
    END IF;

    v_payment_status := CASE
        WHEN v_plan_code = 'free' AND v_plan_price = 0 THEN 'waived'
        ELSE 'unpaid'
    END;

    INSERT INTO public.company_groups (name, legal_name, country, currency_code)
    VALUES (
        COALESCE(NULLIF(TRIM(p_group_name), ''), v_app.organization_name),
        v_app.organization_name,
        v_app.country,
        'ILS'
    )
    RETURNING id INTO v_group_id;

    INSERT INTO public.organizations (
        group_id, activity_type_id, name, legal_name, email, phone,
        country, currency_code, status
    )
    VALUES (
        v_group_id, v_app.activity_type_id, v_app.organization_name,
        v_app.organization_name, v_app.email, v_app.phone,
        v_app.country, 'ILS', 'pending'
    )
    RETURNING id INTO v_org_id;

    INSERT INTO public.branches (
        organization_id, name, branch_code, is_main, is_active
    )
    VALUES (
        v_org_id,
        COALESCE(NULLIF(TRIM(p_branch_name), ''), 'الفرع الرئيسي'),
        'MAIN', true, true
    );

    INSERT INTO public.subscriptions (
        organization_id, plan_id, plan_name, status,
        payment_status, starts_at, expires_at
    )
    VALUES (
        v_org_id, v_plan_id, v_plan_code, 'pending',
        v_payment_status, NULL, NULL
    );

    INSERT INTO public.organization_invitations (
        organization_id, email, role, status, invited_by
    )
    VALUES (
        v_org_id, LOWER(TRIM(v_app.email)), 'owner', 'pending', auth.uid()
    );

    UPDATE public.organization_applications
    SET status = 'approved',
        reviewed_at = now(),
        reviewed_by = auth.uid()
    WHERE id = p_application_id;

    INSERT INTO public.audit_logs (
        organization_id, user_id, action, entity_type, entity_id, details
    )
    VALUES (
        v_org_id, auth.uid(), 'organization_created_pending',
        'organization', v_org_id::text,
        jsonb_build_object(
            'application_id', p_application_id,
            'organization_name', v_app.organization_name,
            'plan_code', v_plan_code,
            'payment_status', v_payment_status
        )
    );

    RETURN v_org_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.oday_create_organization(
    p_organization_name text,
    p_activity_type_id uuid,
    p_email text,
    p_country text,
    p_plan_id uuid,
    p_phone text DEFAULT NULL::text,
    p_currency_code text DEFAULT 'ILS'::text,
    p_group_name text DEFAULT NULL::text,
    p_branch_name text DEFAULT 'الفرع الرئيسي'::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
    v_group_id uuid;
    v_org_id uuid;
    v_plan_price numeric;
    v_plan_code text;
    v_payment_status text;
BEGIN
    IF NOT public.oday_is_platform_admin() THEN
        RAISE EXCEPTION 'Access denied';
    END IF;

    IF NULLIF(TRIM(p_organization_name), '') IS NULL THEN
        RAISE EXCEPTION 'Organization name is required';
    END IF;

    IF NULLIF(TRIM(p_email), '') IS NULL THEN
        RAISE EXCEPTION 'Owner email is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.activity_types
        WHERE id = p_activity_type_id
          AND is_active = true
    ) THEN
        RAISE EXCEPTION 'Invalid or inactive activity';
    END IF;

    SELECT price, code
    INTO v_plan_price, v_plan_code
    FROM public.subscription_plans
    WHERE id = p_plan_id
      AND is_active = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid or inactive subscription plan';
    END IF;

    IF v_plan_price < 0 THEN
        RAISE EXCEPTION 'Invalid subscription price';
    END IF;

    v_payment_status := CASE
        WHEN v_plan_code = 'free' AND v_plan_price = 0 THEN 'waived'
        ELSE 'unpaid'
    END;

    INSERT INTO public.company_groups (name, legal_name, country, currency_code)
    VALUES (
        COALESCE(NULLIF(TRIM(p_group_name), ''), TRIM(p_organization_name)),
        TRIM(p_organization_name),
        p_country,
        COALESCE(NULLIF(TRIM(p_currency_code), ''), 'ILS')
    )
    RETURNING id INTO v_group_id;

    INSERT INTO public.organizations (
        group_id, activity_type_id, name, legal_name, email, phone,
        country, currency_code, status
    )
    VALUES (
        v_group_id, p_activity_type_id, TRIM(p_organization_name),
        TRIM(p_organization_name), LOWER(TRIM(p_email)), p_phone,
        p_country, COALESCE(NULLIF(TRIM(p_currency_code), ''), 'ILS'),
        'pending'
    )
    RETURNING id INTO v_org_id;

    INSERT INTO public.branches (
        organization_id, name, branch_code, is_main, is_active
    )
    VALUES (
        v_org_id,
        COALESCE(NULLIF(TRIM(p_branch_name), ''), 'الفرع الرئيسي'),
        'MAIN', true, true
    );

    INSERT INTO public.subscriptions (
        organization_id, plan_id, plan_name, status,
        payment_status, starts_at, expires_at
    )
    VALUES (
        v_org_id, p_plan_id, v_plan_code, 'pending',
        v_payment_status, NULL, NULL
    );

    INSERT INTO public.organization_invitations (
        organization_id, email, role, status, invited_by
    )
    VALUES (
        v_org_id, LOWER(TRIM(p_email)), 'owner', 'pending', auth.uid()
    );

    INSERT INTO public.audit_logs (
        organization_id, user_id, action, entity_type, entity_id, details
    )
    VALUES (
        v_org_id, auth.uid(), 'organization_created_pending',
        'organization', v_org_id::text,
        jsonb_build_object(
            'organization_name', p_organization_name,
            'plan_code', v_plan_code,
            'payment_status', v_payment_status
        )
    );

    RETURN v_org_id;
END;
$function$;
