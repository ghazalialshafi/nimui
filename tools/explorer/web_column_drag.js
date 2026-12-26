// usage: node tools/explorer/web_column_drag.js <web dir>
// the explorer's "Table Views" view (index 36): the first table has <header resizable reorderable>.
// Dragging the right edge of "Column A" must move "Column B"; dragging "Column A" over "Column B" must swap them;
// the cursor over a column edge must be col-resize.
const chromium = require('@sparticuz/chromium').default; const puppeteer = require('puppeteer-core'); const http=require('http'),fs=require('fs'),path=require('path');
const dir=process.argv[2];
const srv = http.createServer((q, r) => { let p = path.join(dir, decodeURIComponent(q.url.split('?')[0])); if (p.endsWith('/')) p += 'index.html'; fs.readFile(p,(e,d)=>{ if(e){r.writeHead(404);r.end();}else{r.writeHead(200,{'content-type':p.endsWith('.js')?'text/javascript':p.endsWith('.html')?'text/html':p.endsWith('.ttf')?'font/ttf':'application/octet-stream'});r.end(d);}});});
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
let bad=0; const chk=(n,ok,i)=>{console.log((ok?'PASS  ':'FAIL  ')+n+(i?'  ('+i+')':'')); if(!ok) bad++;};
(async()=>{await new Promise(r=>srv.listen(0,r));const b=await puppeteer.launch({args:chromium.args,executablePath:await chromium.executablePath(),headless:'shell'});const p=await b.newPage();await p.setViewport({width:1280,height:800});const errs=[];p.on('pageerror',e=>errs.push(String(e)));
await p.goto('http://localhost:'+srv.address().port+'/');await p.waitForFunction(()=>window.explorerViewCount>0);await sleep(900);
await p.evaluate(()=>window.explorerShow(36));await sleep(1200);
const rect=(t)=>p.evaluate((t)=>{let best=null;for(const e of document.querySelectorAll('div,span')){if(e.children.length===0&&e.textContent.trim()===t){const r=e.getBoundingClientRect();if(r.width>0&&(!best||r.top<best.y))best={x:r.x,y:r.y,w:r.width,h:r.height};}}return best;},t);
const A0=await rect('Column A'), B0=await rect('Column B');
chk('header texts found', !!A0 && !!B0, JSON.stringify([A0,B0]));
// the right edge of column A = 75 px column starting at the table's left; text A is inset, so use B's left edge as the boundary
const edgeX=B0.x-9, y=B0.y+B0.h/2;
const cur=await p.evaluate((x,y)=>{const e=document.elementFromPoint(x,y);return getComputedStyle(e).cursor;},edgeX,y);
await p.mouse.move(edgeX-20,y);await sleep(100);await p.mouse.move(edgeX,y);await sleep(150);await p.mouse.move(edgeX+1,y);await sleep(100);await p.mouse.move(edgeX+2,y);await sleep(300);   // the cursor follows the style one move later
const cur2=await p.evaluate((x,y)=>{const e=document.elementFromPoint(x,y);let n=e,c='';while(n&&n!==document.body){c=getComputedStyle(n).cursor;if(c&&c!=='auto'&&c!=='default')break;n=n.parentElement}return c;},edgeX,y);
chk('cursor over a resizable edge is col-resize', cur2==='col-resize', cur2);
await p.mouse.down();for(let i=1;i<=8;i++){await p.mouse.move(edgeX+i*6,y);await sleep(30)}await p.mouse.up();await sleep(500);
const B1=await rect('Column B');
chk('dragging the edge of column A moves column B to the right', B1.x-B0.x>=35, (B1.x-B0.x).toFixed(1)+' px');
// reorder: drag "Column A" label over column B
const A1=await rect('Column A'), B2=await rect('Column B');
await p.mouse.move(A1.x+8,A1.y+A1.h/2);await sleep(100);await p.mouse.down();
for(let i=1;i<=14;i++){await p.mouse.move(A1.x+8+i*10,A1.y+A1.h/2);await sleep(30)}await p.mouse.up();await sleep(600);
const A2=await rect('Column A'), B3=await rect('Column B');
chk('dragging column A over column B swaps their order', A2.x>B3.x, 'A.x='+A2.x.toFixed(0)+' B.x='+B3.x.toFixed(0));
chk('no page errors', errs.length===0, errs[0]);
console.log('failures:',bad);await b.close();srv.close();process.exit(bad?1:0);})();
