-- Review only; apply after approval and backup.
BEGIN;
ALTER TABLE public.categories ADD COLUMN IF NOT EXISTS sort_order integer;
UPDATE public.categories SET sort_order=id WHERE sort_order IS NULL;
ALTER TABLE public.categories ALTER COLUMN sort_order SET DEFAULT 2147483647;
UPDATE public.categories SET name='الطعام والضيافة والحلويات' WHERE id=4 AND name IN ('الطعام وضيافة','الطعام والضيافة','طعام وضيافة');
UPDATE public.categories SET name='زينة وتجهيزات' WHERE id=6 AND name='ديكور وورد';
INSERT INTO public.categories(name,is_available)
SELECT n,true FROM (VALUES ('تجهيز العرائس والتجميل'),('سيارات وباصات للأفراح')) AS v(n)
WHERE NOT EXISTS (SELECT 1 FROM public.categories c WHERE c.name=v.n);
UPDATE public.categories SET sort_order=id WHERE sort_order=2147483647;
ALTER TABLE public.categories ALTER COLUMN sort_order SET NOT NULL;
COMMIT;
SELECT id,name,image_url,is_available FROM public.categories ORDER BY sort_order,id;
