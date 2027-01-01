// Negative engine: density-domain inversion plus developing simulation. Analysis runs on the CPU (small image), rendering in WebGL.
function NegEngine(cv){
const gl=cv.getContext('webgl',{preserveDrawingBuffer:true,antialias:false});if(!gl)return{ok:false};
const P=2.18;                       // Approximate exponent of the highlight shoulder in camera JPGs
const GOLD=[2.42,1,.51];            // Gold 200: density slopes relative to green, fitted over the whole five-frame sample roll
const HP=gl.getShaderPrecisionFormat(gl.FRAGMENT_SHADER,gl.HIGH_FLOAT).precision>0?'highp':'mediump';
const VS='attribute vec2 a;varying vec2 q;void main(){q=a*.5+.5;q.y=1.-q.y;gl_Position=vec4(a,0.,1.);}';
// Linear light of a photo. Highlights are clipped in it; guess that they were up to LMAX times brighter
const LIGHT=`const float LMAX=16.;
vec3 sdec(vec3 v){return mix(v/12.92,pow((v+.055)/1.055,vec3(2.4)),step(.04045,v));}
float clipped(vec3 c){return smoothstep(.94,1.,max(c.r,max(c.g,c.b)))*smoothstep(.45,.7,dot(c,vec3(.3,.55,.15)));}   // A saturated colour clips one channel without being a light
vec3 light(vec3 c,float guess){return sdec(c)*(1.+(LMAX-1.)*guess*clipped(c));}
`;
const FS=`precision ${HP} float;varying vec2 q;uniform sampler2D tx,bt,rt,lp,ln,ht,gt;uniform mat3 m,pm;uniform vec3 d0,s,o,bc;uniform vec4 lv,cr,win,rc;uniform vec2 sc,wp,gs;uniform float t,fl,bd,sw,iw,ur,ib,fm,rv,ex,ls,og,ha;
${LIGHT}vec3 dens(vec3 c){vec3 y=pow(c,vec3(2.2));vec3 x=1.-pow(1.-min(y,vec3(.9985)),vec3(${(1/P).toFixed(5)}));return -log(max(x,vec3(2e-4)))/2.302585;}
// Film simulation (LUTs baked with spektrafilm): senc is the sRGB encoding; lut samples an N*N x N strip texture, interpolating by hand along blue
vec3 senc(vec3 v){return mix(v*12.92,1.055*pow(v,vec3(1./2.4))-.055,step(.0031308,v));}
vec3 lut(sampler2D k,vec3 v){v=clamp(v,0.,1.);float b=v.b*(ls-1.),b0=floor(b),b1=min(b0+1.,ls-1.);vec2 p=vec2((.5+v.r*(ls-1.))/(ls*ls),(.5+v.g*(ls-1.))/ls);
return mix(texture2D(k,p+vec2(b0/ls,0.)).rgb,texture2D(k,p+vec2(b1/ls,0.)).rgb,b-b0);}
float h(vec2 p){return fract(sin(dot(p,vec2(12.9898,78.233)))*43758.5453);}
float vn(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h(i),h(i+vec2(1.,0.)),f.x),mix(h(i+vec2(0.,1.)),h(i+vec2(1.,1.)),f.x),f.y);}
float r(float a,float b){return smoothstep(a,b,t);}
void main(){vec2 p=(m*vec3(q,1.)).xy;vec2 w=(p-win.xy)/(win.zw-win.xy);vec2 dp=(abs(w-.5)-.5)*wp;float rd=min(wp.x,wp.y)*.008;float sd=length(max(dp+rd,0.))+min(max(dp.x,dp.y)+rd,0.)-rd;float im=mix(1.,clamp(.5-sd/max(1.,rd*.35),0.,1.),bd);   // p: strip coordinates; im: whether inside the picture window
vec2 wi=clamp(w,0.,1.);if(sw>.5)wi=vec2(wi.y,1.-wi.x);vec2 wr=rc.xy+wi*(rc.zw-rc.xy);vec2 uv=cr.xy+(pm*vec3(wr,1.)).xy*(cr.zw-cr.xy);vec3 c=texture2D(tx,uv).rgb;vec3 d=dens(c)-d0;vec3 L=d*s+o;
float Y=dot(L,vec3(.3,.55,.15));
float sh=clamp((d.r-.02)/.2,0.,1.);                    // Where the red channel clips there is no trustworthy colour, so pull saturation down
L=vec3(Y)+(L-vec3(Y))*sc.x*(.15+.85*sh);
vec3 v=clamp((L-lv.x)/(lv.y-lv.x),0.,1.2);v=pow(v+1e-5,vec3(lv.z))*lv.w;
v=v/(1.+max(v-.85,0.)*.5);vec3 z=2.*clamp(v,0.,1.)-1.;v+=sc.y*(v-.5)*(1.-z*z);
vec3 pos=clamp(.015+.975*v,0.,1.);if(ur>.5)pos=texture2D(rt,wr).rgb;   // Reference print matched: the end point is the user's image
if(fl>.5)pos*=smoothstep(.12,.3,c.r);   // When showing the whole capture, the film holder's black surround stays black
vec3 src=c;float nf=0.;
if(fm>.5){vec3 h=texture2D(ht,uv).rgb;h=max(h*h*LMAX-light(c,1.),0.)*vec3(1.,.25,0.)*ha;   // Halation: light scattered back from the film base, mostly into the red layer. Only what exceeds the light already here, so even areas keep their colour
vec3 e=(sdec(c)+h)*ex,sl=smoothstep(-3.,3.,log2(max(e,1e-5)*16.));   // Grain is uneven exposure. Little light only develops the coarse grains of a colour's fast layer; more light brings in its slow layer, whose fine grains fill the gaps. Middle grey, .18/2.88 (the gain in luts.json), is halfway
vec3 fast=(texture2D(gt,uv*gs*.75,-.5).rgb-.5)*.4,slow=(texture2D(gt,uv*gs*1.5+.5,-.5).rgb-.5)*.22;   // A third coarser and a third finer than the film's grain size; the offset keeps the two apart in the corner. Strengths are set against the rms granularity film makers publish where they do, 4 to 5 for negatives and 8 to 11 for slides; at middle grey these give about 4 to 10 and 7 to 9
e=senc(min(e*exp(mix(fast,slow,sl)),1.));
pos=lut(lp,e);c=mix(lut(ln,e),pos,rv);nf=dot(e,vec3(.3,.55,.15));}   // Digital photo: both the final and the virtual negative come from LUTs; reversal film has no negative

float n=mix(clamp((Y-lv.x)/(lv.y-lv.x),0.,1.),nf,fm);float g=h(floor(gl_FragCoord.xy/1.5))-.5;
vec3 B=texture2D(bt,p).rgb*bd;float hole=B.g*(1.-im);          // Film edge: R = edge print (exposed), G = sprocket holes
c=mix(bc*exp(-B.r*vec3(1.5,1.9,2.3)),c,im);pos=mix(mix(vec3(.02,.018,.016)+g*.012,vec3(.99,.8,.16),B.r),pos,im);n=mix(B.r,n,im);c=mix(c,pos,rv*(1.-im));
float dev=smoothstep(.10,.36,t+.04-.08*vn(q*vec2(3.,2.2)+7.)),fx=r(.36,.5),mk=r(.52,.61),iv=clamp((t-.62)/.31,0.,1.);
vec3 film=vec3(.80,.70,.66)*exp(-n*dev*vec3(2.3,2.6,2.9)*1.1)+g*.05*(1.-fx);
vec3 x=mix(film,c,smoothstep(0.,1.,clamp(fx*1.6-.6*n,0.,1.)));
x=mix(x,mix((1.-pos)*(fl>.5?smoothstep(.12,.3,c.r):1.),pos,rv),mk);
x=mix(x,vec3(.97,.95,.91),hole);pos=mix(pos,vec3(.97,.95,.91),hole);float rim=B.b*(1.-im);x=mix(x,x*.55,rim*.8);pos=mix(pos,vec3(.4,.23,.1),rim*.75);                  // Sprocket holes are open: the light table's soft white shows through them, in the negative and in the final picture alike
float lp=dot(pos,vec3(.3,.55,.15));                              // Inversion no longer has a wipe line; the whole frame changes together
vec3 xp=mix(mix(x,vec3(.84,.82,.78),.7*smoothstep(0.,.4,iv)),pos,smoothstep(0.,1.,clamp((iv-.12)/.88*1.75-.75*sqrt(lp),0.,1.)));   // Print: expose to paper white first, shadows develop first
x=mix(xp,mix(x,pos,smoothstep(0.,1.,iv)),max(iw,rv));                    // Dissolve: the negative melts straight into the positive
x=mix(x,pos,ib);x=mix(x,mix(pos,src,im),og);                                             // Video opening: fade from the final into the latent image
gl_FragColor=vec4(x+(h(gl_FragCoord.xy)-.5)/255.,1.);}`;
const sh=(k,src)=>{const x=gl.createShader(k);gl.shaderSource(x,src);gl.compileShader(x);if(!gl.getShaderParameter(x,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(x));return x};
// Every program reads its corners from attribute 0
const prog=fs=>{const p=gl.createProgram();gl.attachShader(p,sh(gl.VERTEX_SHADER,VS));gl.attachShader(p,sh(gl.FRAGMENT_SHADER,fs));gl.bindAttribLocation(p,0,'a');gl.linkProgram(p);return p};
const pr=prog(FS);gl.useProgram(pr);
gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer());gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,3,-1,-1,3]),gl.STATIC_DRAW);gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,2,gl.FLOAT,false,0,0);
const U={};for(const k of['m','d0','s','o','lv','sc','t','fl','bc','cr','win','wp','bd','sw','iw','pm','ur','ib','rc','fm','rv','ex','ls','og','ha','gs'])U[k]=gl.getUniformLocation(pr,k);
gl.uniform1i(gl.getUniformLocation(pr,'tx'),0);gl.uniform1i(gl.getUniformLocation(pr,'bt'),1);gl.uniform1i(gl.getUniformLocation(pr,'rt'),2);gl.uniform1i(gl.getUniformLocation(pr,'lp'),3);gl.uniform1i(gl.getUniformLocation(pr,'ln'),4);gl.uniform1i(gl.getUniformLocation(pr,'ht'),5);gl.uniform1i(gl.getUniformLocation(pr,'gt'),6);
const TP=t=>{for(const[a,b]of[[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR],[gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE]])gl.texParameteri(gl.TEXTURE_2D,a,b);return t};
const blank=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,blank);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGB,1,1,0,gl.RGB,gl.UNSIGNED_BYTE,new Uint8Array(3));TP();let fv=0,inv=0,orig=0;
// Grain and halation are sized on the film, in micrometres, so they look the same at every output size.
// Grain tile: smoothed noise, one channel per dye layer, partly shared between them. Mipmaps average it like a coarser scan would
const GN=512,grain=gl.createTexture();{let a=1;const rnd=()=>{a=a+0x6D2B79F5|0;let t=Math.imul(a^a>>>15,1|a);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296-.5};
  const layer=()=>{const v=Float64Array.from({length:GN*GN},rnd),at=(x,y)=>v[(y&GN-1)*GN+(x&GN-1)];return v.map((_,i)=>{const x=i%GN,y=i/GN|0;return(4*at(x,y)+2*(at(x-1,y)+at(x+1,y)+at(x,y-1)+at(x,y+1))+at(x-1,y-1)+at(x+1,y-1)+at(x-1,y+1)+at(x+1,y+1))/16})};
  const all=layer(),px=new Uint8Array(GN*GN*4).fill(255);for(let k=0;k<3;k++)layer().forEach((v,i)=>{px[4*i+k]=Math.max(0,Math.min(255,Math.round(127.5+390*(.8*all[i]+.6*v))))});
  gl.bindTexture(gl.TEXTURE_2D,grain);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,GN,GN,0,gl.RGBA,gl.UNSIGNED_BYTE,px);gl.generateMipmap(gl.TEXTURE_2D);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)}
