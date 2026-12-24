-- Review only. Existing payment RPC remains unchanged.
BEGIN;
CREATE OR REPLACE FUNCTION public.admin_create_flexible_subscription_payment(p_provider_id uuid, p_amount numeric, p_currency text, p_payment_method text, p_reference_code text DEFAULT NULL::text, p_admin_note text DEFAULT NULL::text, p_duration_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_plan_id bigint;
  v_subscription_id bigint;
  v_payment_id bigint;
  v_setting jsonb;
  v_expected_amount numeric;
  v_expected_currency text;
  v_duration integer;
begin
  if auth.uid() is null
     or (select auth.jwt() -> 'app_metadata' ->> 'role') is distinct from 'admin' then
    raise exception 'صلاحية الإدارة مطلوبة';
  end if;
  if p_provider_id is null then raise exception 'اختر حساب مقدم الخدمة'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'مبلغ الدفعة يجب أن يكون أكبر من صفر'; end if;
  if nullif(trim(p_currency),'') is null then raise exception 'حدد العملة'; end if;
  if nullif(trim(p_payment_method),'') is null then raise exception 'حدد طريقة الدفع'; end if;
  if not exists (select 1 from public.provider_profiles where user_id=p_provider_id) then
    raise exception 'حساب مقدم الخدمة غير موجود';
  end if;

  select setting_value into v_setting from public.platform_settings
  where setting_key='provider_monthly_subscription';

  if coalesce((v_setting->>'enabled')::boolean,true) is false then
    raise exception 'نظام الاشتراكات متوقف حالياً من إعدادات الإدارة';
  end if;

  select id,price,duration_days,currency
    into v_plan_id,v_expected_amount,v_duration,v_expected_currency
  from public.subscription_plans
  where is_active=true
  order by created_at desc,id desc limit 1;

  if v_plan_id is null then raise exception 'لا توجد خطة اشتراك مفعلة'; end if;
  if p_duration_days is null or p_duration_days < 1 or p_duration_days > 3660 then raise exception 'مدة الاشتراك غير صحيحة'; end if;
  if p_amount <> round(p_amount,2) or p_amount::text in ('NaN','Infinity','-Infinity') then raise exception 'مبلغ غير صحيح'; end if;
  v_expected_amount := p_amount;
  v_expected_currency := upper(trim(p_currency));
  v_duration := p_duration_days;

  insert into public.provider_subscriptions(provider_id,plan_id,status,currency)
  values(p_provider_id,v_plan_id,'pending',upper(trim(p_currency)))
  returning id into v_subscription_id;

  insert into public.subscription_payments(
    subscription_id,provider_id,amount,currency,payment_method,
    reference_code,status,admin_note,plan_price_snapshot,
    plan_currency_snapshot,plan_duration_days_snapshot
  )
  values(
    v_subscription_id,p_provider_id,p_amount,upper(trim(p_currency)),
    trim(p_payment_method),nullif(trim(p_reference_code),''),'pending',
    nullif(trim(p_admin_note),''),v_expected_amount,upper(v_expected_currency),v_duration
  )
  returning id into v_payment_id;

  return jsonb_build_object('success',true,'subscription_id',v_subscription_id,'payment_id',v_payment_id);
end;
$function$
;
REVOKE ALL ON FUNCTION public.admin_create_flexible_subscription_payment(uuid,numeric,text,text,text,text,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_flexible_subscription_payment(uuid,numeric,text,text,text,text,integer) TO authenticated;
COMMIT;
