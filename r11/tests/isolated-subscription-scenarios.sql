-- R11 TEST ONLY. Run after fixture and all five R11 migrations in an isolated project.
-- Rolls all synthetic test changes back. Requires the fixture marker; never run on production.
BEGIN;
DO $guard$ BEGIN IF to_regclass('public.r11_test_fixture_marker') IS NULL THEN RAISE EXCEPTION 'Not an R11 test fixture'; END IF; END; $guard$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000011","role":"authenticated","app_metadata":{"role":"admin"}}',true);
DO $test$
DECLARE
 a CONSTANT uuid := '00000000-0000-4000-8000-000000000012';
 b CONSTANT uuid := '00000000-0000-4000-8000-000000000013';
 r jsonb; trial_id bigint; paid_id bigint; payment_id bigint; old_end timestamptz; new_end timestamptz; paid_start timestamptz; paid_end timestamptz; rejected boolean;
BEGIN
 IF (SELECT count(*) FROM public.categories)<>8 OR (SELECT count(*) FROM public.categories WHERE name='الطعام والضيافة والحلويات')<>1 THEN RAISE EXCEPTION 'Catalog merge failed'; END IF;
 IF (SELECT count(*) FROM public.services WHERE name IN ('المناسف العربية واللحوم','بوفيه مفتوح','المهلبية والمحلاية','علب الحلويات والشوكولاتة','برج أضوية أفراح حوران','الألعاب النارية','الزينة والديكور'))<>7 THEN RAISE EXCEPTION 'Service types missing'; END IF;
 r:=public.admin_grant_free_subscription(a,90);
 IF NOT COALESCE((r->>'success')::boolean,false) THEN RAISE EXCEPTION 'Grant trial failed'; END IF;
 trial_id:=(r->>'subscription_id')::bigint;
 SELECT ends_at INTO old_end FROM public.provider_subscriptions WHERE id=trial_id;
 IF NOT EXISTS(SELECT 1 FROM public.provider_subscriptions WHERE id=trial_id AND ends_at-starts_at=interval '90 days' AND status='active') THEN RAISE EXCEPTION 'Wrong trial duration'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.service_providers WHERE owner_user_id=a AND is_active) THEN RAISE EXCEPTION 'Approved trial did not publish'; END IF;
 r:=public.admin_manage_free_trial(trial_id,'extend',30);
 SELECT ends_at INTO new_end FROM public.provider_subscriptions WHERE id=trial_id;
 IF new_end IS DISTINCT FROM old_end+interval '30 days' THEN RAISE EXCEPTION 'Trial extension wrong'; END IF;
 rejected:=false; BEGIN PERFORM public.admin_grant_free_subscription(a,30); EXCEPTION WHEN OTHERS THEN rejected:=true; END; IF NOT rejected THEN RAISE EXCEPTION 'Duplicate trial allowed'; END IF;
 r:=public.admin_create_flexible_subscription_payment(a,27.5,'usd','sham_cash','R11-fixture',NULL,45);
 paid_id:=(r->>'subscription_id')::bigint;payment_id:=(r->>'payment_id')::bigint;
 IF NOT EXISTS(SELECT 1 FROM public.provider_subscriptions WHERE id=paid_id AND status='pending' AND starts_at IS NULL AND ends_at IS NULL) THEN RAISE EXCEPTION 'Pending payment activated subscription'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.subscription_payments WHERE id=payment_id AND amount=27.5 AND currency='USD' AND payment_method='sham_cash' AND plan_duration_days_snapshot=45 AND status='pending') THEN RAISE EXCEPTION 'Flexible agreement snapshot wrong'; END IF;
 r:=public.admin_confirm_subscription_payment(payment_id);
 SELECT starts_at,ends_at INTO paid_start,paid_end FROM public.provider_subscriptions WHERE id=paid_id;
 IF paid_start IS DISTINCT FROM new_end OR paid_end IS DISTINCT FROM paid_start+interval '45 days' THEN RAISE EXCEPTION 'Paid period overlaps trial or wrong length'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.subscription_payments WHERE id=payment_id AND status='confirmed' AND confirmed_by='00000000-0000-4000-8000-000000000011') THEN RAISE EXCEPTION 'Receipt not confirmed'; END IF;
 rejected:=false; BEGIN PERFORM public.admin_confirm_subscription_payment(payment_id); EXCEPTION WHEN OTHERS THEN rejected:=true; END; IF NOT rejected THEN RAISE EXCEPTION 'Duplicate confirmation allowed'; END IF;
 rejected:=false; BEGIN PERFORM public.admin_manage_free_trial(trial_id,'extend',1); EXCEPTION WHEN OTHERS THEN rejected:=true; END; IF NOT rejected THEN RAISE EXCEPTION 'Trial extension overlapped paid term'; END IF;
 rejected:=false; BEGIN PERFORM public.admin_manage_free_trial(paid_id,'end',NULL); EXCEPTION WHEN OTHERS THEN rejected:=true; END; IF NOT rejected THEN RAISE EXCEPTION 'Paid subscription can be ended as trial'; END IF;
 r:=public.admin_manage_free_trial(trial_id,'end',NULL);
 IF NOT EXISTS(SELECT 1 FROM public.provider_subscriptions WHERE id=trial_id AND status='expired') THEN RAISE EXCEPTION 'Trial did not end'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.provider_subscriptions WHERE id=paid_id AND starts_at=paid_start AND ends_at=paid_end AND status='active') THEN RAISE EXCEPTION 'Paid dates modified'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.service_providers WHERE owner_user_id=a AND is_active) THEN RAISE EXCEPTION 'Future paid publication intent lost'; END IF;
 PERFORM public.admin_run_subscription_expiry();
 IF NOT EXISTS(SELECT 1 FROM public.service_providers WHERE owner_user_id=a AND is_active) THEN RAISE EXCEPTION 'Expiry job lost scheduled paid publication intent'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.provider_profiles WHERE user_id=a AND portal_enabled AND approval_status='approved') THEN RAISE EXCEPTION 'Provider portal was disabled'; END IF;
 IF (SELECT count(*) FROM public.admin_system_logs WHERE area='subscriptions' AND details->>'subscription_id'=trial_id::text)<>2 THEN RAISE EXCEPTION 'Trial audit entries missing'; END IF;
 -- B receives a short subscription and no access to A's payment.
 r:=public.admin_create_flexible_subscription_payment(b,3,'SYP','cash',NULL,NULL,1);
 PERFORM public.admin_confirm_subscription_payment((r->>'payment_id')::bigint);
 -- Advertisements RLS: current public only.
 INSERT INTO public.office_ads(title,image_path,starts_at,ends_at,is_active) VALUES ('Active fixture','assets/r11/decor.webp',now()-interval '1 hour',now()+interval '1 hour',true),('Expired fixture','assets/r11/decor.webp',now()-interval '2 hours',now()-interval '1 hour',true),('Inactive fixture','assets/r11/decor.webp',now()-interval '1 hour',now()+interval '1 hour',false);