// Halation: the photo's light at HN pixels, blurred across and then down. Stored as a square root to keep the faint part smooth
const HN=512,HR=180,HFS=`precision ${HP} float;varying vec2 q;uniform sampler2D tx;uniform vec2 d;uniform float sg;
${LIGHT}void main(){vec2 p=vec2(q.x,1.-q.y);vec3 s=vec3(0.);float n=0.;   // q runs down the screen, a texture row runs up
if(sg>0.)for(float i=-7.;i<7.5;i++){float w=exp(-i*i/(2.*sg*sg));vec3 c=texture2D(tx,p+i*d).rgb;s+=w*c*c;n+=w;}
else{float dark=0.;for(float y=-2.;y<2.5;y++)for(float x=-2.;x<2.5;x++)dark+=1.-clipped(texture2D(tx,p+vec2(x,y)*.1).rgb);dark/=25.;   // Lamps are small and far brighter than white; a wide bright area is only sky or paper
for(float y=-1.5;y<2.;y++)for(float x=-1.5;x<2.;x++){s+=light(texture2D(tx,p+vec2(x,y)*.25*d).rgb,dark*dark*dark*dark)/LMAX;n++;}}
gl_FragColor=vec4(sqrt(s/n),1.);}`;
const hp=prog(HFS),HU={d:gl.getUniformLocation(hp,'d'),sg:gl.getUniformLocation(hp,'sg')},halo=[0,1].map(()=>({tex:gl.createTexture(),fb:gl.createFramebuffer(),w:0,h:0}));
const filmMm=x=>Math.max(x.W/x.H,x.H/x.W)<1.05?56:24;   // Short side of the picture on film: square is 6x6 on 120, anything else is taken as 135, also a 4:3 phone photo
let lit=null;function halation(x){if(lit===x.tex)return halo[0].tex;lit=x.tex;   // Depends on the photo alone, so it is kept until another one is drawn
  const k=HN/Math.max(x.W,x.H),w=Math.round(x.W*k),h=Math.round(x.H*k),sg=HR/1e3/filmMm(x)*Math.min(w,h);
  const pass=(src,to,dx,dy,sg)=>{gl.bindTexture(gl.TEXTURE_2D,to.tex);if(to.w!==w||to.h!==h){gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,w,h,0,gl.RGBA,gl.UNSIGNED_BYTE,null);TP();to.w=w;to.h=h}
    gl.bindFramebuffer(gl.FRAMEBUFFER,to.fb);gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,to.tex,0);
    gl.bindTexture(gl.TEXTURE_2D,src);gl.uniform2f(HU.d,dx,dy);gl.uniform1f(HU.sg,sg);gl.drawArrays(gl.TRIANGLES,0,3)};
  const[a,b]=halo;gl.useProgram(hp);gl.activeTexture(gl.TEXTURE0);gl.viewport(0,0,w,h);
  pass(x.tex,a,1/w,1/h,0);pass(a.tex,b,1/w,0,sg);pass(b.tex,a,0,1/h,sg);
  gl.bindFramebuffer(gl.FRAMEBUFFER,null);gl.useProgram(pr);return a.tex}
