-- R11 REVIEW ONLY. Run after catalog-migration.sql, only in an isolated database before approval.
-- These are service types, not provider records. No fake providers or prices are created.
BEGIN;
LOCK TABLE public.services IN SHARE ROW EXCLUSIVE MODE;
DO $migration$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.categories WHERE id=4 AND name='الطعام والضيافة والحلويات')
 OR NOT EXISTS (SELECT 1 FROM public.categories WHERE id=6 AND name='زينة وتجهيزات') THEN
   RAISE EXCEPTION 'Apply R11 catalog migration before service types';
 END IF;
END;
$migration$;
INSERT INTO public.services (category_id,name,description,is_available,approval_status,country_code)
SELECT v.category_id,v.name,v.description,true,'approved','SY'
FROM (VALUES
 (4,'المناسف العربية واللحوم','مناسف عربية باللحم للمناسبات'),
 (4,'بوفيه مفتوح','تجهيز بوفيهات طعام للمناسبات'),
 (4,'المهلبية والمحلاية','ضيافة وحلويات الحليب للمناسبات'),
 (4,'علب الحلويات والشوكولاتة','حلويات عربية وشوكولاتة وهدايا للمناسبات'),
 (6,'برج أضوية أفراح حوران','إضاءة الأعراس وتجهيز شلالات الأضوية'),
 (6,'الألعاب النارية','تجهيز عروض المناسبات بواسطة مقدمي الخدمة المرخصين'),
 (6,'الزينة والديكور','زينة وتجهيز أماكن المناسبات')
) v(category_id,name,description)
WHERE NOT EXISTS(SELECT 1 FROM public.services s WHERE s.category_id=v.category_id AND s.name=v.name);
COMMIT;
