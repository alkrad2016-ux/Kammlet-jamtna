-- R11 REVIEW ONLY: apply to isolated test database first; never auto-deploy.
BEGIN;
CREATE OR REPLACE FUNCTION public.admin_confirm_subscription_payment(p_payment_id bigint, p_admin_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v_payment public.subscription_payments%rowtype;
  v_subscription public.provider_subscriptions%rowtype;
  v_duration integer;
  v_expected_amount numeric;
  v_expected_currency text;
  v_start timestamptz;
  v_end timestamptz;
  v_publish_enabled boolean := false;
  v_has_current_subscription boolean := false;
  v_has_future_subscription boolean := false;
BEGIN
  IF auth.uid() IS NULL OR (SELECT auth.jwt() -> 'app_metadata' ->> 'role') IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'صلاحية الإدارة مطلوبة';
  END IF;
  -- Serialize payment confirmation with free-trial management for this provider.
  PERFORM 1 FROM public.provider_profiles pp
  WHERE pp.user_id=(SELECT sp.provider_id FROM public.subscription_payments sp WHERE sp.id=p_payment_id)
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'حساب مقدم الخدمة غير موجود'; END IF;
  SELECT * INTO v_payment FROM public.subscription_payments WHERE id=p_payment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'سجل الدفعة غير موجود'; END IF;
  IF v_payment.status <> 'pending' THEN RAISE EXCEPTION 'هذه الدفعة لم تعد بانتظار التأكيد'; END IF;
  SELECT * INTO v_subscription FROM public.provider_subscriptions WHERE id=v_payment.subscription_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'الاشتراك المرتبط بالدفعة غير موجود'; END IF;
  IF v_subscription.provider_id <> v_payment.provider_id THEN RAISE EXCEPTION 'عدم تطابق مقدم الخدمة بين الاشتراك والدفعة'; END IF;
  v_expected_amount := COALESCE(v_payment.plan_price_snapshot,v_payment.amount);
  v_expected_currency := COALESCE(NULLIF(v_payment.plan_currency_snapshot,''),v_payment.currency);
  v_duration := COALESCE(v_payment.plan_duration_days_snapshot,30);
  IF v_duration < 1 OR v_expected_amount <= 0 THEN RAISE EXCEPTION 'بيانات السعر أو مدة الاشتراك غير صحيحة'; END IF;
  IF round(v_payment.amount,2) <> round(v_expected_amount,2) THEN RAISE EXCEPTION 'مبلغ الدفعة لا يطابق السعر المحفوظ وقت إنشائها'; END IF;
  IF upper(v_payment.currency) <> upper(v_expected_currency) THEN RAISE EXCEPTION 'عملة الدفعة لا تطابق العملة المحفوظة وقت إنشائها'; END IF;
  SELECT greatest(now(),COALESCE(max(ends_at),now())) INTO v_start
  FROM public.provider_subscriptions
  WHERE provider_id=v_payment.provider_id AND status='active' AND ends_at>now() AND id<>v_subscription.id;
  v_end := v_start + make_interval(days=>v_duration);
  UPDATE public.provider_subscriptions SET status='active',starts_at=v_start,ends_at=v_end,currency=upper(v_expected_currency) WHERE id=v_subscription.id;
  UPDATE public.subscription_payments SET status='confirmed',received_at=COALESCE(received_at,now()),confirmed_at=now(),confirmed_by=auth.uid(),admin_note=COALESCE(p_admin_note,admin_note) WHERE id=p_payment_id;
  SELECT COALESCE((ps.setting_value->>'enabled')::boolean,false) INTO v_publish_enabled
  FROM public.platform_settings ps WHERE ps.setting_key='provider_publishing' LIMIT 1;
  v_publish_enabled := COALESCE(v_publish_enabled,false);
  SELECT EXISTS(
    SELECT 1 FROM public.provider_subscriptions ps
    WHERE ps.provider_id=v_payment.provider_id AND ps.status='active'
      AND ps.starts_at IS NOT NULL AND ps.starts_at<=now()
      AND ps.ends_at IS NOT NULL AND ps.ends_at>now()
  ) INTO v_has_current_subscription;
  SELECT EXISTS(SELECT 1 FROM public.provider_subscriptions ps WHERE ps.provider_id=v_payment.provider_id AND ps.status='active' AND ps.starts_at>now() AND ps.ends_at>ps.starts_at) INTO v_has_future_subscription;
  UPDATE public.service_providers sp SET is_active=false WHERE sp.owner_user_id=v_payment.provider_id;
  IF v_publish_enabled AND (v_has_current_subscription OR v_has_future_subscription) THEN
    UPDATE public.service_providers sp SET is_active=true
    WHERE sp.owner_user_id=v_payment.provider_id AND sp.approval_status='approved'
      AND EXISTS(SELECT 1 FROM public.provider_profiles pp WHERE pp.user_id=sp.owner_user_id AND pp.approval_status='approved' AND pp.portal_enabled=true)
      AND EXISTS(
        SELECT 1 FROM public.provider_services ps JOIN public.services s ON s.id=ps.service_id
        WHERE ps.provider_id=sp.id AND ps.is_active=true AND ps.approval_status='approved'
          AND s.is_available=true AND s.approval_status='approved'
      );
  END IF;
  RETURN jsonb_build_object('success',true,'payment_id',p_payment_id,'subscription_id',v_subscription.id,
    'starts_at',v_start,'ends_at',v_end,'publishing_enabled',v_publish_enabled,
    'provider_published',(v_publish_enabled AND v_has_current_subscription));
END;
$function$;
CREATE OR REPLACE FUNCTION public.admin_manage_free_trial(
  p_subscription_id bigint, p_action text, p_extra_days integer DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path TO ''
AS $function$
DECLARE
  v_subscription public.provider_subscriptions%ROWTYPE;
  v_provider uuid;
  v_previous_end timestamptz;
  v_new_end timestamptz;
  v_now timestamptz;
BEGIN
  IF auth.uid() IS NULL OR (SELECT auth.jwt()->'app_metadata'->>'role') IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'صلاحية الإدارة مطلوبة';
  END IF;
  IF p_action IS NULL OR p_action NOT IN ('extend','end') THEN RAISE EXCEPTION 'عملية غير صحيحة'; END IF;
  SELECT provider_id INTO v_provider FROM public.provider_subscriptions WHERE id=p_subscription_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'الاشتراك غير موجود'; END IF;
  PERFORM 1 FROM public.provider_profiles WHERE user_id=v_provider FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'حساب مقدم الخدمة غير موجود'; END IF;
  SELECT * INTO v_subscription FROM public.provider_subscriptions WHERE id=p_subscription_id AND provider_id=v_provider FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'الاشتراك غير موجود'; END IF;
  v_now := clock_timestamp();
  IF v_subscription.status <> 'active' OR v_subscription.starts_at IS NULL OR v_subscription.ends_at IS NULL
     OR v_subscription.ends_at <= v_now OR v_subscription.ends_at <= v_subscription.starts_at THEN
    RAISE EXCEPTION 'التجربة ليست فعالة أو مجدولة';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.subscription_plans WHERE id=v_subscription.plan_id AND name='الاشتراك المجاني' AND price=0)
     OR EXISTS (SELECT 1 FROM public.subscription_payments WHERE subscription_id=p_subscription_id) THEN
    RAISE EXCEPTION 'لا يسمح بتغيير الاشتراكات المدفوعة بهذه العملية';
  END IF;
  v_previous_end := v_subscription.ends_at;
  IF p_action='extend' THEN
    IF p_extra_days IS NULL OR p_extra_days NOT BETWEEN 1 AND 365 THEN RAISE EXCEPTION 'مدة التمديد من يوم إلى 365 يوماً'; END IF;
    v_new_end := v_previous_end + make_interval(days=>p_extra_days);
    IF EXISTS (SELECT 1 FROM public.provider_subscriptions
      WHERE provider_id=v_provider AND id<>p_subscription_id AND status='active'
      AND starts_at<v_new_end AND ends_at>v_subscription.starts_at) THEN
      RAISE EXCEPTION 'يتعارض التمديد مع اشتراك آخر؛ لن يتم تغيير تاريخ الاشتراك المدفوع';
    END IF;
    UPDATE public.provider_subscriptions SET ends_at=v_new_end WHERE id=p_subscription_id;
  ELSE
    IF v_subscription.starts_at>v_now THEN
      -- Cancel a future trial without changing its original scheduled dates.
      UPDATE public.provider_subscriptions SET status='cancelled' WHERE id=p_subscription_id;
      v_new_end:=v_previous_end;
    ELSE
      v_new_end:=v_now;
      UPDATE public.provider_subscriptions SET status='expired',ends_at=v_new_end WHERE id=p_subscription_id;
    END IF;
    -- Keep existing publication intent for a future paid period. Public RLS still hides the gap.
    IF NOT EXISTS (SELECT 1 FROM public.provider_subscriptions WHERE provider_id=v_provider AND status='active'
      AND starts_at IS NOT NULL AND ends_at>v_now AND ends_at>starts_at) THEN
      UPDATE public.service_providers SET is_active=false WHERE owner_user_id=v_provider;
    END IF;
  END IF;
  INSERT INTO public.admin_system_logs(area,severity,message,details,created_by)
    VALUES ('subscriptions','info',CASE WHEN p_action='extend' THEN 'تمديد تجربة مجانية' ELSE 'إنهاء تجربة مجانية' END,
      jsonb_build_object('subscription_id',p_subscription_id,'provider_id',v_provider,'action',p_action,
       'old_end',v_previous_end,'new_end',v_new_end,'extra_days',p_extra_days),auth.uid());
  RETURN jsonb_build_object('success',true,'subscription_id',p_subscription_id,'ends_at',v_new_end,'action',p_action);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_manage_free_trial(bigint,text,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_manage_free_trial(bigint,text,integer) TO authenticated;
-- Keep publication intent for a scheduled period; the existing public RLS enforces current timestamps.
CREATE OR REPLACE FUNCTION public._expire_provider_subscriptions()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_expired integer:=0;
  v_profiles integer:=0;
  v_providers integer:=0;
begin
  if current_user not in ('postgres','supabase_admin')
     and (
       auth.uid() is null
       or (select auth.jwt()->'app_metadata'->>'role') is distinct from 'admin'
     ) then
    raise exception 'صلاحية الإدارة مطلوبة';
  end if;

  update public.provider_subscriptions
  set status='expired'
  where status='active'
    and ends_at is not null
    and ends_at<=now();
  get diagnostics v_expired=row_count;

  -- Keep portal access for approved accounts; subscription expiry only hides public listings.
  update public.provider_profiles pp
  set is_active=true
  where pp.portal_enabled=true
    and pp.approval_status='approved'
    and pp.is_active=false;
  get diagnostics v_profiles=row_count;

  update public.service_providers sp
  set is_active=false
  where sp.is_active=true
    and sp.owner_user_id is not null
    and not exists(
      select 1 from public.provider_subscriptions ps
      where ps.provider_id=sp.owner_user_id
        and ps.status='active'
        and ps.starts_at is not null
        and ps.ends_at is not null and ps.ends_at>now() and ps.ends_at>ps.starts_at
    );
  get diagnostics v_providers=row_count;

  return jsonb_build_object(
    'expired_subscriptions',v_expired,
    'portal_profiles_kept',v_profiles,
    'hidden_provider_listings',v_providers,
    'checked_at',now()
  );
end;
$function$;
COMMIT;