const pct=(a,p)=>{const b=Float32Array.from(a).sort();return b[Math.min(b.length-1,Math.max(0,Math.round(p*(b.length-1))))]};
const LUT=new Float32Array(256);for(let i=0;i<256;i++){const y=Math.min(Math.pow(i/255,2.2),.9985);LUT[i]=-Math.log10(Math.max(1-Math.pow(1-y,1/P),2e-4))}
const den=v=>{const i=Math.max(0,Math.min(255,v)),a=Math.floor(i),b=Math.min(255,a+1);return LUT[a]+(LUT[b]-LUT[a])*(i-a)};
// Strip the ICC segment from the JPG: we want raw channel values, not a browser conversion to sRGB that would clip the orange
async function strip(blob){const b=new Uint8Array(await blob.arrayBuffer());if(b[0]!==255||b[1]!==216)return blob;const out=[b.subarray(0,2)];let i=2;
  while(i+4<b.length&&b[i]===255&&b[i+1]!==218){const n=2+(b[i+2]<<8|b[i+3]);if(!(b[i+1]===226&&b[i+4]===73&&b[i+5]===67&&b[i+6]===67))out.push(b.subarray(i,i+n));i+=n}
  out.push(b.subarray(i));return new Blob(out,{type:'image/jpeg'})}
