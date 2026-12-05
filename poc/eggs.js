'use strict';
// ============================================================ EASTER EGGS: sunken treasure & nautical props
// Built procedurally at reef-generation time from photo PBR textures (ambientCG CC0: weathered planks, rusted iron),
// lit from the same sun as the reef, then "sunk": silt settles on upward faces, coralline algae / turf and small corals
// encrust them, they're graded for depth like the corals, cast the same silhouette shadows and sit half-buried in sand.
// A few are alive: the bottle rocks in the surge, coins and glass catch glints, air escapes from the chest and helmet,
// and a royal gramma may have moved into the diver's helmet or the chest.
// Loaded after the main script; hooks: eggsPre / eggsPost (genBand), eggResidents (build), updateEggs, drawEggs.
const EGG_KINDS=['chest','bottle','anchor','cannon','amphora','wheel','helmet'];
const EGG_W8_NEAR={chest:3,bottle:3,anchor:2,cannon:2,amphora:2,wheel:1.5,helmet:1.5};
const EGG_W8_MID={chest:1,anchor:2,cannon:2,amphora:2,wheel:1};
const EGG_FORCE=(()=>{const v=qs.get('eggs');if(!v)return null;return v=='all'?EGG_KINDS.concat(['wreck']):v.split(',');})();
const EGG_L3=(()=>{const v=[-.35,-.85,.45],n=Math.hypot(...v);return v.map(a=>a/n);})(); // sun: above, a little left, toward camera
let ETEX={};

function eggTextures(){for(const k in ETEX)if(ETEX[k]&&ETEX[k].width)ETEX[k].width=0;
  const flat=col=>{const c=mk(64,64),x=c.getContext('2d');x.fillStyle=col;x.fillRect(0,0,64,64);return c;};
  ETEX={wood:photoTex('wood_b',512,[['screen','#4a3420',.35]])||flat('#5a4a3a'),
    woodDk:photoTex('wood_a',512,[['multiply','#b7a690',.2]])||flat('#3e3026'),
    rust:photoTex('rust_a',512,[['multiply','#7d6a5e',.45]])||flat('#6a3a20'),
    copper:photoTex('rust_a',512,[['multiply','#c89a70',.55],['screen','#40301a',.2]])||flat('#8a5a30'),
    terra:clayTex()};}
// fired clay: warm orange-brown with soft mottling and fine grit (procedural: no photo needed)
function clayTex(){const sz=256,c=mk(sz,sz),x=c.getContext('2d'),id=x.createImageData(sz,sz),d=id.data,n1=makeNoise(sz,32),n2=makeNoise(sz,8),n3=makeNoise(sz,2);
  for(let y=0;y<sz;y++)for(let X=0;X<sz;X++){const v=.78+.22*n1(X,y)+.1*(n2(X,y)-.5)+.12*(n3(X,y)-.5),i=(y*sz+X)*4;d[i]=176*v;d[i+1]=100*v;d[i+2]=62*v;d[i+3]=255;}
  x.putImageData(id,0,0);return c;}
function epat(x,tex,sc,rot=0,ox=0,oy=0,skY=0){const p=x.createPattern(tex,'repeat');
  if(p.setTransform)p.setTransform(new DOMMatrix([1,skY,0,1,ox,oy]).rotateSelf(rot*180/Math.PI).scaleSelf(sc,sc));return p;}
// shading across a cylinder lying along p0->p1: lambert with the shared sun, rim darkening, a little sheen
function cylShade(x,x0,y0,x1,y1,r,amb=.32,str=1){const dx=x1-x0,dy=y1-y0,l=Math.hypot(dx,dy)||1,nx=-dy/l,ny=dx/l,mx=(x0+x1)/2,my=(y0+y1)/2;
  const g=x.createLinearGradient(mx-nx*r,my-ny*r,mx+nx*r,my+ny*r);
  for(let i=0;i<=12;i++){const t=i/6-1,z=Math.sqrt(Math.max(0,1-t*t)),d=Math.max(0,nx*t*EGG_L3[0]+ny*t*EGG_L3[1]+z*EGG_L3[2]),lum=amb+(1-amb)*d*1.2;
    g.addColorStop(i/12,lum<1?`rgba(2,12,20,${clamp((1-lum)*str,0,.92)})`:`rgba(215,240,250,${clamp((lum-1)*1.4*str,0,.5)})`);}
  return g;}
function sphShade(x,cx,cy,r,str=1){const g=x.createRadialGradient(cx+EGG_L3[0]*r*.45,cy+EGG_L3[1]*r*.45,0,cx,cy,r);
  g.addColorStop(0,`rgba(220,242,250,${.3*str})`);g.addColorStop(.32,'rgba(220,242,250,0)');g.addColorStop(.72,`rgba(2,12,20,${.3*str})`);g.addColorStop(1,`rgba(2,12,20,${.72*str})`);return g;}
// tapered textured rod with round ends (arms, shanks, spokes, cannon barrels...)
function rodPath(x,x0,y0,x1,y1,r0,r1){const dx=x1-x0,dy=y1-y0,l=Math.hypot(dx,dy)||1,nx=-dy/l,ny=dx/l,a=Math.atan2(ny,nx);
  x.beginPath();x.moveTo(x0+nx*r0,y0+ny*r0);x.lineTo(x1+nx*r1,y1+ny*r1);x.arc(x1,y1,r1,a,a-Math.PI,true);x.lineTo(x0-nx*r0,y0-ny*r0);x.arc(x0,y0,r0,a+Math.PI,a,true);x.closePath();}
function rod(x,x0,y0,x1,y1,r0,r1,tex,ts,amb){x.save();rodPath(x,x0,y0,x1,y1,r0,r1);x.clip();
  x.fillStyle=epat(x,tex,ts,Math.atan2(y1-y0,x1-x0),x0,y0);x.fillRect(Math.min(x0,x1)-r0-r1,Math.min(y0,y1)-r0-r1,Math.abs(x1-x0)+2*(r0+r1),Math.abs(y1-y0)+2*(r0+r1));
  x.fillStyle=cylShade(x,x0,y0,x1,y1,Math.max(r0,r1),amb);x.fillRect(Math.min(x0,x1)-r0-r1,Math.min(y0,y1)-r0-r1,Math.abs(x1-x0)+2*(r0+r1),Math.abs(y1-y0)+2*(r0+r1));x.restore();}
function ball(x,cx,cy,r,tex,ts,str){x.save();x.beginPath();x.arc(cx,cy,r,0,TAU);x.clip();x.fillStyle=epat(x,tex,ts,0,cx,cy);x.fillRect(cx-r,cy-r,2*r,2*r);x.fillStyle=sphShade(x,cx,cy,r,str);x.fillRect(cx-r,cy-r,2*r,2*r);x.restore();}
function texPoly(x,pts,tex,ts,rot=0,skY=0,shadeFn){x.save();x.beginPath();pts.forEach((p,i)=>i?x.lineTo(p[0],p[1]):x.moveTo(p[0],p[1]));x.closePath();x.clip();
  const xs=pts.map(p=>p[0]),ys=pts.map(p=>p[1]),l=Math.min(...xs),t=Math.min(...ys),r=Math.max(...xs),bt=Math.max(...ys);
  x.fillStyle=epat(x,tex,ts,rot,l,t,skY);x.fillRect(l-2,t-2,r-l+4,bt-t+4);if(shadeFn){x.fillStyle=shadeFn(l,t,r,bt);x.fillRect(l-2,t-2,r-l+4,bt-t+4);}x.restore();}
const vgrad=(x,t,bt,top,bot)=>{const g=x.createLinearGradient(0,t,0,bt);g.addColorStop(0,top);g.addColorStop(1,bot);return g;};

