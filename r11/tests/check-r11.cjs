// Node-only isolated checks, no network or database writes.
// Run from any directory: node r11/tests/check-r11.cjs
'use strict';
const fs=require('node:fs'),path=require('node:path'),vm=require('node:vm'),assert=require('node:assert/strict');
const root=process.argv[2]?path.resolve(process.argv[2]):path.resolve(__dirname,'../..');
const read=p=>fs.readFileSync(path.join(root,p),'utf8');let passed=0;function check(condition,label){assert(condition,label);passed++}
const index=read('index.html'),admin=read('admin.html'),provider=read('provider.html');
for(const [file,html] of [['index',index],['admin',admin],['provider',provider]]){for(const m of html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi))if(m[1].trim())new vm.Script(m[1],{filename:file+'.js'});check(true,file+' script syntax')}
function extract(html,start,end,name){const body=html.slice(html.indexOf(start),html.indexOf(end,html.indexOf(start)));return vm.runInNewContext(body+'\n'+name)}
const time=extract(provider,'function subscriptionTime(','function subscriptionDate(','subscriptionTime');
const eligible=extract(admin,'function isManageableFreeTrial(','async function manageFreeTrial(','isManageableFreeTrial');
const image=extract(index,'function catalogServiceImage(','async function openCategory(','catalogServiceImage');
const now=Date.parse('2027-02-01T00:00Z'),day=86400000,iso=t=>new Date(t).toISOString(),s={status:'active',starts_at:iso(now-day),ends_at:iso(now+day)},p={name:'الاشتراك المجاني',price:0};
for(const [duration,days] of [[1,1],[day,1],[3*day,3],[7*day,7],[8*day,8]])check(time({...s,ends_at:iso(now+duration)},now).days===days,'countdown '+days);
check(time({...s,ends_at:iso(now)},now).state==='expired','expiry boundary');
check(time({...s,starts_at:iso(now+1)},now).state==='upcoming','scheduled');
check(time({...s,status:'pending'},now).state==='inactive','pending');
check(time({...s,ends_at:null},now).state==='inactive','missing end');
check(eligible(s,p,now),'free trial only');
check(!eligible(s,{...p,price:1},now),'paid plan blocked');
check(!eligible(s,{...p,name:'مدفوع'},now),'non-trial blocked');
check(!eligible({...s,status:'expired'},p,now),'expired blocked');
check(!eligible({...s,ends_at:iso(now)},p,now),'end boundary blocked');
check(eligible({...s,starts_at:iso(now+1)},p,now),'scheduled trial allowed');
check(!eligible({...s,starts_at:null},p,now),'invalid date blocked');
for(const label of ['المناسف العربية واللحوم','بوفيه مفتوح','المهلبية والمحلاية'])check(image(4,label)==='assets/r11/hospitality.webp',label);
check(image(4,'علب الحلويات والشوكولاتة')==='assets/r11/sweets.webp','sweets fallback');
check(image(6,'برج أضوية أفراح حوران')==='assets/r11/decor.webp','decor fallback');
check(image(1,'بوفيه مفتوح')===null,'other category not affected');
for(const n of ['weddings','venues','music','hospitality','photography','decor','bridal','transport','sweets']){const b=fs.readFileSync(path.join(root,'assets/r11',n+'.webp'));check(b.subarray(0,4).toString()==='RIFF'&&b.subarray(8,12).toString()==='WEBP'&&b.length<1024*1024,n+' webp and size')}
check(admin.includes("db.rpc('admin_manage_free_trial'"),'trial rpc wiring');
check(admin.includes("db.rpc('admin_create_flexible_subscription_payment'"),'flexible payment wiring');
check(index.includes('الطعام والضيافة والحلويات'),'merged category');
check(!index.includes("{id:9,name:'الحلويات'}"),'no separate sweets fallback category');
console.log(passed+' R11 static/logic checks PASS. No live database or browser execution.');