async function load(blob){const url=URL.createObjectURL(await strip(blob));const im=new Image();im.src=url;try{await im.decode()}finally{setTimeout(()=>URL.revokeObjectURL(url),1e3)}
  const mx=Math.min(4096,gl.getParameter(gl.MAX_TEXTURE_SIZE)),k=Math.min(1,mx/Math.max(im.naturalWidth,im.naturalHeight)),W=Math.round(im.naturalWidth*k),H=Math.round(im.naturalHeight*k);
  const c=document.createElement('canvas');c.width=W;c.height=H;c.getContext('2d').drawImage(im,0,0,W,H);
  const tex=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,tex);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGB,gl.RGB,gl.UNSIGNED_BYTE,c);for(const[a,b]of[[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR],[gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE]])gl.texParameteri(gl.TEXTURE_2D,a,b);
  // Small image: find the frame and gather statistics
  const small=(sx,sy,sw,sh,w,h)=>{const a=document.createElement('canvas');a.width=w;a.height=h;const g=a.getContext('2d',{willReadFrequently:true});g.imageSmoothingQuality='high';g.drawImage(c,sx,sy,sw,sh,0,0,w,h);return g.getImageData(0,0,w,h).data};
  const w=600,h=Math.max(8,Math.round(600*H/W)),p=small(0,0,W,H,w,h),mxv=(x,y)=>Math.max(p[4*(y*w+x)],p[4*(y*w+x)+1],p[4*(y*w+x)+2]);
  const span=(n,m,at)=>{let a=-1,b=-1;for(let i=0;i<n;i++){const l=[];for(let j=m>>2;j<3*m/4;j+=2)l.push(at(i,j));if(pct(l,.75)>120){if(a<0)a=i;b=i}}return a<0||b-a<n*.2?[0,n]:[a,b+1]};
  const[y0,y1]=span(h,w,(i,j)=>mxv(j,i)),[x0,x1]=span(w,h,(i,j)=>mxv(i,j)),has=x1-x0<w*.985||y1-y0<h*.985,I=has?.013*(x1-x0)/w:0,J=has?.013*(x1-x0)/h:0;
  const crop=[x0/w+I,y0/h+J,x1/w-I,y1/h-J],cw=(crop[2]-crop[0])*W,ch=(crop[3]-crop[1])*H,q=small(crop[0]*W,crop[1]*H,cw,ch,cw>=ch?360:240,cw>=ch?240:360);
  const N=q.length/4,D=[0,1,2].map(()=>new Float32Array(N));let om=0,rc=0;for(let i=0;i<N;i++){for(let k=0;k<3;k++)D[k][i]=LUT[q[4*i+k]];om+=q[4*i]-q[4*i+2];if(q[4*i]>=250)rc++}
  const d0=D.map(a=>pct(a,.003));for(let k=0;k<3;k++)for(let i=0;i<N;i++)D[k][i]-=d0[k];
  const orange=om/N>25;
  // Is it a negative: it has an orange mask, or its surround is brighter than the picture (a negative's base is the thinnest and brightest; a positive's border is black). Only used to tell negatives from prints when several files are dropped at once
  const rg=[],ig=[];for(let y=0;y<h;y+=2)for(let x=0;x<w;x+=2){const i=4*(y*w+x),l=.3*p[i]+.55*p[i+1]+.15*p[i+2];(Math.min(x,w-1-x)/w<.03||Math.min(y,h-1-y)/h<.03?rg:ig).push(l)}
  const ring=pct(rg,.5)-pct(ig,.5),r5=new Float32Array(N);for(let i=0;i<N;i++)r5[i]=q[4*i];const negScore=(orange&&pct(r5,.05)>110?2:0)+(ring>25?1:0);
  return{tex,c,W,H,crop,d0,ring,negScore,bc:d0.map(d=>Math.pow(1-Math.pow(1-Math.min(1,Math.pow(10,-d)),P),1/2.2)),stat:{D,N,w:cw>=ch?360:240,h:cw>=ch?240:360},warn:!orange?'不像彩色负片，结果可能不对':rc/N>.12?'红通道过曝 '+Math.round(rc/N*100)+'%':''}}
// Digital photo (for film simulation): keep the ICC profile so the browser converts to sRGB; no holder detection, the whole image is picture
async function loadPhoto(blob){const url=URL.createObjectURL(blob);const im=new Image();im.src=url;try{await im.decode()}finally{setTimeout(()=>URL.revokeObjectURL(url),1e3)}
  const mx=Math.min(4096,gl.getParameter(gl.MAX_TEXTURE_SIZE)),k=Math.min(1,mx/Math.max(im.naturalWidth,im.naturalHeight)),W=Math.round(im.naturalWidth*k),H=Math.round(im.naturalHeight*k);
  const c=document.createElement('canvas');c.width=W;c.height=H;c.getContext('2d').drawImage(im,0,0,W,H);const tex=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,tex);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGB,gl.RGB,gl.UNSIGNED_BYTE,c);TP();
  return{tex,c,W,H,crop:[0,0,1,1],d0:[0,0,0],bc:[.93,.6,.42],stat:null,warn:'',sol:{s:[1,1,1],o:[0,0,0],lo:0,hi:1,g:1}}}