// ---------- weathering: silt on top faces, coralline/turf encrustation, barnacle speckle, depth grade, form shadow
function sinkProp(cv,o={}){const w=cv.width,h=cv.height,x=cv.getContext('2d'),s=o.s||1;
  x.save();x.setTransform(1,0,0,1,0,0);
  // silt: where the silhouette isn't covered by itself shifted down = upward-facing surfaces
  {const d=Math.max(2,(o.silt??5)*s),T=scr('eggT1',w,h),tx=T.getContext('2d');tx.drawImage(cv,0,0);tx.globalCompositeOperation='destination-out';tx.drawImage(cv,0,d);
   tx.globalCompositeOperation='source-in';tx.fillStyle='rgb(206,198,176)';tx.fillRect(0,0,w,h);
   const B=scr('eggT2',w,h),bx=B.getContext('2d');bx.filter=`blur(${Math.max(1,d*.5)}px)`;bx.drawImage(T,0,d*.35);bx.filter='none';
   x.globalCompositeOperation='source-atop';x.globalAlpha=o.siltA??.6;x.drawImage(B,0,0);x.globalAlpha=1;}
  // encrusting growth: pink coralline, olive turf, dark sponge/rust stains in soft blotches
  if((o.enc??.5)>0){const q=6,qw=Math.ceil(w/q),qh=Math.ceil(h/q),sz=Math.max(qw,qh),n1=makeNoise(sz,Math.max(3,sz/11)),n2=makeNoise(sz,Math.max(2,sz/26)),E=scr('eggT3',qw,qh),ex=E.getContext('2d'),id=ex.createImageData(qw,qh),d=id.data;
    for(let y=0;y<qh;y++)for(let X=0;X<qw;X++){const v=n1(X,y)*.65+n2(X,y)*.35,v2=n2(X+50,y+90),i=(y*qw+X)*4;
      if(v>.62){d[i]=176;d[i+1]=122;d[i+2]=134;d[i+3]=clamp((v-.62)*5,0,1)*170;}
      else if(v<.33){d[i]=98;d[i+1]=110;d[i+2]=58;d[i+3]=clamp((.33-v)*5,0,1)*190;}
      else if(v2>.68){d[i]=30;d[i+1]=26;d[i+2]=22;d[i+3]=clamp((v2-.68)*5,0,1)*150;}}
    ex.putImageData(id,0,0);x.globalCompositeOperation='source-atop';x.globalAlpha=o.enc??.5;x.imageSmoothingQuality='high';x.drawImage(E,0,0,w,h);x.globalAlpha=1;}
  // barnacles / tube-worm casings: tiny pale specks, mostly on the upper half
  if(o.speck!==0){x.globalCompositeOperation='source-atop';const n=Math.round(w*h/(1800*s*s)*(o.speck??1));
    for(let i=0;i<n;i++){const px=rr(0,w),py=h*Math.pow(rng(),1.6),r=rr(.6,1.8)*s;x.fillStyle=`rgba(215,212,198,${rr(.15,.4)})`;x.beginPath();x.arc(px,py,r,0,TAU);x.fill();
      x.fillStyle='rgba(10,14,16,.35)';x.beginPath();x.arc(px+r*.3,py+r*.3,r*.45,0,TAU);x.fill();}}
  // depth grade (same recipe as the corals): lose reds, blue haze toward the silhouette edge, darker base
  {const M=scr('eggT4',w,h),mx=M.getContext('2d');mx.drawImage(cv,0,0);mx.globalCompositeOperation='multiply';mx.fillStyle='#c4e2e6';mx.fillRect(0,0,w,h);mx.globalCompositeOperation='destination-in';mx.drawImage(cv,0,0);
   x.globalCompositeOperation='copy';x.drawImage(M,0,0);}
  x.globalCompositeOperation='source-atop';x.globalAlpha=.08;x.fillStyle='#1b6f95';x.fillRect(0,0,w,h);x.globalAlpha=1;
  {const r=Math.max(2,Math.min(w,h)*.03),E=scr('eggT5',w,h),ex=E.getContext('2d');ex.fillStyle='#2c86ad';ex.fillRect(0,0,w,h);ex.globalCompositeOperation='destination-out';ex.filter=`blur(${r}px)`;ex.drawImage(cv,0,0);ex.filter='none';
   x.globalAlpha=.4;x.drawImage(E,0,0);x.globalAlpha=1;}
  {const r=Math.max(3,Math.min(w,h)*.06),of=r*.7,sil=scr('eggT6',w,h),sx=sil.getContext('2d');sx.filter=`blur(${r}px)`;sx.drawImage(cv,0,0);sx.filter='none';
   const D=scr('eggT7',w,h),dx=D.getContext('2d');dx.fillStyle='rgb(2,12,20)';dx.fillRect(0,0,w,h);dx.globalCompositeOperation='destination-out';dx.drawImage(sil,-of,-of);
   x.globalAlpha=.4;x.drawImage(D,0,0);x.globalAlpha=1;}
  const ao=x.createLinearGradient(0,h*.55,0,h);ao.addColorStop(0,'rgba(0,10,18,0)');ao.addColorStop(1,'rgba(0,10,18,.35)');x.fillStyle=ao;x.fillRect(0,0,w,h);
  x.restore();}
// small corals / sponges that have settled on a prop (drawn into the prop canvas, before grading)
function settleCorals(x,pts,s,sc=1){const G=coralGroups(),pool=[...(G.hard||[]),...(G.sponge||[])];if(!pool.length)return;
  for(const[px,py]of pts){const key=pick(pool),A=CORAL_ASSETS[key],hgt=A.h*s*rr(.14,.26)*sc,wd=hgt*A.w/A.hp,bc=bakeCoral(key,wd,hgt,rng()<.5,rr(-30,30));x.drawImage(bc,px-wd/2,py-hgt*.92);bc.width=bc.height=0;}}

