// Every change made to upstream/index.html. Each `find` must occur exactly once, so an
// upstream update that moves something fails the build and names the patch to look at.
import { readFileSync } from 'node:fs';
const read = name => readFileSync(new URL(`app/${name}`, import.meta.url), 'utf8');

export const patches = [
  {
    name: 'head',
    find: '<title>暗盒 Darkbox</title>',
    replace: `<title>暗盒 Darkbox</title>
<link rel="manifest" href="manifest.webmanifest">
<link rel="icon" href="lens-tab.png" type="image/png">
<link rel="apple-touch-icon" href="lens-touch.png">
<link rel="stylesheet" href="darkbox.css">
<meta name="theme-color" content="#FFC800">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-title" content="Darkbox">`
  },
  // A slow font server must not hold up the first paint.
  ...['Bricolage', 'ZCOOL'].map(family => ({
    name: `load ${family} in the background`,
    find: `<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=${family}`,
    replace: `<link rel="stylesheet" media="print" onload="this.media='all'" href="https://fonts.googleapis.com/css2?family=${family}`
  })),
  {
    name: 'loading message',
    find: '<span class="status-text" id="msg">正在载入示例</span>',
    replace: '<span class="status-text" id="msg">正在载入</span>'
  },
  {
    name: 'link the licence of the code',
    find: '<dd>MITNC-1.0</dd>',
    replace: '<dd><a href="licenses/Darkbox.txt" target="_blank" rel="noopener">MITNC-1.0</a></dd>'
  },
  {
    // Only these two fonts are served from here.
    name: 'link the font licences',
    find: '<dd>Michroma、Silkscreen、',
    replace: '<dd><a href="licenses/Michroma-OFL.txt" target="_blank" rel="noopener">Michroma</a>、<a href="licenses/Silkscreen-OFL.txt" target="_blank" rel="noopener">Silkscreen</a>、'
  },
  {
    name: 'shell scripts',
    find: '<script src="engine.js"></script>',
    replace: ['engine', 'notice', 'library', 'images', 'finder', 'share', 'install'].map(name => `<script src="${name}.js"></script>`).join('\n')
  },
  {
    name: 'bridge',
    find: 'self.__E=E;self.__app=',
    replace: `${read('bridge.js')}${read('english.js')}self.__E=E;self.__app=`
  },
  // Its refresh would otherwise interrupt opening the library.
  {
    name: 'wait for the film stock list',
    find: "fetch('luts/luts.json').then(",
    replace: "await fetch('luts/luts.json').then("
  },
  {
    name: 'open the library instead of the sample roll',
    find: "newRoll('neg',{name:'示例卷',stock:'gold'});",
    through: "if(!keep){msg('');setMode('digital')}}",
    replace: 'await Darkbox.open(bridge)}'
  },
  {
    name: 'draw only prepared frames',
    find: 'function draw(){const x=f();if(!x||',
    replace: 'function draw(){const x=f();if(!x||!Darkbox.isReady(x)||'
  },
  {
    name: 'draw the stages of prepared frames only',
    find: 'function stages(){const x=f();if(!x||',
    replace: 'function stages(){const x=f();if(!x||!Darkbox.isReady(x)||'
  },
  {
    name: 'paint thumbnails when prepared',
    find: 'function thumb(i){const x=F[i];if(!x||',
    replace: 'function thumb(i){const x=F[i];if(!x||!Darkbox.canPaintThumbnail(x)||'
  },
  {
    name: 'prepare a frame before selecting it',
    find: 'function sel(i){if(i<0||i>=F.length)return;',
    replace: 'function sel(i){if(i<0||i>=F.length)return;{const x=F[i];if(!Darkbox.canSelect(x,()=>{sel(F.indexOf(x));if(big.open)bigShow()}))return}'
  },
  {
    name: 'export photos at full size',
    find: "const saveJpg=async()=>{if(!f()||busy)return;stop();lock(true);try{const ok=await save(nm(f())+'.jpg',await jpg());",
    replace: "const atFullSize=async make=>{const release=await Darkbox.useFullSize(f());try{return await make()}finally{release()}};\nconst saveJpg=async()=>{if(!f()||busy)return;stop();lock(true);try{const data=await atFullSize(jpg).catch(e=>{console.error(e)});if(!data){done('原图读不出来');return}const ok=await save(nm(f())+'.jpg',data);"
  },
  {
    name: 'export videos at full size',
    find: 'const b=await video();if(cancelled)',
    replace: "const b=await atFullSize(video).catch(e=>{console.error(e)});if(cancelled)"
  },
  // The large view shows the preview at once and swaps in the full picture when it is ready,
  // unless another frame has been opened by then. It closes on a frame that can't be read, which
  // shows the message about it.
  {
    name: 'draw the large view',
    find: 'async function bigShow(){',
    through: 'bigi.src=burl;bz=1;bx=by=0;bset(false)}',
    replace: `async function bigDraw(x,q){
  const bo=bord(),[w,h]=E.outSize(x,bo,2400);E.setOrig(0);E.draw(x,1,w,h,false,bo);
  const bl=await new Promise(r=>cv.toBlob(r,'image/jpeg',.92));draw();if(q!==bseq||!bl)return;
  if(burl)URL.revokeObjectURL(burl);burl=URL.createObjectURL(bl);bigi.src=burl}
async function bigShow(){const x=f(),q=++bseq,wanted=()=>q===bseq;
  if(!x||!Darkbox.isReady(x)){bigClose();return}
  bz=1;bx=by=0;await bigDraw(x,q);if(!wanted())return;bset(false);
  await new Promise(r=>setTimeout(r,250));
  const release=await Darkbox.useFullSize(x,wanted).catch(console.error);if(!release)return;
  try{if(wanted())await bigDraw(x,q)}finally{release()}}`
  },
  {
    name: 'prepare the frame before showing it large',
    find: 'big.showModal();await bigShow()}',
    replace: 'big.showModal();if(Darkbox.isReady(f()))bigShow();else sel(cur)}'
  },
  {
    name: 'wait for a frame that is not prepared yet in the large view',
    find: 'sel(j);bigShow();return true}',
    replace: 'sel(j);if(cur===j)bigShow();else{bx=by=0;bset(true)}return true}'
  },
  {
    name: 'read stored shots',
    find: 'async function cropTo(blob,fmt){',
    replace: 'async function cropTo(blob,fmt){blob=await Darkbox.read(blob);'
  },
  // Encoding a shot takes a moment. Upstream then adds it to whichever roll is open by that time,
  // or drops it if developing has begun, and reads the exposure wheel only then. Remember both,
  // and let developing wait.
  {
    name: 'add a shot to the roll it was taken on',
    find: 'function takeShot(b){const r=roll();',
    replace: 'let encoding=Promise.resolve();\nfunction takeShot(b,r=roll(),ec=r?.ec||0){'
  },
  {
    name: 'keep the exposure compensation the shot was taken with',
    find: 'b.ec=r.ec||0;',
    replace: 'b.ec=ec;'
  },
  {
    name: 'leave the screen alone when another roll is open by then',
    find: 'r.shots.push(b);const fd=',
    replace: 'r.shots.push(b);if(roll()!==r){rollMenu();if(!roll())ui();return}const fd='
  },
  {
    name: 'encode a shot',
    find: "c.toBlob(takeShot,'image/jpeg',.95)}",
    replace: `const r=roll(),ec=r.ec||0;loads++;
  const shot=new Promise(resolve=>c.toBlob(resolve,'image/jpeg',.95)).then(b=>{loads--;c.width=c.height=0;if(b)takeShot(b,r,ec);else Darkbox.showNotice('刚才那张没有拍上，请再拍一次','dismiss')}).catch(console.error);
  encoding=Promise.all([encoding,shot])}`
  },
  {
    name: 'develop once every shot is encoded',
    find: 'async function develop(){const r=roll();',
    replace: `async function develop(){const r=roll();
  let seen;do await(seen=encoding);while(seen!==encoding);   // more shots may be taken meanwhile
  if(roll()!==r)return;`
  },
  // The finder shows exactly what a shot keeps, so only the camera picture limits the frame.
  {
    name: 'limit the frame by the camera picture only',
    find: "const fd=$('finder'),Av=!camOff",
    through: 'return{fw:Math.round(fw),fh:Math.round(fh),kx:fw/vw,ky:fh/vh,',
    replace: 'const s=Math.min(1,w/fw,h/fh);return{fw:Math.round(fw*s),fh:Math.round(fh*s),kx:1,ky:1,'
  },
  {
    name: 'draw the finder',
    find: "await $('vf').play().catch(()=>{})}",
    replace: "await $('vf').play().catch(()=>{});Darkbox.runFinder($('vf'),(w,h)=>roll()&&frameOf(roll(),w,h))}"
  },
  {
    name: 'try the camera again for each new roll',
    find: 'await camStart();   //',
    replace: 'camOff=false;await camStart();   //'
  },
  // An export draws on the visible canvas, so nothing else may change the picture meanwhile.
  {
    name: 'lock the page while exporting',
    find: 'const lock=b=>{busy=b;',
    replace: "const lock=b=>{busy=b;for(const part of document.querySelectorAll('.band,.strip,.table,.tabs,.pane:not(.pane-export)'))part.inert=b;"
  },
  {
    name: 'add no files while exporting',
    find: 'async function addFiles(fs,mode){',
    replace: 'async function addFiles(fs,mode){if(busy)return;'
  },
  // Shots from the live camera already have the right shape. Encoding them again would cost
  // time, quality and storage.
  {
    name: 'develop shots as they are when they need no cropping',
    find: 'const s=Math.min(1,4096/Math.max(cw,ch)),c=document',
    replace: 'const s=Math.min(1,4096/Math.max(cw,ch));if(s===1&&w-cw<2&&h-ch<2){im.close();return blob}const c=document'
  },
  {
    name: 'free the cropping canvas',
    find: "im.close?.();return new Promise(r=>c.toBlob(r,'image/jpeg',.95))}",
    replace: "im.close?.();return new Promise(r=>c.toBlob(r,'image/jpeg',.95)).finally(()=>{c.width=c.height=0})}"
  },
  {
    name: 'read a stored picture when swapping',
    find: 'async function setRef(x,blob){',
    replace: 'async function setRef(x,blob){blob=await Darkbox.read(blob);'
  },
  // Upstream forgets the negative if a swap fails half-way. Go back to how it was instead.
  {
    name: 'remember the frame before swapping',
    find: 'const im=await E.load(nb);dropUrl(x);E.free(x);',
    replace: 'const im=await E.load(nb);before={...x,_b:null};dropUrl(x);x.ref.url=null;E.free(x);'
  },
  {
    name: 'declare the frame before swapping',
    find: 'const nb=x.ref.blob,pb=x.blob;',
    replace: 'const nb=x.ref.blob,pb=x.blob;let before=null;'
  },
  {
    name: 'undo a failed swap',
    find: "catch(_){msg('对调失败','warn')}",
    replace: "catch(e){console.error(e);if(before){Object.assign(x,before);solve();sel(cur)}msg('对调失败','warn')}"
  },
  {
    name: 'prepare the next frame after removing one',
    find: 'openLast();return}}all()};',
    replace: "openLast();return}}solve();F.forEach((_,i)=>thumb(i));if(cur<0){ui();draw()}else sel(cur)};"
  },
  // The viewing table shows frames of every roll, so most of them are not prepared, and preparing
  // them may drop the texture of the frame behind the table.
  {
    name: 'prepare a frame for the viewing table',
    find: 'async function tablePic(x,W){',
    replace: 'async function tablePic(x,W){await Darkbox.prepare(x);'
  },
  {
    // sel() alone would wait for a frame only while its own roll is open.
    name: 'prepare a frame before opening it from the viewing table',
    find: 'if(tbBack)tbBack.moved=true;sel(i);bigOpen()}',
    replace: 'Darkbox.prepareToSelect(it.x).then(()=>{if(!tbBack||big.open)return;tbBack.moved=true;sel(F.indexOf(it.x));bigOpen()}).catch(console.error)}'
  },
  {
    name: 'prepare the open frame again after the viewing table',
    find: 'openRoll(b.roll);else draw();shWin()}',
    replace: 'openRoll(b.roll);else sel(cur);shWin()}'
  },
  // Upstream drops shots that fail to develop. Keep them undeveloped: in the same roll if
  // nothing came out, otherwise in a roll of their own next to the developed one.
  {
    name: 'collect shots that fail to develop',
    find: 'loads++;rollMenu();shootUi();const ids=[];let n=0;',
    replace: 'loads++;rollMenu();shootUi();const ids=[],failed=[];let n=0;'
  },
  {
    name: 'keep shots that fail to develop',
    find: 'await simLoad(x);ids.push(push(x))}catch(_){}}',
    replace: 'await simLoad(x);await Darkbox.store(b);ids.push(push(x))}catch(e){console.error(e);failed.push(s)}}'
  },
  {
    name: 'finish developing',
    find: "r.shots=[];delete r.tbs;r.state='done';loads--;$('shmsg').textContent='';if(!ids.length){",
    through: 'return}',
    replace: `if(ids.length&&failed.length)rolls.push({...r,id:++rid,state:'shooting',shots:failed,tbs:failed.map(s=>r.tbs?.[r.shots.indexOf(s)])});
  if(ids.length){r.shots=[];delete r.tbs}
  r.state=ids.length?'done':'shooting';loads--;
  $('shmsg').textContent='';if(failed.length)Darkbox.showNotice(failed.length+' 张没有冲出来，留在待冲扫的卷里','dismiss');
  if(!ids.length){openRoll(r);return}`
  },
  // Changes from artifact 1798773984-70bd that Mingyu asked for. Its new roll key is still to be
  // approved, so the version is not synced as a whole yet; the sync makes this block obsolete.
  {
    // Closing on pointerup would let the click of the same tap press the table's buttons.
    name: 'a tap on a picture opened from the viewing table goes back to it',
    find: "if(e.type==='pointerup')bzoom(bz>1?1:2.5,e.clientX,e.clientY,true);return}",
    replace: "if(e.type==='pointerup'){if(tb.open&&bz<=1)big.addEventListener('click',bigClose,{once:true});else bzoom(bz>1?1:2.5,e.clientX,e.clientY,true)}return}"
  },
  {
    name: 'imported photos belong to a roll of one film',
    find: "let n=0;if(newImp){newImp=false;newRoll('sim')}loads++;",
    replace: `let n=0,R=roll();if(newImp||!R||!(R.ph||R.kind==='sim')){newImp=false;const m=FM(baseOf(SIM.film))||LM.films[0];prune();R=newRoll('shoot',{film:SIM.film,paper:paperFor(SIM.film)||SIM.paper,fmt:fmtFor(m.id),cap:fmtFor(m.id)==='135'?36:12,name:FM(SIM.film).label,ph:true})}const lk=R.ph?{film:R.film,paper:R.paper}:{film:SIM.film,paper:SIM.paper};loads++;`
  },
  {
    name: 'imported photos get the film of their roll',
    find: "roll:rollFor('sim').id,base:null,gray:null,sim:{film:SIM.film,paper:SIM.paper,ev:EV0}};",
    replace: 'roll:R.id,base:null,gray:null,sim:{...lk,ev:EV0}};'
  },
  {
    name: 'photos can be added to an imported roll',
    find: "r&&r.imp?body.dataset.imp='1'",
    replace: "r&&(r.imp||r.ph)?body.dataset.imp='1'"
  },
  {
    name: 'no mark in the header',
    find: '<h1 class="wordmark" aria-label="暗盒">',
    through: '</h1>',
    replace: '<h1 class="wordmark" aria-label="暗盒"></h1>'
  },
  {
    name: 'the heading takes no room in the header',
    find: '.band .wordmark { display: flex; align-items: center; margin: 0; }',
    replace: '.band .wordmark { width: 0; height: 34px; margin: 0; overflow: hidden; font-size: 0; }'
  },
  {
    name: 'no second key to the viewing table on the camera',
    find: "/* Header mark: printed in the board's ink like the rest of the box */",
    replace: '#shtb { display: none !important; }\n.cam-r .btn { min-width: 84px; }'
  },
  {
    name: 'viewing table icon',
    find: 'id="tbb" aria-label="观片台" aria-haspopup="dialog"><svg',
    through: '</svg>',
    replace: 'id="tbb" aria-label="观片台" aria-haspopup="dialog"><svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 6.500h14l2.500 10.500h-19z"/><path d="M2.500 17v2.500h19V17"/><path d="M8.200 9.500h3l-.3 4.500H7.300zM13 9.500h3l.9 4.500h-3.600z" stroke-width="1.500"/></svg>'
  },
  {
    name: 'longer lamp slider',
    find: '.tb-bar .tb-sl { flex: none; width: 92px;',
    replace: '.tb-bar .tb-sl { flex: none; width: clamp(92px, 100vw - 290px, 180px);'
  }
];

export function applyPatches(html) {
  for (const { name, find, through, replace } of patches) {
    const count = html.split(find).length - 1;
    if (count !== 1) throw new Error(`Patch "${name}": expected 1 match, found ${count}\n  ${find}`);
    const start = html.indexOf(find);
    let end = start + find.length;
    if (through) {
      const tail = html.indexOf(through, end);
      if (tail < 0) throw new Error(`Patch "${name}": end not found\n  ${through}`);
      end = tail + through.length;
    }
    html = html.slice(0, start) + replace + html.slice(end);
  }
  return html;
}