// LUT textures are cached by URL and shared between photos; they are not freed with a photo
const LT={};function lutTex(url){return LT[url]||(LT[url]=(async()=>{const im=new Image();im.src=url;await im.decode();const tex=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,tex);gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL,gl.NONE);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGB,gl.RGB,gl.UNSIGNED_BYTE,im);gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL,gl.BROWSER_DEFAULT_WEBGL);TP();return tex})().catch(e=>{delete LT[url];throw e}))}
// Robust fit: low-chroma pixels should fall on the neutral line. One slope for the whole roll, one offset per frame
function fit(st,fixed){const sd=a=>{let m=0,v=0;for(const x of a)m+=x;m/=a.length;for(const x of a)v+=(x-m)**2;return Math.sqrt(v/a.length)};
  let s=fixed?fixed.slice():[0,1,2].map(c=>st.reduce((t,x)=>t+sd(x.D[1])/Math.max(sd(x.D[c]),1e-3),0)/st.length);const O=st.map(()=>[0,0,0]);
  for(let it=0;it<25;it++){const A=[0,0,0],B=[0,0,0];st.forEach((x,k)=>{const o=O[k];let w=0;const S=[0,0,0],Q=[0,0,0];
    for(let i=0;i<x.N;i+=5){const r=x.D[0][i],g=x.D[1][i],b=x.D[2][i];if(r<=.12||b>=2.6)continue;const u=r*s[0]+o[0]-g,v=b*s[2]+o[2]-g,z=1/(1+(u*u+v*v)/.01)**2;w+=z;S[0]+=z*r;S[1]+=z*g;S[2]+=z*b;Q[0]+=z*r*r;Q[1]+=z*g*g;Q[2]+=z*b*b}
    if(w<1)return;for(const c of[0,2]){o[c]=(S[1]-S[c]*s[c])/w;A[c]+=Q[c]-S[c]*S[c]/w;B[c]+=Q[1]-S[1]*S[1]/w}});
    if(!fixed)for(const c of[0,2])if(A[c]>1e-6)s[c]=Math.min(4,Math.max(.25,.5*s[c]+.5*Math.sqrt(B[c]/A[c])))}
  return{s,O}}
function solve(x,pooled){if(x.sim)return;let s=x.stock==='gold'?GOLD:pooled;if(!s){const a=fit([x.stat]).s;s=a.map((v,i)=>Math.sqrt(v*GOLD[i]))}   // Single frame: shrink towards known C-41 values
  let o=fit([x.stat],s).O[0];if(x.base){const b=x.base.map((v,i)=>(den(v)-x.d0[i])*s[i]);o=o.map((v,i)=>i===1?0:v+Math.max(-.1,Math.min(.1,.5*(b[1]-b[i]-v))))}
  if(x.gray){const b=x.gray.map((v,i)=>(den(v)-x.d0[i])*s[i]);o=[b[1]-b[0],0,b[1]-b[2]]}
  const{D,N}=x.stat,Y=new Float32Array(N);for(let i=0;i<N;i++)Y[i]=.3*(D[0][i]*s[0]+o[0])+.55*D[1][i]+.15*(D[2][i]*s[2]+o[2]);
  const lo=pct(Y,.004),hi=pct(Y,.996),md=Math.min(.95,Math.max(.03,(pct(Y,.5)-lo)/(hi-lo)));x.sol={s,o,lo,hi,g:Math.min(1.3,Math.max(.62,Math.log(.41)/Math.log(md)))}}
const RF=(rot,flip)=>{let u=[1,0,0],v=[0,1,0];                    // Screen to normalised picture coordinates: u = u0*X+u1*Y+u2
  if(rot===1){u=[0,1,0];v=[-1,0,1]}else if(rot===2){u=[-1,0,1];v=[0,-1,1]}else if(rot===3){u=[0,-1,1];v=[1,0,0]}
  if(flip)for(const k of[u,v]){k[2]+=k[0];k[0]=-k[0]}return[u,v]};
const cropA=x=>(x.crop[2]-x.crop[0])*x.W/((x.crop[3]-x.crop[1])*x.H),RC=x=>x.ref&&x.ref.on?x.ref.rc:[0,0,1,1],imgA=x=>{const c=RC(x);return x.ref?x.ref.W*(c[2]-c[0])/(x.ref.H*(c[3]-c[1])):cropA(x)};   // With a reference print, "picture" means the extent of the print
function geom(x,full,b){const[u,v]=RF(x.rot,x.flip),cr=full?[0,0,1,1]:x.crop,rows=b&&!b.alongX?[[-v[0],-v[1],1-v[2]],u]:[u,v];   // When the strip runs perpendicular to the long side of the capture, rotate a further 90 degrees
  return{u,v,cr,rows,win:b?b.win:[0,0,1,1],swapped:Math.abs(rows[0][1])>.5,ap:b?b.af:full?x.W/x.H:imgA(x)}}
// Reference print: keep the ICC profile so the browser shows its own colours
async function loadRef(blob){const url=URL.createObjectURL(blob);const im=new Image();im.src=url;try{await im.decode()}finally{setTimeout(()=>URL.revokeObjectURL(url),1e3)}
  const mx=Math.min(4096,gl.getParameter(gl.MAX_TEXTURE_SIZE)),k=Math.min(1,mx/Math.max(im.naturalWidth,im.naturalHeight)),W=Math.round(im.naturalWidth*k),H=Math.round(im.naturalHeight*k);
  const c=document.createElement('canvas');c.width=W;c.height=H;c.getContext('2d').drawImage(im,0,0,W,H);const tex=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,tex);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGB,gl.RGB,gl.UNSIGNED_BYTE,c);TP();
  const w=W>=H?480:Math.max(8,Math.round(480*W/H)),h=W>=H?Math.max(8,Math.round(480*H/W)):480,sc=document.createElement('canvas');sc.width=w;sc.height=h;const sg=sc.getContext('2d');sg.drawImage(c,0,0,w,h);
  const d=sg.getImageData(0,0,w,h).data,g=new Float32Array(w*h);for(let i=0;i<w*h;i++)g[i]=.3*d[4*i]+.55*d[4*i+1]+.15*d[4*i+2];return{tex,W,H,g,w,h}}