// ---------- the props. Each returns a canvas whose bottom-centre is the point that rests on the ground.
function bakeChest(s){const w=230*s,fw=w*.74,sd=w*.24,bh=w*.4,gap=w*.085,sk=sd*.42,lh=w*.16,pad=w*.12,tilt=rr(-.05,.05);
  const W2=Math.ceil(w+pad*2),H2=Math.ceil(bh+lh*1.6+gap+sk*1.6+pad*2),cv=mk(W2,H2),x=cv.getContext('2d'),ts=.42*s;
  x.translate(W2/2,H2-pad*.6);x.rotate(tilt);x.translate(-(fw+sd)/2,0);const x0=0,yb=0,y0=-bh,R=fw+sd;
  const out={glints:[],gap:null,perch:[]};
  // interior seen through the gap under the lifted lid: dark, heaped with gold, a string of pearls over the rim
  const lb=[[x0+sd*.1,y0-sk*.1-gap],[x0+fw+sd*.1,y0-sk*.1-gap]];
  x.save();x.beginPath();x.moveTo(x0,y0);x.lineTo(x0+fw,y0);x.lineTo(x0+fw+sd,y0-sk);x.lineTo(lb[1][0]+sd*.5,lb[1][1]-sk*.3);x.lineTo(lb[0][0],lb[0][1]);x.closePath();x.clip();
  x.fillStyle='#0d0905';x.fillRect(-10,y0-gap-sk-10,R+20,gap+sk+20);
  const glow=x.createRadialGradient(x0+fw*.5,y0,0,x0+fw*.5,y0,fw*.6);glow.addColorStop(0,'rgba(120,90,30,.55)');glow.addColorStop(1,'rgba(120,90,30,0)');x.fillStyle=glow;x.fillRect(-10,y0-gap-sk-10,R+20,gap+sk+20);
  for(let i=0;i<110;i++){const u=rr(.02,1),cx=x0+u*fw+rr(0,1)*sd*.8,top=y0-gap*.75*Math.sin(Math.PI*clamp(u*1.05,0,1))-rr(0,sk*.4),cy=rr(top,y0+2*s),cr=rr(3.4,5.2)*s;
    coin(x,cx,cy,cr,rng()<.85?0:1);if(i%9==0&&cy<y0-gap*.2)out.glints.push([cx,cy]);}
  x.restore();
  // body: front face (planks run horizontally) and the receding right side
  texPoly(x,[[x0,y0],[x0+fw,y0],[x0+fw,yb],[x0,yb]],ETEX.wood,ts,0,0,(l,t,r,b)=>vgrad(x,t,b,'rgba(200,230,240,.06)','rgba(2,12,20,.35)'));
  texPoly(x,[[x0+fw,y0],[x0+fw+sd,y0-sk],[x0+fw+sd,yb-sk],[x0+fw,yb]],ETEX.wood,ts,0,-sk/sd,()=> 'rgba(2,12,20,.5)');
  // pearls draped over the front rim
  {const n=16,ax=x0+fw*rr(.25,.45),bx2=ax+fw*rr(.18,.28),dip=bh*rr(.18,.3);for(let i=0;i<=n;i++){const t=i/n,px=ax+(bx2-ax)*t,py=y0-2*s+dip*4*t*(1-t)*(t<.5?1:.9);
    x.fillStyle='#d8d4c8';x.beginPath();x.arc(px,py,2.6*s,0,TAU);x.fill();x.fillStyle=sphShade(x,px,py,2.6*s,.9);x.beginPath();x.arc(px,py,2.6*s,0,TAU);x.fill();if(i==8)out.glints.push([px,py]);}}
  // lid: barrel top hinged at the back, lifted at the front. A vertical front band, then the curved top receding to the hinge
  {const f0=lb[0],f1=lb[1],fb=lh*.5,ft=f0[1]-fb,bk=[sd*.9,-sk*.9-lh*.5];
   texPoly(x,[[f0[0],f0[1]],[f1[0],f1[1]],[f1[0],ft],[f0[0],ft]],ETEX.wood,ts,0,0,(l,t,r,b)=>vgrad(x,t,b,'rgba(215,240,250,.1)','rgba(2,12,20,.3)'));
   // curved top: front-band top edge -> back edge, bulging up (lit from above, brightest at the crown)
   const top=[[f0[0],ft],[f1[0],ft],[f1[0]+bk[0],ft+bk[1]+fb*.5],[f0[0]+bk[0],ft+bk[1]+fb*.5]];
   x.save();x.beginPath();x.moveTo(top[0][0],top[0][1]);x.lineTo(top[1][0],top[1][1]);x.quadraticCurveTo(top[1][0]+bk[0]*.3,top[1][1]+bk[1]*1.15,top[2][0],top[2][1]);x.lineTo(top[3][0],top[3][1]);x.quadraticCurveTo(top[0][0]+bk[0]*.3,top[0][1]+bk[1]*1.15,top[0][0],top[0][1]);x.closePath();x.clip();
   x.fillStyle=epat(x,ETEX.wood,ts,0,0,0,-sk/sd*.5);x.fillRect(-10,ft+bk[1]-lh,R+40,lh*3);
   const cg=x.createLinearGradient(0,ft,0,ft+bk[1]);cg.addColorStop(0,'rgba(2,12,20,.15)');cg.addColorStop(.55,'rgba(225,245,250,.28)');cg.addColorStop(1,'rgba(225,245,250,.1)');x.fillStyle=cg;x.fillRect(-10,ft+bk[1]-lh,R+40,lh*3);x.restore();
   // end cap on the right: the arch-shaped side of the lid, in shade
   x.save();x.beginPath();x.moveTo(f1[0],f1[1]);x.lineTo(f1[0],ft);x.quadraticCurveTo(f1[0]+bk[0]*.3,ft+bk[1]*1.15,top[2][0],top[2][1]);x.lineTo(x0+fw+sd,y0-sk-gap*.15);x.closePath();x.clip();
   x.fillStyle=epat(x,ETEX.wood,ts,HPI);x.fillRect(f1[0]-5,ft+bk[1]-lh,sd+20,lh*3+gap);x.fillStyle='rgba(2,12,20,.5)';x.fillRect(f1[0]-5,ft+bk[1]-lh,sd+20,lh*3+gap);x.restore();
   out.gap=[x0+fw*.5,y0-gap*.5];out.perch.push([f0[0]+fw*rr(.15,.35)+bk[0]*.5,ft+bk[1]*.75],[f0[0]+fw*rr(.65,.85)+bk[0]*.5,ft+bk[1]*.75]);
   // iron straps: down the front band, then over the curved top toward the hinge
   for(const u of[.13,.87]){const lx=f0[0]+u*fw;rod(x,lx,f0[1]-1*s,lx,ft,w*.022,w*.022,ETEX.rust,ts,.42);rod(x,lx,ft,lx+bk[0]*.3,ft+bk[1]*.85,w*.021,w*.021,ETEX.rust,ts,.5);rod(x,lx+bk[0]*.3,ft+bk[1]*.85,lx+bk[0],ft+bk[1]+fb*.5,w*.02,w*.02,ETEX.rust,ts,.5);}
   for(let i=0;i<4;i++){const u=.2+i*.2;ball(x,f0[0]+u*fw,f0[1]-fb*.5,2.2*s,ETEX.rust,ts);}}
  // iron straps & corner brackets on the body, rivets, brass hasp
  for(const u of[.13,.87]){const bx=x0+u*fw;rod(x,bx,y0+2*s,bx,yb-2*s,w*.024,w*.024,ETEX.rust,ts,.42);for(let k=0;k<4;k++)ball(x,bx,y0+bh*(.12+k*.25),2.3*s,ETEX.rust,ts);}
  rod(x,x0+fw+sd*.5,y0-sk*.5+2*s,x0+fw+sd*.5,yb-sk*.5-2*s,w*.02,w*.02,ETEX.rust,ts,.3);
  rod(x,x0+2*s,yb-w*.03,x0+fw-2*s,yb-w*.03,w*.022,w*.022,ETEX.rust,ts,.4);
  {const hx=x0+fw*.5,hy=y0+bh*.08,hw=w*.07,hh=w*.1;x.save();x.beginPath();x.roundRect(hx-hw/2,hy,hw,hh,hw*.25);x.clip();x.fillStyle=epat(x,ETEX.copper,ts);x.fillRect(hx-hw,hy-5,hw*2,hh+10);
   x.fillStyle=cylShade(x,hx,hy,hx,hy+hh,hw/2,.45);x.fillRect(hx-hw,hy-5,hw*2,hh+10);x.restore();x.fillStyle='#050403';x.beginPath();x.arc(hx,hy+hh*.45,hw*.16,0,TAU);x.fill();x.fillRect(hx-hw*.06,hy+hh*.45,hw*.12,hh*.3);}
  // the seam between body and lid: a dark contact line
  x.strokeStyle='rgba(5,4,3,.7)';x.lineWidth=1.5*s;x.beginPath();x.moveTo(x0,y0);x.lineTo(x0+fw,y0);x.lineTo(x0+fw+sd,y0-sk);x.stroke();
  x.setTransform(1,0,0,1,0,0);
  const toCv=([px,py])=>{const c=Math.cos(tilt),sn=Math.sin(tilt),X=px-(fw+sd)/2,Y=py;return[W2/2+X*c-Y*sn,H2-pad*.6+X*sn+Y*c];};
  out.glints=out.glints.map(toCv);out.gap=toCv(out.gap);out.perch=out.perch.map(toCv);out.cv=cv;out.bury=.22;out.baseW=w*.85;
  return out;}
function coin(x,cx,cy,r,tarn){const g=x.createRadialGradient(cx-r*.35,cy-r*.4,0,cx,cy,r);
  if(tarn){g.addColorStop(0,'#7c8a6a');g.addColorStop(.6,'#3d4a36');g.addColorStop(1,'#1c2218');}else{g.addColorStop(0,'#fff1b0');g.addColorStop(.35,'#e8bd55');g.addColorStop(.8,'#9a6c1e');g.addColorStop(1,'#4a3008');}
  x.save();x.translate(cx,cy);x.rotate(rr(-.5,.5));x.scale(1,rr(.45,.95));x.fillStyle=g;x.beginPath();x.arc(0,0,r,0,TAU);x.fill();x.strokeStyle='rgba(40,24,4,.6)';x.lineWidth=Math.max(.6,r*.14);x.stroke();
  x.strokeStyle='rgba(255,240,190,.35)';x.lineWidth=Math.max(.5,r*.1);x.beginPath();x.arc(0,0,r*.62,0,TAU);x.stroke();x.restore();}

