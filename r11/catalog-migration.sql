-- Review only; apply after approval and backup.
BEGIN;
UPDATE public.categories SET name='زينة وتجهيزات' WHERE id=6 AND name='ديكور وورد';
INSERT INTO public.categories(name,is_available)
SELECT n,true FROM (VALUES ('تجهيز العرائس والتجميل'),('سيارات وباصات للأفراح')) AS v(n)
WHERE NOT EXISTS (SELECT 1 FROM public.categories c WHERE c.name=v.n);
COMMIT;
SELECT id,name,image_url,is_available FROM public.categories ORDER BY id;