// Align the print to the negative: try 8 orientations x scale x shift, keep the best correlation between negative density and print brightness (the denser the negative, the brighter the print)
function align(x,R){const D=x.stat.D[1],dw=x.stat.w,dh=x.stat.h,ac=cropA(x),ar=R.W/R.H;
  const sc=(rw,aA,f,tx,ty,nx,ny)=>{const fx=f,fy=f*aA/ar,bx=.5+tx-.5*fx,by=.5+ty-.5*fy;let n=0,sa=0,sb=0,saa=0,sbb=0,sab=0;
    for(let j=0;j<ny;j++){const ry=(j+.5)/ny,Y=fy*ry+by,gi=(ry*R.h|0)*R.w;for(let i=0;i<nx;i++){const rx=(i+.5)/nx,X=fx*rx+bx,cx=rw[0][0]*X+rw[0][1]*Y+rw[0][2],cy=rw[1][0]*X+rw[1][1]*Y+rw[1][2];if(cx<0||cx>=1||cy<0||cy>=1)continue;
      const a=D[(cy*dh|0)*dw+(cx*dw|0)],b=R.g[gi+(rx*R.w|0)];n++;sa+=a;sb+=b;saa+=a*a;sbb+=b*b;sab+=a*b}}
    return n<nx*ny*.5?-2:(sab-sa*sb/n)/Math.sqrt((saa-sa*sa/n)*(sbb-sb*sb/n)+1e-9)};
  let B={s:-2};for(let rot=0;rot<4;rot++)for(const flip of[false,true]){const rw=RF(rot,flip),aA=rot%2?1/ac:ac;
    for(let f=.8;f<1.26;f+=.03)for(let tx=-.1;tx<.101;tx+=.02)for(let ty=-.1;ty<.101;ty+=.02){const v=sc(rw,aA,f,tx,ty,36,24);if(v>B.s)B={s:v,rw,aA,f,tx,ty}}}
  for(const[st,nx]of[[.006,72],[.0015,120]]){const C=B;for(let f=C.f-5*st;f<C.f+5.1*st;f+=st)for(let tx=C.tx-4*st;tx<C.tx+4.1*st;tx+=st)for(let ty=C.ty-4*st;ty<C.ty+4.1*st;ty+=st){const v=sc(C.rw,C.aA,f,tx,ty,nx,nx*2/3|0);if(v>B.s)B={...C,s:v,f,tx,ty}}}
  const fx=B.f,fy=B.f*B.aA/ar,bx=.5+B.tx-.5*fx,by=.5+B.ty-.5*fy,rw=B.rw;return{score:B.s,pm:rw.map(k=>[k[0]*fx,k[1]*fy,k[0]*bx+k[1]*by+k[2]])}}
const aspect=(x,full,b)=>{const G=geom(x,full,full?null:b);return G.swapped?1/G.ap:G.ap};
// Edge texture, in millimetres. 135: film width 35, picture height 24, KS perforations 1.98 x 2.79, pitch 4.75; 120: film width 61.5, picture height 56, no perforations; thin: a thin black border only
// Texture channels: R = edge print (exposed), G = sprocket holes, B = hairline around the holes
// Trim white: if the reference print has a white band at its outer edge (light table beyond the film) directly followed by the film's black border, crop the white band and keep the border and edge print
function refCrop(R){const{g,w,h}=R,st=(n,m,at)=>k=>{let a=0,b=0;for(let i=0;i<m;i++){const v=at(k,i);if(v>=236)a++;else if(v<32)b++}return[a/m,b/m]};
  const run=(n,f)=>{let k=0;while(k<n*.12&&f(k)[0]>=.08)k++;if(!k)return 0;for(let d=0;d<4;d++)if(f(Math.min(n-1,k+d))[1]>=.5)return(k+1)/n;return 0};
  return[run(w,st(w,h,(k,i)=>g[i*w+k])),run(h,st(h,w,(k,i)=>g[k*w+i])),1-run(w,st(w,h,(k,i)=>g[i*w+w-1-k])),1-run(h,st(h,w,(k,i)=>g[(h-1-k)*w+i]))]}