function bakeBottle(s){const L=145*s,d=L*.25,pad=8*s,W2=Math.ceil(L+pad*2),H2=Math.ceil(d*1.5+pad*2),cv=mk(W2,H2),x=cv.getContext('2d');
  const cy=H2-pad-d/2,x0=pad,R=u=>u<.04?d/2*(.82+.18*Math.sin(u/.04*HPI)):u<.6?d/2:u<.74?d/2*(1-(1-.36)*sm3((u-.6)/.14)):u<.95?d*.18:d*.22;
  const prof=[];for(let i=0;i<=60;i++){const u=i/60;prof.push([x0+u*L,R(u)]);}
  const path=()=>{x.beginPath();prof.forEach(([px,r],i)=>i?x.lineTo(px,cy-r):x.moveTo(px,cy-r));for(let i=prof.length-1;i>=0;i--)x.lineTo(prof[i][0],cy+prof[i][1]);x.closePath();};
  // the rolled message inside (seen through green glass), tied with twine
  {const p0=x0+L*.07,p1=x0+L*.56,pr=d*.27;x.save();x.beginPath();x.roundRect(p0,cy-pr+d*.06,p1-p0,pr*2,pr*.5);x.clip();x.fillStyle='#e8dcb8';x.fillRect(p0,cy-pr,p1-p0,pr*2+d*.1);
   x.fillStyle=cylShade(x,p0,cy+d*.06,p1,cy+d*.06,pr,.45,.8);x.fillRect(p0,cy-pr,p1-p0,pr*2+d*.1);x.strokeStyle='rgba(120,100,70,.35)';x.lineWidth=.8*s;
   for(let k=0;k<3;k++){x.beginPath();x.moveTo(p0+(p1-p0)*(.05+k*.03),cy-pr+d*.06);x.quadraticCurveTo(p0+(p1-p0)*(.2+k*.02),cy+d*.06,p0+(p1-p0)*(.06+k*.03),cy+pr+d*.06);x.stroke();}
   x.fillStyle='#7a2a1a';x.fillRect(p0+(p1-p0)*.48,cy-pr+d*.06,3*s,pr*2);x.restore();}
  // cork pushed into the neck (seen through the glass), its top just proud of the lip
  rod(x,x0+L*.83,cy,x0+L*1.005,cy,d*.15,d*.15,ETEX.wood,.15*s,.45);x.fillStyle='rgba(150,110,70,.3)';rodPath(x,x0+L*.83,cy,x0+L*1.005,cy,d*.15,d*.15);x.fill();
  // glass: green tint, darker where the glass is seen edge-on, a sharp sky highlight on top, a faint one below
  x.save();path();x.clip();x.fillStyle='rgba(56,104,74,.32)';x.fillRect(0,0,W2,H2);
  {const g=x.createLinearGradient(0,cy-d/2,0,cy+d/2);g.addColorStop(0,'rgba(18,52,36,.75)');g.addColorStop(.14,'rgba(30,72,50,.15)');g.addColorStop(.5,'rgba(30,72,50,0)');g.addColorStop(.86,'rgba(30,72,50,.2)');g.addColorStop(1,'rgba(10,36,24,.8)');x.fillStyle=g;x.fillRect(0,0,W2,H2);}
  x.fillStyle='rgba(235,250,255,.75)';x.beginPath();x.roundRect(x0+L*.08,cy-d*.36,L*.48,d*.07,d*.04);x.fill();
  x.fillStyle='rgba(235,250,255,.5)';x.beginPath();x.ellipse(x0+L*.66,cy-d*.24,L*.05,d*.05,-.35,0,TAU);x.fill();
  x.fillStyle='rgba(200,240,230,.18)';x.beginPath();x.roundRect(x0+L*.12,cy+d*.24,L*.4,d*.05,d*.03);x.fill();
  // glass base: a thick, darker punt
  x.fillStyle='rgba(16,48,32,.55)';x.beginPath();x.ellipse(x0+L*.015,cy,L*.025,d*.46,0,0,TAU);x.fill();
  // shoulder & neck: thick glass, so greener and less transparent than the body
  {const g=x.createLinearGradient(x0+L*.58,0,x0+L*.7,0);g.addColorStop(0,'rgba(36,86,58,0)');g.addColorStop(1,'rgba(36,86,58,.45)');x.fillStyle=g;x.fillRect(x0+L*.58,0,L*.5,H2);}
  x.fillStyle='rgba(235,250,255,.55)';x.fillRect(x0+L*.74,cy-d*.15,L*.2,d*.045);x.restore();
  // rim & cork
  // lip ring of the neck (glass, so tinted not opaque)
  x.save();x.globalAlpha=.6;x.fillStyle='rgba(40,92,64,1)';rodPath(x,x0+L*.95,cy,x0+L*.985,cy,d*.225,d*.225);x.fill();x.fillStyle=cylShade(x,x0+L*.95,cy,x0+L*.985,cy,d*.225,.4);x.fill();x.restore();
  return{cv,glints:[[x0+L*.3,cy-d*.33],[x0+L*.66,cy-d*.24]],bury:.12,baseW:L*.95};}
const sm3=t=>{t=clamp(t,0,1);return t*t*(3-2*t);};

function bakeAnchor(s){const A=300*s,pad=A*.25,W2=Math.ceil(A*.95+pad*2),H2=Math.ceil(A+pad*1.2),cv=mk(W2,H2),x=cv.getContext('2d'),ts=.35*s,rot=(rng()<.5?-1:1)*rr(.3,.55);
  x.translate(W2/2,H2-pad*.3-A*.25);x.rotate(rot);const u=v=>v*A,perch=[];
  const cy=-A*.42; // shank top
  // ring (a torus): back half, then shank & stock, then front half
  const ringC=[0,cy-u(.08)],ringR=u(.07),rt=u(.018);
  x.lineWidth=rt*2;x.strokeStyle=epat(x,ETEX.rust,ts);x.beginPath();x.arc(ringC[0],ringC[1],ringR,Math.PI*.95,TAU*1.02);x.stroke();
  // arms: an arc from the crown up to each fluke
  const cc=[0,-u(.02)],ar=u(.4),arm=[];for(let i=0;i<=14;i++){const a=HPI+(i/14-.5)*2*1.02;arm.push([cc[0]+Math.cos(a)*ar,cc[1]+Math.sin(a)*ar]);}
  for(let i=0;i<14;i++){const p=arm[i],q=arm[i+1],k=Math.abs(i+.5-7)/7;rod(x,p[0],p[1],q[0],q[1],u(.034-.012*k),u(.034-.012*k),ETEX.rust,ts,.35);}
  for(const[p,q]of[[arm[1],arm[0]],[arm[13],arm[14]]]){const dx=q[0]-p[0],dy=q[1]-p[1],l=Math.hypot(dx,dy),tx=dx/l,ty=dy/l,nx=-ty,ny=tx,bx=q[0]-tx*u(.1),by=q[1]-ty*u(.1),fl=u(.19),fw=u(.075);
    // fluke (spade), slightly cupped: lit edge on top
    x.save();x.beginPath();x.moveTo(bx-tx*fl*.1,by-ty*fl*.1);x.quadraticCurveTo(bx+nx*fw*1.4+tx*fl*.3,by+ny*fw*1.4+ty*fl*.3,q[0]+tx*fl*.55,q[1]+ty*fl*.55);x.quadraticCurveTo(bx-nx*fw*1.4+tx*fl*.3,by-ny*fw*1.4+ty*fl*.3,bx-tx*fl*.1,by-ty*fl*.1);x.closePath();x.clip();
    x.fillStyle=epat(x,ETEX.rust,ts,Math.atan2(ty,tx));x.fillRect(-A,-A,2*A,2*A);x.fillStyle=cylShade(x,bx,by,q[0]+tx*fl*.5,q[1]+ty*fl*.5,fw*1.2,.4,.8);x.fillRect(-A,-A,2*A,2*A);x.restore();}
  rod(x,0,cy,0,arm[7][1],u(.032),u(.045),ETEX.rust,ts,.33);ball(x,0,arm[7][1],u(.05),ETEX.rust,ts);
  // stock: crossbar near the top with ball ends
  const sy=cy+u(.03);rod(x,-u(.3),sy,u(.3),sy,u(.02),u(.02),ETEX.rust,ts,.35);rod(x,-u(.05),sy,u(.05),sy,u(.028),u(.028),ETEX.rust,ts,.35);ball(x,-u(.31),sy,u(.03),ETEX.rust,ts);ball(x,u(.31),sy,u(.03),ETEX.rust,ts);
  x.lineWidth=rt*2;x.strokeStyle=epat(x,ETEX.rust,ts);x.beginPath();x.arc(ringC[0],ringC[1],ringR,Math.PI*.05,Math.PI*.95);x.stroke();
  x.lineWidth=rt*.8;x.strokeStyle='rgba(2,12,20,.45)';x.beginPath();x.arc(ringC[0],ringC[1],ringR+rt*.5,Math.PI*.1,Math.PI*.9);x.stroke();
  const M=x.getTransform();const tp=(px,py)=>{const p=M.transformPoint(new DOMPoint(px,py));return[p.x,p.y];};
  perch.push(tp(-u(.2),sy-u(.02)),tp(u(.2),sy-u(.02)),tp(arm[3][0],arm[3][1]-u(.03)));
  const ring=tp(ringC[0],ringC[1]+ringR);x.setTransform(1,0,0,1,0,0);
  return{cv,perch,ring,bury:.2,baseW:A*.7,ts};}
// chain: a sagging run of links from the anchor ring down onto the sand and away
function drawChain(c,pts,s){const ts=.3*s,lk=11*s;let acc=0,k=0;
  for(let i=0;i<pts.length-1;i++){const[p0,p1]=[pts[i],pts[i+1]],dx=p1[0]-p0[0],dy=p1[1]-p0[1],l=Math.hypot(dx,dy),a=Math.atan2(dy,dx);
    for(;acc<l;acc+=lk*.72,k++){const px=p0[0]+dx*acc/l,py=p0[1]+dy*acc/l;c.save();c.translate(px,py);c.rotate(a);
      if(k%2){rod(c,-lk*.45,0,lk*.45,0,lk*.11,lk*.11,ETEX.rust,ts,.35);}
      else{c.lineWidth=lk*.2;c.strokeStyle=epat(c,ETEX.rust,ts);c.beginPath();c.ellipse(0,0,lk*.55,lk*.32,0,0,TAU);c.stroke();c.strokeStyle='rgba(2,12,20,.5)';c.lineWidth=lk*.08;c.beginPath();c.ellipse(0,lk*.04,lk*.55,lk*.34,0,.2,Math.PI-.2);c.stroke();}
      c.restore();}acc-=l;}}