END;
$test$;
SELECT set_config('request.jwt.claims','{"sub":"00000000-0000-4000-8000-000000000013","role":"authenticated","app_metadata":{"role":"provider"}}',true);
DO $test$ DECLARE rejected boolean; BEGIN
 IF EXISTS(SELECT 1 FROM public.subscription_payments WHERE provider_id='00000000-0000-4000-8000-000000000012') THEN RAISE EXCEPTION 'B can see A payments'; END IF;
 IF EXISTS(SELECT 1 FROM public.provider_subscriptions WHERE provider_id='00000000-0000-4000-8000-000000000012') THEN RAISE EXCEPTION 'B can see A subscriptions'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.subscription_payments WHERE provider_id='00000000-0000-4000-8000-000000000013') THEN RAISE EXCEPTION 'B cannot see own payment'; END IF;
 rejected:=false; BEGIN PERFORM public.admin_create_flexible_subscription_payment('00000000-0000-4000-8000-000000000013',1,'SYP','cash',NULL,NULL,1); EXCEPTION WHEN OTHERS THEN rejected:=true; END; IF NOT rejected THEN RAISE EXCEPTION 'Provider can create payment'; END IF;
 rejected:=false; BEGIN PERFORM public.admin_manage_free_trial(1,'extend',30); EXCEPTION WHEN OTHERS THEN rejected:=true; END; IF NOT rejected THEN RAISE EXCEPTION 'Provider can modify trial'; END IF;
 rejected:=false; BEGIN INSERT INTO public.office_ads(title,image_path,ends_at,is_active) VALUES('Forbidden','x',now()+interval '1 hour',true); EXCEPTION WHEN OTHERS THEN rejected:=true; END; IF NOT rejected THEN RAISE EXCEPTION 'Provider can publish ad'; END IF;
END; $test$;
RESET ROLE;
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims','{"role":"anon"}',true);
DO $test$ BEGIN
 IF (SELECT count(*) FROM public.office_ads)<>1 THEN RAISE EXCEPTION 'Public ad visibility wrong'; END IF;
 IF EXISTS(SELECT 1 FROM public.service_providers WHERE name='Fixture Provider A') THEN RAISE EXCEPTION 'Expired provider visible publicly'; END IF;
 IF has_function_privilege('anon','public.admin_manage_free_trial(bigint,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'Anonymous trial RPC accessible'; END IF;
END; $test$;
RESET ROLE;
-- Simulate time reaching the scheduled paid window using synthetic dates only.
UPDATE public.provider_subscriptions SET starts_at=now()-interval '1 minute',ends_at=now()+interval '45 days' WHERE provider_id='00000000-0000-4000-8000-000000000012' AND status='active';
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims','{"role":"anon"}',true);
DO $test$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.service_providers WHERE name='Fixture Provider A') THEN RAISE EXCEPTION 'Scheduled paid provider did not reappear'; END IF;
END; $test$;
RESET ROLE;
ROLLBACK;
SELECT 'R11 isolated SQL scenarios PASS' AS result;