function border(x,fmt,label,num,font,wd){const a0=imgA(x),r=Math.max(a0,1/a0);if(fmt==='auto')fmt=r>1.42&&r<1.58?'135':'120';
  const m=.1+.6*wd,S=fmt==='135'?{fw:35,hi:24,mx:1,k:36,c0:3.4*(1-wd)}:fmt==='120'?{fw:61.5,hi:56,mx:2,k:22,c0:2.3*(1-wd)}:{fw:24+2*m,hi:24,mx:m,k:6,c0:0};   // c0: the holder crops a little off the outer edge, so a sliver of the print is cut off
  const alongX=fmt==='thin'||(a0>=1)===!(fmt==='120'&&r>1.3&&r<1.42),sw=S.hi*(alongX?a0:1/a0)+2*S.mx,key=[fmt,label,num,font,wd.toFixed(2),sw.toFixed(2),fv].join('|');   // A 645 strip runs along the short side
  if(x._b&&x._b.key===key)return x._b;if(x._b)gl.deleteTexture(x._b.tex);
  const k=S.k,c0=S.c0,fh=S.fw-2*c0,c=document.createElement('canvas');c.width=Math.round(sw*k);c.height=Math.round(fh*k);const g=c.getContext('2d');g.fillStyle='#000';g.fillRect(0,0,c.width,c.height);
  const[wt,fam]=font==='wide'?['400','Michroma,"Arial Black",sans-serif']:['700','Silkscreen,"Courier New",monospace'];g.font=wt+' 100px '+fam;const asc=g.measureText('H').actualBoundingBoxAscent||70;
  const txt=(t,X,Y,cap,mw)=>{g.font=wt+' '+cap*k*100/asc+'px '+fam;const w=g.measureText(t).width/k;g.fillText(t,X*k,(Y-c0)*k,mw?mw*k:undefined);return mw?Math.min(w,mw):w};   // cap: cap height (mm)
  const arw=(X,Y,z)=>{g.beginPath();g.moveTo(X*k,(Y-c0-z)*k);g.lineTo((X+z*.85)*k,(Y-c0-z/2)*k);g.lineTo(X*k,(Y-c0)*k);g.fill()};
  const rr=(X,Y,W,H,R)=>{Y-=c0;g.beginPath();g.moveTo((X+R)*k,Y*k);g.arcTo((X+W)*k,Y*k,(X+W)*k,(Y+H)*k,R*k);g.arcTo((X+W)*k,(Y+H)*k,X*k,(Y+H)*k,R*k);g.arcTo(X*k,(Y+H)*k,X*k,Y*k,R*k);g.arcTo(X*k,Y*k,(X+W)*k,Y*k,R*k);g.closePath()};
  // DX edge code: 31 cells, two tracks (clock and data), one group every 19 mm for both full and half frames. The product code is a placeholder, not a real film's number
  const dx=(X,Y,n,half)=>{const cw=.38,th=.72,bits=[0,1,1,0,1,0,1, 0,0,1,0];for(let i=5;i>=0;i--)bits.push(n>>i&1);bits.push(half?1:0);const par=bits.reduce((a,b)=>a^b,0);
    const ck=i=>i<=5||(i>=7&&i<=27&&i%2===1)||i>=29,dt=i=>i<=5?i%2===1:i>=29?i!==30:i===6||i===14||i===26||i===28?0:i===27?par:i<14?bits[i-7]:bits[i-8];
    for(let i=1;i<=31;i++){if(ck(i))g.fillRect((X+(i-1)*cw)*k,(Y-c0)*k,cw*k+.6,th*k);if(dt(i))g.fillRect((X+(i-1)*cw)*k,(Y-c0+th)*k,cw*k+.6,th*k)}};
  g.fillStyle='#f00';
  if(fmt==='135'){   // Top edge (2 mm outside the perforations): frame number and film name, lettering nearly fills the band; bottom edge: frame number and DX code every 19 mm, reaching the film edge
    arw(1.3,1.74,1.05);let X=2.7;X+=txt(''+num,X,1.76,1.25)+2.4;txt(label,X,1.76,1.25,sw-X-1);
    for(const[X0,t,hf]of[[.7,''+num,0],[19.7,num+'A',1]])if(X0+17.5<sw){let X=X0;if(hf){arw(X,34.28,1);X+=1.2}txt(t,X,34.3,1.2,X0+6-X);dx(X0+6.5,33.04,num,hf)}
    for(let X=1.385;X<sw-.5;X+=4.75)for(const Y of[2.01,30.2]){rr(X,Y,1.98,2.79,.5);g.globalCompositeOperation='source-over';g.fillStyle='#0f0';g.fill();g.globalCompositeOperation='lighter';g.strokeStyle='#00f';g.lineWidth=.075*k;g.stroke()}}
  else if(fmt==='120'){   // 120 has no perforations: one edge carries the film name and a second numbering starting at 41, the other the arrowed frame number and half-frame number
    txt(label,4,2.2,1.5,sw*.45);txt(''+(40+num),sw*.72,2.2,1.5);
    arw(3.2,61.02,1.25);txt(''+num,4.8,61.05,1.5);if(sw>30){arw(sw*.56,61.0,1.1);txt(num+'A',sw*.56+1.4,61.05,1.35)}}
  const tex=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,tex);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGB,gl.RGB,gl.UNSIGNED_BYTE,c);TP();
  const rb=((S.fw-S.hi)/2-c0)/fh;return x._b={key,tex,fmt,alongX,win:[S.mx/sw,rb,1-S.mx/sw,1-rb],af:sw/fh}}