function bakeCannon(s){const L=360*s,pad=L*.12,W2=Math.ceil(L+pad*2),H2=Math.ceil(L*.32+pad*2),cv=mk(W2,H2),x=cv.getContext('2d'),ts=.4*s,dir=rng()<.5?1:-1,tilt=rr(-.08,.04);
  x.translate(W2/2,H2-pad*.5-L*.08);x.scale(dir,1);x.rotate(tilt);const x0=-L/2,perch=[];
  const R=u=>L*(.085-.03*u+(u>.95?.014:0));
  // cascabel knob behind the breech
  rod(x,x0-L*.06,0,x0,0,L*.022,L*.03,ETEX.rust,ts,.35);ball(x,x0-L*.07,0,L*.035,ETEX.rust,ts);
  // barrel as a sequence of short tapered rods (keeps the cylinder lighting) plus raised reinforcing rings
  const N=16;for(let i=0;i<N;i++){const u0=i/N,u1=(i+1)/N;rod(x,x0+u0*L,0,x0+u1*L,0,R(u0),R(u1),ETEX.rust,ts,.32);}
  for(const u of[.02,.16,.38,.62,.94]){rod(x,x0+u*L,0,x0+(u+.025)*L,0,R(u)+L*.008,R(u)+L*.008,ETEX.rust,ts,.38);}
  // trunnion stub & the muzzle face with its dark bore (seen at a slight angle)
  ball(x,x0+.42*L,L*.012,L*.026,ETEX.rust,ts);
  {const mx=x0+L,r=R(1);x.save();x.beginPath();x.ellipse(mx,0,r*.32,r,0,0,TAU);x.clip();x.fillStyle=epat(x,ETEX.rust,ts);x.fillRect(mx-r,-r,2*r,2*r);x.fillStyle='rgba(2,12,20,.35)';x.fillRect(mx-r,-r,2*r,2*r);x.restore();
   x.fillStyle='#030405';x.beginPath();x.ellipse(mx+r*.04,0,r*.17,r*.52,0,0,TAU);x.fill();}
  const M=x.getTransform();const tp=(px,py)=>{const p=M.transformPoint(new DOMPoint(px,py));return[p.x,p.y];};
  for(const u of[.2,.5,.8])perch.push(tp(x0+u*L,-R(u)*.85));
  x.setTransform(1,0,0,1,0,0);return{cv,perch,bury:.3,baseW:L*.9};}

function bakeAmphorae(s){const n=ri(2,4),ha=125*s,W2=Math.ceil(ha*(1.1+n*.55)),H2=Math.ceil(ha*1.25),cv=mk(W2,H2),x=cv.getContext('2d'),ts=.3*s,perch=[];
  // profile radius along the jar (0 = pointed toe, 1 = mouth)
  const R=u=>u<.08?ha*(.03+.05*u/.08):u<.5?ha*(.08+.13*Math.sin((u-.08)/.42*HPI)):u<.8?ha*(.21-.15*sm3((u-.5)/.3)):u<.95?ha*.06:ha*.075;
  const jar=(cx,by,rot,sc,broken)=>{x.save();x.translate(cx,by);x.rotate(rot);x.scale(sc,sc);const top=broken?rr(.6,.75):1,P=[];for(let i=0;i<=40;i++){const u=i/40*top;P.push([R(u),-u*ha]);}
    // handles behind the neck
    for(const sd of[-1,1])if(!broken){x.lineWidth=ha*.028;x.strokeStyle=epat(x,ETEX.terra,ts);x.beginPath();x.moveTo(sd*R(.9)*.9,-.9*ha);x.bezierCurveTo(sd*ha*.17,-.93*ha,sd*ha*.19,-.78*ha,sd*R(.7)*.95,-.7*ha);x.stroke();}
    x.beginPath();P.forEach(([r,y],i)=>i?x.lineTo(r,y):x.moveTo(r,y));
    if(broken){const yt=-top*ha,rt=R(top);for(let k=0;k<=8;k++)x.lineTo(rt-k/8*2*rt,yt+(k%2?rr(4,12):rr(-6,2))*s);}
    for(let i=P.length-1;i>=0;i--)x.lineTo(-P[i][0],P[i][1]);x.closePath();x.save();x.clip();
    x.fillStyle=epat(x,ETEX.terra,ts,HPI);x.fillRect(-ha*.3,-ha*1.05,ha*.6,ha*1.1);x.fillStyle=cylShade(x,0,0,0,-ha,ha*.22,.36);x.fillRect(-ha*.3,-ha*1.05,ha*.6,ha*1.1);
    if(broken){x.fillStyle='rgba(6,4,3,.85)';x.beginPath();x.ellipse(0,-top*ha+2*s,R(top)*.85,R(top)*.32,0,0,TAU);x.fill();}
    x.restore();if(!broken){x.fillStyle='#120c08';x.beginPath();x.ellipse(0,-ha*.995,ha*.05,ha*.018,0,0,TAU);x.fill();}
    const M=x.getTransform();const p=M.transformPoint(new DOMPoint(0,-ha*.45));x.restore();return[p.x,p.y-R(.45)*.7];};
  const plan=[];for(let i=0;i<n;i++)plan.push({lying:i==1&&rng()<.75,sc:i?rr(.72,.92):rr(.95,1.08),broken:i==2&&rng()<.6,rot:rr(-.22,.22)});plan.sort(()=>rng()-.5);
  let cx=ha*.3;const items=[];for(const p of plan){const fp=p.lying?ha*.95*p.sc:ha*.42*p.sc;items.push([cx+fp/2,p]);cx+=fp+ha*rr(.02,.12);}
  const off=(W2-cx)/2;for(const[px,p]of items){const rot=p.lying?(rng()<.5?-1:1)*rr(1.38,1.5):p.rot,by=H2-(p.lying?R(.45)*p.sc*.85:ha*.04);const fp=ha*.95*p.sc,pv=p.lying?px+off-Math.sign(rot)*fp*.5:px+off;perch.push(jar(pv,by,rot,p.sc,p.broken));}
  return{cv,perch:perch.filter(()=>rng()<.5),bury:.25,baseW:W2*.85};}

function bakeWheel(s){const D=230*s,pad=D*.12,W2=Math.ceil(D+pad*2),H2=Math.ceil(D*.95+pad),cv=mk(W2,H2),x=cv.getContext('2d'),ts=.28*s;
  x.translate(W2/2,H2*.55);x.rotate(rr(-.35,.35));x.scale(rr(.72,.88),1);const Ro=D*.33,Ri=D*.27,sp=8,a0=rr(0,TAU/sp);
  // spokes with turned handles beyond the rim
  for(let i=0;i<sp;i++){const a=a0+i/sp*TAU,ca=Math.cos(a),sa=Math.sin(a);rod(x,ca*D*.06,sa*D*.06,ca*Ri,sa*Ri,D*.016,D*.013,ETEX.wood,ts,.4);
    rod(x,ca*Ro,sa*Ro,ca*D*.47,sa*D*.47,D*.014,D*.018,ETEX.wood,ts,.4);ball(x,ca*D*.48,sa*D*.48,D*.02,ETEX.wood,ts,.8);}
  // rim: a ring of planks, lit on the upper-left
  x.save();x.beginPath();x.arc(0,0,Ro,0,TAU);x.arc(0,0,Ri,0,TAU,true);x.clip();x.fillStyle=epat(x,ETEX.wood,ts,.5);x.fillRect(-Ro,-Ro,2*Ro,2*Ro);
  const g=x.createLinearGradient(-Ro*.7,-Ro*.7,Ro*.7,Ro*.7);g.addColorStop(0,'rgba(215,240,250,.16)');g.addColorStop(.5,'rgba(0,0,0,0)');g.addColorStop(1,'rgba(2,12,20,.45)');x.fillStyle=g;x.fillRect(-Ro,-Ro,2*Ro,2*Ro);
  x.strokeStyle='rgba(2,10,16,.5)';x.lineWidth=1.4*s;x.beginPath();x.arc(0,0,Ro-.5*s,0,TAU);x.stroke();x.beginPath();x.arc(0,0,Ri+.5*s,0,TAU);x.stroke();
  for(let i=0;i<sp;i++){const a=a0+(i+.5)/sp*TAU;x.beginPath();x.moveTo(Math.cos(a)*Ri,Math.sin(a)*Ri);x.lineTo(Math.cos(a)*Ro,Math.sin(a)*Ro);x.stroke();}x.restore();
  // hub with a brass cap
  ball(x,0,0,D*.075,ETEX.woodDk,ts);ball(x,0,0,D*.04,ETEX.copper,ts);
  const M=x.getTransform();const tp=(px,py)=>{const p=M.transformPoint(new DOMPoint(px,py));return[p.x,p.y];};const perch=[tp(-Ro*.7,-Ro*.72),tp(Ro*.2,-Ro*.98)];
  x.setTransform(1,0,0,1,0,0);return{cv,perch,bury:.3,baseW:D*.7};}

