const {chromium}=require('playwright');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const root=path.resolve(process.argv[2]||path.resolve(__dirname,'../..'));
const names=['أفراح وأعراس','صالات ومزارع','مطربين وفرق','الطعام والضيافة والحلويات','تصوير ومصورون','زينة وتجهيزات','تجهيز العرائس والتجميل','سيارات وباصات للأفراح'];
const categories=names.map((name,i)=>({id:i+1,name,is_available:true,image_url:null}));
const services=['المناسف العربية واللحوم','بوفيه مفتوح','المهلبية والمحلاية','علب الحلويات والشوكولاتة'].map((name,i)=>({id:100+i,name,category_id:4,is_available:true,approval_status:'approved'}));
const data={categories,services,platform_markets:{settings:{}},country_regions:[{id:1,name_ar:'درعا'}],office_ads:[],promotions:[],service_media:[]};
const stub=`window.supabase={createClient:()=>({from:(name)=>{const r={data:(${JSON.stringify(data)})[name]??[],error:null};const q=new Proxy({then:(resolve,reject)=>Promise.resolve(r).then(resolve,reject)},{get(t,k){return k in t?t[k]:(...args)=>q}});return q;}})};`;
(async()=>{const browser=await chromium.launch({...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{}),headless:true,args:['--no-sandbox']});try{
 let n=0;for(const width of [320,390,768]){
  const page=await browser.newPage({viewport:{width,height:850}}),errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',async route=>{const u=new URL(route.request().url());if(u.hostname==='cdn.jsdelivr.net'&&u.pathname.includes('supabase'))return route.fulfill({contentType:'application/javascript',body:stub});
    if(u.hostname!=='kammlet.test')return route.abort();const f=path.join(root,decodeURIComponent(u.pathname));if(fs.existsSync(f)&&fs.statSync(f).isFile())return route.fulfill({path:f});return route.abort();});
  await page.goto('https://kammlet.test/index.html');await page.locator('#category-grid .category-card').last().waitFor();
  assert.equal(await page.locator('#category-grid .category-card').count(),8);n++;
  await page.locator('#category-grid').scrollIntoViewIfNeeded();
  await page.waitForFunction(()=>[...document.querySelectorAll('#category-grid .category-photo')].length===8&&[...document.querySelectorAll('#category-grid .category-photo')].every(i=>i.complete&&i.naturalWidth>0));n++;
  assert.equal(await page.locator('#category-grid .category-card strong').nth(3).textContent(),names[3]);n++;
  const cols=await page.locator('#category-grid').evaluate(e=>getComputedStyle(e).gridTemplateColumns.split(' ').length);assert.equal(cols,width<=340?2:width>=760?4:3);n++;
  assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'horizontal overflow at '+width);n++;
  if(width===390)await page.screenshot({path:'review-mobile.png',fullPage:true});
  await page.locator('#category-grid .category-card').nth(3).click();await page.locator('#services-list .service-row').last().waitFor();
  assert.equal(await page.locator('#services-list .service-row').count(),4);n++;
  assert.equal(await page.locator('#services-list .service-row img').count(),4);n++;
  assert.equal(await page.locator('#services-list .service-row img').first().getAttribute('src'),'assets/r11/hospitality.webp');n++;
  assert.equal(await page.locator('#services-list .service-row img').last().getAttribute('src'),'assets/r11/sweets.webp');n++;
  assert.deepEqual(errors,[]);n++;await page.close();
 }console.log(n+' isolated browser assertions PASS (320/390/768px, mock database, no live requests)');}finally{await browser.close()}})().catch(e=>{console.error(e);process.exit(1)});