function draw(x,t,w,h,full,b,ib){gl.uniform1f(U.ib,ib||0);if(full)b=null;if(cv.width!==w)cv.width=w;if(cv.height!==h)cv.height=h;const M=x.sim&&x.sim.lp?x.sim:null,glow=M?halation(x):blank;gl.viewport(0,0,w,h);const G=geom(x,full,b),[u,v]=G.rows,S=x.sol,A=x.adj;
  const Rf=!full&&x.ref||null,pm=Rf?Rf.pm:[[1,0,0],[0,1,0]];gl.activeTexture(gl.TEXTURE2);gl.bindTexture(gl.TEXTURE_2D,Rf?Rf.tex:blank);gl.uniform1f(U.ur,Rf?1:0);gl.uniform4fv(U.rc,Rf?RC(x):[0,0,1,1]);gl.uniformMatrix3fv(U.pm,false,[pm[0][0],pm[1][0],0,pm[0][1],pm[1][1],0,pm[0][2],pm[1][2],1]);
  gl.activeTexture(gl.TEXTURE3);gl.bindTexture(gl.TEXTURE_2D,M?M.lp:blank);gl.activeTexture(gl.TEXTURE4);gl.bindTexture(gl.TEXTURE_2D,M?M.ln||M.lp:blank);
  gl.uniform1f(U.fm,M?1:0);gl.uniform1f(U.rv,M&&!M.ln?1:0);gl.uniform1f(U.ex,M?Math.pow(2,M.ev)/M.gain:1);gl.uniform1f(U.ls,M?M.n:2);gl.uniform1f(U.og,orig);
  gl.activeTexture(gl.TEXTURE5);gl.bindTexture(gl.TEXTURE_2D,glow);gl.activeTexture(gl.TEXTURE6);gl.bindTexture(gl.TEXTURE_2D,grain);
  if(M){const k=filmMm(x)*1e3/M.grain/GN/Math.min(x.W,x.H);gl.uniform2f(U.gs,x.W*k,x.H*k);gl.uniform1f(U.ha,M.halo)}
  gl.activeTexture(gl.TEXTURE1);gl.bindTexture(gl.TEXTURE_2D,b?b.tex:blank);gl.activeTexture(gl.TEXTURE0);gl.bindTexture(gl.TEXTURE_2D,x.tex);
  gl.uniformMatrix3fv(U.m,false,[u[0],v[0],0,u[1],v[1],0,u[2],v[2],1]);gl.uniform4fv(U.cr,G.cr);gl.uniform4fv(U.win,G.win);gl.uniform2f(U.wp,(G.win[2]-G.win[0])*(G.swapped?h:w),(G.win[3]-G.win[1])*(G.swapped?w:h));
  gl.uniform1f(U.iw,inv);gl.uniform1f(U.bd,b?1:0);gl.uniform1f(U.sw,b&&!b.alongX?1:0);gl.uniform3fv(U.bc,M?(M.base?M.base.map(v=>v/255):[.03,.03,.03]):x.base?x.base.map(v=>v/255):x.bc.map((v,i)=>Math.min(v,[.99,.79,.62][i])));   // Film base colour: the measured value if picked, otherwise the thinnest part of the picture, clamped to common orange
  gl.uniform3fv(U.d0,x.d0);gl.uniform3fv(U.s,S.s);const R=S.hi-S.lo,wm=(A.warm+12)/100*.16*R,tn=A.tint/100*.12*R;
  gl.uniform3f(U.o,S.o[0]+wm*.6+tn*.5,S.o[1]-tn*.5,S.o[2]-wm);gl.uniform4f(U.lv,S.lo,S.hi,S.g*Math.pow(2,-A.ev/110),1+Math.max(0,A.ev)/500);gl.uniform2f(U.sc,1.15*(1+A.sat/100),.24+A.con/100*.45);gl.uniform1f(U.t,t);gl.uniform1f(U.fl,full?1:0);gl.drawArrays(gl.TRIANGLES,0,3)}
function sample(x,X,Y,full,top){const G=geom(x,full,null),px=(G.cr[0]+(G.u[0]*X+G.u[1]*Y+G.u[2])*(G.cr[2]-G.cr[0]))*x.W,py=(G.cr[1]+(G.v[0]*X+G.v[1]*Y+G.v[2])*(G.cr[3]-G.cr[1]))*x.H,n=Math.max(5,Math.round(x.W/(top?110:250)));const d=x.c.getContext('2d').getImageData(Math.max(0,Math.min(x.W-n,px-n/2|0)),Math.max(0,Math.min(x.H-n,py-n/2|0)),n,n).data,o=[0,0,0];let a=[];for(let i=0;i<d.length;i+=4)a.push(i);if(top)a=a.sort((i,j)=>d[j+1]-d[i+1]).slice(0,Math.ceil(a.length*.15));   // The edge is narrow: take only the brightest small fraction
  for(const i of a)for(let k=0;k<3;k++)o[k]+=d[i+k];return o.map(k=>k/a.length)}
// Export size: the picture keeps the capture's original pixels; the film edge is added outside
function outSize(x,b,cap){const G=geom(x,false,b),rc=RC(x),cw=x.ref?x.ref.W*(rc[2]-rc[0]):(x.crop[2]-x.crop[0])*x.W,ch=x.ref?x.ref.H*(rc[3]-rc[1]):(x.crop[3]-x.crop[1])*x.H,pw=(b&&!b.alongX?ch:cw)/(G.win[2]-G.win[0]),ph=pw/G.ap,w=G.swapped?ph:pw,h=G.swapped?pw:ph,k=Math.min(1,cap/Math.max(w,h));return[Math.round(w*k/2)*2,Math.round(h*k/2)*2]}
return{ok:true,free:x=>{gl.deleteTexture(x.tex);if(x._b)gl.deleteTexture(x._b.tex);if(x.ref)gl.deleteTexture(x.ref.tex)},refCrop,freeRef:x=>{if(x.ref)gl.deleteTexture(x.ref.tex)},loadRef,align,refont:()=>{fv++},setInv:v=>{inv=v},setOrig:v=>{orig=v},loadPhoto,lutTex,load,fit,solve,draw,aspect,sample,border,outSize}}