function bakeHelmet(s){const S=150*s,pad=S*.15,W2=Math.ceil(S*1.1+pad*2),H2=Math.ceil(S*1.05+pad*2),cv=mk(W2,H2),x=cv.getContext('2d'),ts=.3*s,face=rng()<.5?1:-1;
  x.translate(W2/2,H2-pad);x.scale(face,1);x.rotate(rr(-.12,.12));const u=v=>v*S;
  // corselet (breastplate): wide rounded shoulders, bolted rim
  x.save();x.beginPath();x.moveTo(-u(.47),0);x.bezierCurveTo(-u(.47),-u(.16),-u(.4),-u(.3),-u(.24),-u(.4));x.lineTo(u(.24),-u(.4));x.bezierCurveTo(u(.4),-u(.3),u(.47),-u(.16),u(.47),0);x.closePath();x.clip();
  x.fillStyle=epat(x,ETEX.copper,ts);x.fillRect(-S,-S,2*S,S*1.2);x.fillStyle=vgrad(x,-u(.4),0,'rgba(215,240,250,.2)','rgba(2,12,20,.55)');x.fillRect(-S,-S,2*S,S*1.2);x.restore();
  for(let i=0;i<7;i++){const t=i/6,bx=-u(.42)+t*u(.84);ball(x,bx,-u(.05)-Math.sin(t*Math.PI)*u(.04),u(.022),ETEX.copper,ts);}
  // bonnet (the dome)
  const cx=u(0),cy=-u(.66),r=u(.33);ball(x,cx,cy,r,ETEX.copper,ts,1.1);
  // neck ring
  rod(x,-u(.3),-u(.38),u(.3),-u(.38),u(.035),u(.035),ETEX.copper,ts,.4);
  // front port (glass, framed) shifted toward the viewer side, a barred side port foreshortened on the left
  const port=(px,py,pr,sx,bars)=>{x.save();x.translate(px,py);x.scale(sx,1);x.lineWidth=pr*.28;x.strokeStyle=epat(x,ETEX.copper,ts);x.beginPath();x.arc(0,0,pr,0,TAU);x.stroke();
    x.fillStyle='#04090c';x.beginPath();x.arc(0,0,pr*.86,0,TAU);x.fill();const g=x.createRadialGradient(-pr*.3,-pr*.35,0,0,0,pr);g.addColorStop(0,'rgba(140,200,215,.35)');g.addColorStop(.4,'rgba(60,120,140,.08)');g.addColorStop(1,'rgba(0,0,0,0)');x.fillStyle=g;x.fill();
    if(bars)for(let k=-1;k<=1;k++){x.fillStyle=epat(x,ETEX.copper,ts);x.fillRect(k*pr*.42-pr*.06,-pr*.86,pr*.12,pr*1.72);}
    x.strokeStyle='rgba(2,10,16,.6)';x.lineWidth=pr*.08;x.beginPath();x.arc(0,0,pr*1.12,Math.PI*.1,Math.PI*.9);x.stroke();x.restore();};
  port(cx+u(.1),cy+u(.03),u(.14),1,false);port(cx-u(.24),cy+u(.0),u(.085),.5,true);
  // air elbow on top-back
  rod(x,cx+u(.18),cy-u(.26),cx+u(.3),cy-u(.36),u(.035),u(.03),ETEX.copper,ts,.4);ball(x,cx+u(.31),cy-u(.37),u(.038),ETEX.copper,ts);
  const M=x.getTransform();const tp=(px,py)=>{const p=M.transformPoint(new DOMPoint(px,py));return[p.x,p.y];};
  const out={cv,perch:[tp(cx-u(.1),cy-r*.92)],port:tp(cx+u(.1),cy+u(.03)),valve:tp(cx+u(.31),cy-u(.4)),glints:[tp(cx+u(.06),cy-u(.03))],bury:.18,baseW:S*.9,verdigris:true};
  x.setTransform(1,0,0,1,0,0);return out;}

function bakeWreck(s){const L=1400*s,Hh=L*.36,pad=L*.06,W2=Math.ceil(L+pad*2),H2=Math.ceil(Hh+pad*2),cv=mk(W2,H2),x=cv.getContext('2d'),ts=.5*s,dir=rng()<.5?1:-1;
  x.translate(W2/2,H2-pad);x.scale(dir,1);x.translate(-L/2,0);
  // hull side: keel along the bottom, sheer line rising to the bow, stern broken off and jagged
  const keel=t=>-Hh*.05*t-Hh*.04*Math.sin(t*Math.PI),deck=t=>-Hh*(.55+.35*Math.pow(t,2.2)),brk=[];for(let k=0;k<=10;k++)brk.push([rr(0,L*.05)+(k%2?L*.03:0),deck(0)+(k/10)*(keel(0)-deck(0))]);
  const hull=()=>{x.beginPath();x.moveTo(brk[0][0],brk[0][1]);for(let i=1;i<=40;i++){const t=i/40;x.lineTo(t*L*(1-.06*Math.pow(t,6)),deck(t));}
    x.quadraticCurveTo(L*1.02,deck(1)+Hh*.4,L*.9,keel(1));for(let i=40;i>=0;i--){const t=i/40;x.lineTo(t*L*.9+L*.02,keel(t));}for(const p of brk.slice().reverse())x.lineTo(p[0],p[1]);x.closePath();};
  x.save();hull();x.clip();x.fillStyle=epat(x,ETEX.woodDk,ts,-.12);x.fillRect(-10,-Hh*1.2,L+40,Hh*1.3);
  const g=x.createLinearGradient(0,-Hh,0,0);g.addColorStop(0,'rgba(215,240,250,.15)');g.addColorStop(.35,'rgba(0,0,0,0)');g.addColorStop(1,'rgba(2,12,20,.6)');x.fillStyle=g;x.fillRect(-10,-Hh*1.2,L+40,Hh*1.3);
  // gaping hole amidships: dark interior and the frames (ribs) still standing across it
  const hx=L*rr(.32,.45),hw=L*rr(.13,.18),hy=-Hh*.38,hh=Hh*.26;x.beginPath();for(let k=0;k<=24;k++){const a=k/24*TAU,r=1+.18*Math.sin(a*3+1)+.1*Math.sin(a*7);x.lineTo(hx+Math.cos(a)*hw*r,hy+Math.sin(a)*hh*r);}x.closePath();x.fillStyle='#02070a';x.fill();
  for(let k=0;k<6;k++){const rx=hx-hw*.8+k*hw*.32;rod(x,rx,hy-hh*1.1,rx+hw*.04,hy+hh*1.1,L*.007,L*.007,ETEX.woodDk,ts,.4);}
  // strakes: faint dark lines along the hull, a darker band at the waterline paint
  x.strokeStyle='rgba(0,6,10,.35)';x.lineWidth=1.6*s;for(let k=1;k<7;k++){x.beginPath();for(let i=0;i<=30;i++){const t=i/30,y=deck(t)+(keel(t)-deck(t))*k/7;i?x.lineTo(t*L*.97,y):x.moveTo(t*L*.97+L*.03,y);}x.stroke();}
  x.restore();
  // gunwale rail and the stump of a broken mast leaning over
  x.lineWidth=L*.012;x.strokeStyle=epat(x,ETEX.wood,ts);x.beginPath();for(let i=2;i<=38;i++){const t=i/40;x.lineTo(t*L,deck(t)-L*.004);}x.stroke();
  const mx=L*rr(.55,.62),my=deck(mx/L);rod(x,mx,my+Hh*.05,mx-L*.18,my-Hh*.95,L*.016,L*.011,ETEX.wood,ts,.4);
  x.strokeStyle='rgba(30,30,26,.5)';x.lineWidth=1.5*s;x.beginPath();x.moveTo(mx-L*.17,my-Hh*.9);x.quadraticCurveTo(mx+L*.05,my-Hh*.3,mx+L*.2,deck(.8));x.stroke();
  // bowsprit
  rod(x,L*.95,deck(1)+Hh*.02,L*1.04,deck(1)-Hh*.12,L*.008,L*.006,ETEX.wood,ts,.4);
  const M=x.getTransform();const tp=(px,py)=>{const p=M.transformPoint(new DOMPoint(px,py));return[p.x,p.y];};
  const perch=[];for(let i=0;i<9;i++){const t=rr(.08,.92);perch.push(tp(t*L,deck(t)+3*s));}
  x.setTransform(1,0,0,1,0,0);return{cv,perch,bury:.12,baseW:L*.9};}

// ---------- planting into the reef canvas
function sandMound(c,b,cx,by,mw,mh,s){if(!b.sandLT)return;const pad=Math.ceil(6*s)+4,W2=Math.ceil(mw*2+pad*2),H2=Math.ceil(mh*1.7+pad*2),m=scr('eggMound',W2,H2),x=m.getContext('2d');
  const ox=cx-W2/2,oy=by-mh*1.25-pad;x.save();x.translate(-ox,-oy);const k=b.sandK||1;x.translate(0,b.sandB0-60*s);x.scale(s*.6*k,s*.3*k);x.fillStyle=x.createPattern(b.sandLT,'repeat');x.fillRect((ox)/(s*.6*k)-10,(oy-b.sandB0+60*s)/(s*.3*k)-10,W2/(s*.6*k)+20,H2/(s*.3*k)+20);x.restore();
  // clear look: the same paler sand as the bed around it (the canvas is fully covered by the pattern at this point)
  if(typeof LOOK!='undefined'&&LOOK.sand){x.globalCompositeOperation='saturation';x.fillStyle=`rgba(128,128,128,${LOOK.sand.desat})`;x.fillRect(0,0,W2,H2);
    if(LOOK.sandLift){x.globalCompositeOperation='screen';x.fillStyle=`rgba(255,246,228,${LOOK.sandLift*.8})`;x.fillRect(0,0,W2,H2);}x.globalCompositeOperation='source-over';}
  const sg=x.createLinearGradient(0,b.sandB0-60*s-oy,0,H-oy);sg.addColorStop(0,'rgba(10,60,90,.6)');sg.addColorStop(.3,'rgba(10,60,90,.18)');sg.addColorStop(1,'rgba(10,35,50,.3)');x.fillStyle=sg;x.fillRect(0,0,W2,H2);
  const lit=x.createLinearGradient(0,by-mh-oy,0,by-oy);lit.addColorStop(0,'rgba(225,240,240,.14)');lit.addColorStop(1,'rgba(0,10,18,.1)');x.fillStyle=lit;x.fillRect(0,0,W2,H2);
  // mask: a low drift banked against the object, irregular crest, feathered edges
  const K=scr('eggMoundK',W2,H2),kx=K.getContext('2d'),ph=rr(0,TAU);kx.filter=`blur(${Math.max(1.5,mh*.18)}px)`;kx.fillStyle='#000';kx.beginPath();kx.moveTo(pad,H2);
  for(let i=0;i<=40;i++){const t=i/40*2-1,X=W2/2+t*mw,Y=by-oy-mh*Math.pow(Math.max(0,1-t*t),.75)*(1+.15*Math.sin(t*9+ph)+.06*Math.sin(t*23+ph*2));kx.lineTo(X,Y);}kx.lineTo(W2-pad,H2);kx.closePath();kx.fill();kx.filter='none';
  x.globalCompositeOperation='destination-in';x.drawImage(K,0,0);x.globalCompositeOperation='source-over';c.drawImage(m,ox,oy);}
function coralBits(c,x,y,wid,s,n,sc=1){const G=coralGroups(),pool=[...(G.hard||[]),...(G.sponge||[])];if(!pool.length)return;
  for(let i=0;i<n;i++){const key=pick(pool),A=CORAL_ASSETS[key],hgt=A.h*s*rr(.18,.32)*sc,wd=hgt*A.w/A.hp,px=x+rr(-.5,.5)*wid,py=y+rr(-2,8)*s,bc=bakeCoral(key,wd,hgt,rng()<.5,rr(-25,25));c.drawImage(bc,px-wd/2,py-hgt);bc.width=bc.height=0;}}
function bakeEgg(kind,s){switch(kind){case'chest':return bakeChest(s);case'bottle':return bakeBottle(s);case'anchor':return bakeAnchor(s);case'cannon':return bakeCannon(s);
  case'amphora':return bakeAmphorae(s);case'wheel':return bakeWheel(s);case'helmet':return bakeHelmet(s);case'wreck':return bakeWreck(s);}}
// finds a base point for an object of width wid: on the sand bed (near band) or on a gentle part of the reef slope
function eggSpot(b,wid,onSand){const s=b.scale,lo=150,hi=Math.min(b.width-150,100+PAN*b.par+W-150);
  for(let k=0;k<120;k++){const x=rr(lo,hi),sp=k<60?1:.55;if((b.eggs||[]).some(e=>Math.abs(e.x-x)<((e.wid+wid)*.6+120*s)*sp))continue;
    if((b.voids||[]).some(([l,t,r])=>x>l-wid*.6&&x<r+wid*.6))continue;if((b.holes||[]).some(([hx])=>Math.abs(hx-x)<wid*.6+120*s))continue;
    const t=b.top(x);if(onSand)return[x,Math.min(H-22*s,b.sandB0!=null?b.sandB0+rr(15,40)*s:H-rr(40,70)*s)];
    const sl=Math.abs(b.top(x-wid*.5)-b.top(x+wid*.5));if(sl>wid*.35)continue;const y=t+rr(18,60)*s;if(y<H-30*s)return[x,y];}
  return null;}
function plantEgg(b,c,kind,s,at){const o=bakeEgg(kind,s);if(!o)return null;const cv=o.cv,w=cv.width,h=cv.height,onSand=b.name=='near';
  const wid=o.baseW||w,spot=at||eggSpot(b,wid,onSand&&kind!='wreck');if(!spot){cv.width=0;return null;}const[x,y]=spot;
  if(o.perch&&o.perch.length)settleCorals(cv.getContext('2d'),o.perch,s,kind=='wreck'?1.6:1);
  sinkProp(cv,{s,enc:kind=='bottle'?.15:kind=='wreck'?.45:.32,silt:kind=='bottle'?3:5,siltA:kind=='bottle'?.4:.6,speck:kind=='bottle'?.4:1});
  if(o.verdigris){const x=cv.getContext('2d'),q=6,qw=Math.ceil(w/q),qh=Math.ceil(h/q),sz=Math.max(qw,qh),n1=makeNoise(sz,Math.max(3,sz/9)),E=scr('eggV',qw,qh),ex=E.getContext('2d'),id=ex.createImageData(qw,qh),d=id.data;
    for(let yy=0;yy<qh;yy++)for(let X=0;X<qw;X++){const v=n1(X,yy),i=(yy*qw+X)*4;if(v>.45){d[i]=70;d[i+1]=150;d[i+2]=130;d[i+3]=clamp((v-.45)*3.5,0,1)*200;}}
    ex.putImageData(id,0,0);x.globalCompositeOperation='source-atop';x.globalAlpha=.55;x.drawImage(E,0,0,w,h);x.globalAlpha=1;x.globalCompositeOperation='source-over';}
  const dx=x-w/2,dy=y+h*o.bury*.35-h;const e={kind,x,y,wid,s,glints:(o.glints||[]).map(([gx,gy])=>({x:gx+dx,y:gy+dy,t:rr(0,5),f:0})),ph:rr(0,TAU)};
  if(o.gap)e.gap=[o.gap[0]+dx,o.gap[1]+dy];if(o.port)e.port=[o.port[0]+dx,o.port[1]+dy];if(o.valve)e.valve=[o.valve[0]+dx,o.valve[1]+dy];
  e.hgt=h*(1-o.bury*.35);e.bubT=rr(6,25);
  // shadows from the prop's own silhouette (same as the corals), then the prop itself
  if(kind!='bottle')coralShadow(c,cv,x,y+h*o.bury*.35,w,h,s);
  if(kind=='bottle'){// rocks in the surge, so it's drawn live; bake only its soft contact shadow
    const g=c.createRadialGradient(x+4*s,y-2*s,0,x+4*s,y-2*s,wid*.55);g.addColorStop(0,'rgba(0,10,18,.4)');g.addColorStop(1,'rgba(0,10,18,0)');c.save();c.globalCompositeOperation='source-atop';c.translate(x,y);c.scale(1,.22);c.translate(-x,-y);c.fillStyle=g;c.fillRect(x-wid,y-wid,wid*2,wid*2);c.restore();
    e.cv=cv;e.dx=w/2;e.dy=h-h*o.bury*.35;b.eggsLive.push(e);
    if(onSand){const lw=Math.ceil(wid*1.6),lh=Math.ceil(60*s),lc=mk(lw,lh),lx=lc.getContext('2d');e.lip={cv:lc,x:x-lw/2,y:y-lh*.6};lx.translate(-e.lip.x,-e.lip.y);sandMound(lx,b,x,y+5*s,wid*.62,h*.22,s);}}
  else{c.drawImage(cv,dx,dy);cv.width=cv.height=0;}
  if(onSand&&kind!='wreck'&&kind!='bottle')sandMound(c,b,x,y+4*s,wid*.62,Math.max(10*s,h*o.bury*.45),s);
  else if(kind!='wreck')coralBits(c,x,y+4*s,wid*.9,s,ri(2,4));
  // gold spilled on the sand in front of the chest; the anchor's chain trails away across the bottom
  if(kind=='chest'){for(let i=0;i<ri(7,13);i++){const cx2=x+rr(-.25,.6)*wid,cy2=y+rr(-2,12)*s,cr=rr(3.4,5)*s;coin(c,cx2,cy2,cr,rng()<.3?1:0);if(i%3==0)e.glints.push({x:cx2,y:cy2,t:rr(0,6),f:0});}}
  if(kind=='anchor'&&o.ring){const rx=o.ring[0]+dx,ry=o.ring[1]+dy,sd=rng()<.5?-1:1,gy=y+6*s,pts=[];for(let i=0;i<=14;i++){const t=i/14,px=rx+sd*t*wid*1.4,py=ry+(gy-ry)*Math.min(1,Math.sin(t*HPI*1.6))+Math.sin(t*9)*3*s;pts.push([px,py]);}drawChain(c,pts,s);sandMound(c,b,rx+sd*wid*1.1,gy+4*s,wid*.35,7*s,s);}
  (b.eggs=b.eggs||[]).push(e);return e;}

// before the corals: the far-band wreck (corals then grow over its lower hull)
function eggsPre(b,c){b.eggs=[];b.eggsLive=[];if(!ETEX.wood||b.name=='far')eggTextures();if(b.name!='far')return;
  const want=EGG_FORCE?EGG_FORCE.includes('wreck'):rng()<.4;if(!want)return;
  const s=b.scale,L=1400*s,lo=200+L/2,hi=Math.min(b.width-200,100+PAN*b.par+W)-L/2;if(hi<lo)return;
  let best=null,bs=1e9;for(let k=0;k<40;k++){const x=rr(lo,hi);let mn=1e9,mx=-1e9;for(let i=-5;i<=5;i++){const t=b.top(x+i/5*L*.45);mn=Math.min(mn,t);mx=Math.max(mx,t);}
    if((b.structs||[]).some(st=>Math.abs(st.cx-x)<st.wb+L*.5))continue;const sc=(mn+mx)/2+1.5*(mx-mn);if(sc<bs){bs=sc;best=[x,(mn+mx)/2+L*.04];}}
  if(best)plantEgg(b,c,'wreck',s,best);}
function eggsPost(b,c){if(b.name=='far')return;const s=b.scale;let kinds;
  if(EGG_FORCE){if(b.name=='near')kinds=EGG_FORCE.filter(k=>EGG_KINDS.includes(k));else kinds=[];}
  else{const W8=Object.assign({},b.name=='near'?EGG_W8_NEAR:EGG_W8_MID),n=b.name=='near'?ri(2,3):ri(0,1);kinds=[];for(let i=0;i<n;i++){const k=wpick(W8);delete W8[k];kinds.push(k);}}
  for(const k of kinds)plantEgg(b,c,k,s);}
// a royal gramma moves into the helmet (and sometimes the chest)
function eggResidents(b){for(const e of b.eggs||[]){if(!(e.kind=='helmet'||(e.kind=='chest'&&rng()<.5)))continue;
  const hx=e.port?e.port[0]:e.x,hy=e.port?e.port[1]:e.y-e.hgt*.3;b.fish.push(new Fish(b,'gramma',{x:hx,y:hy-10*b.scale,home:{x:hx,y:hy+e.hgt*.2,hgt:e.hgt*.45,wid:e.wid*.5,free:true},sz:.75,life:1e9}));}}
function updateEggs(b,dt){for(const e of b.eggs||[]){for(const g of e.glints){g.t-=dt;if(g.t<0){g.f=1;g.t=rr(1.5,7);}g.f=Math.max(0,g.f-dt*2.2);}
  if(e.gap||e.valve){e.bubT-=dt;if(e.bubT<0){const p=e.gap||e.valve,n=e.gap?ri(5,12):ri(1,3);for(let i=0;i<n;i++)b.bubbles.push({x:p[0]+rr(-.15,.15)*e.wid*(e.gap?1:.1),y:p[1]+rr(-2,2),r:rr(1.2,e.gap?5:3)*b.scale,ph:rr(0,TAU),t0:i*.06});e.bubT=e.gap?rr(18,55):rr(5,14);}}}}
function drawEggs(b,c,ox,oy,vis){for(const e of b.eggsLive||[]){if(!vis(e.x,e.wid))continue;const lag=Math.sin(T*TAU/7.5-.8)*.7+Math.sin(T*TAU/3.1+.2)*.3,a=lag*.022+Math.sin(T*1.3+e.ph)*.006;
    c.save();c.translate(e.x+ox+lag*1.5*e.s,e.y+oy);c.rotate(a);c.drawImage(e.cv,-e.dx,-e.dy);c.restore();if(e.lip)c.drawImage(e.lip.cv,e.lip.x+ox,e.lip.y+oy);}
  // glints: sun sparkles on gold and glass (strongest when the sun is out)
  c.save();c.globalCompositeOperation='lighter';const sun=clamp((SUN-.5)/.5,0,1)*(.5+.5*DAY);
  for(const e of b.eggs||[]){if(!vis(e.x,e.wid))continue;for(const g of e.glints){if(g.f<.02)continue;const k=g.f*g.f*sun,x=g.x+ox,y=g.y+oy,r=7*e.s*(.4+.6*g.f);
    const gr=c.createRadialGradient(x,y,0,x,y,r);gr.addColorStop(0,`rgba(255,250,225,${.9*k})`);gr.addColorStop(1,'rgba(255,250,225,0)');c.fillStyle=gr;c.fillRect(x-r,y-r,2*r,2*r);
    c.strokeStyle=`rgba(255,250,230,${.55*k})`;c.lineWidth=Math.max(.6,.9*e.s);c.beginPath();c.moveTo(x-r*2.2,y);c.lineTo(x+r*2.2,y);c.moveTo(x,y-r*1.6);c.lineTo(x,y+r*1.6);c.stroke();}}
  c.restore();}
// ?eggtest: every prop on a plain sand/water backdrop
function eggTest(){eggTextures();ctx.fillStyle=waterGrad(ctx);ctx.fillRect(0,0,W,H);const b=BANDS[2],s=1;
  const cells=[['chest',330,500],['bottle',740,500],['helmet',1060,500],['anchor',1450,500],['cannon',1700,1000],['amphora',300,1000],['wheel',760,1000],['wreck',1180,1000]];
  ctx.fillStyle='rgba(205,195,170,.35)';ctx.fillRect(0,500,W,40);ctx.fillRect(0,1000,W,80);
  for(const[k,x,y]of cells){const sc=k=='wreck'?.42:1,o=bakeEgg(k,s*sc);if(o.perch)settleCorals(o.cv.getContext('2d'),o.perch,s*sc);sinkProp(o.cv,{s:s*sc,enc:k=='bottle'?.2:.5,silt:k=='bottle'?3:5,siltA:k=='bottle'?.4:.6});
    coralShadowTest(o,x,y);ctx.drawImage(o.cv,x-o.cv.width/2,y-o.cv.height);ctx.fillStyle='#fff';ctx.font='20px monospace';ctx.fillText(k,x-30,y+30);}}
function coralShadowTest(o,x,y){const g=ctx.createRadialGradient(x,y,0,x,y,o.cv.width*.4);g.addColorStop(0,'rgba(0,10,18,.4)');g.addColorStop(1,'rgba(0,10,18,0)');ctx.save();ctx.translate(x,y);ctx.scale(1,.15);ctx.fillStyle=g;ctx.fillRect(-o.cv.width,-o.cv.width,o.cv.width*2,o.cv.width*2);ctx.restore();}
