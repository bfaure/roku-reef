'use strict';
// ============================================================ ROKU BAKE (?bake=roku&seeds=1,2)
// Roku can't draw per pixel, so everything this page computes is rendered here into images the Roku app moves around:
//  - per reef variant: the far layer (water + far reef, opaque JPEG at half res), mid & near reef layers (PNG tiles cropped to
//    their content, swaying corals/anemones/the bottle frozen in), the blurred foreground bank, plus heightmaps & spawn points
//  - per species: swim-cycle frames and a real 2.5D turn (right -> left, mirrored on the Roku for left -> right), one PNG per frame
//    (Roku's Group clipping is a screen-aligned scissor, so sprite sheets break as soon as a sprite rotates or mirrors)
//  - turtles / rays / jellies as looping frame sheets; bubble, god-ray, surface shimmer, marine snow and vignette sprites
// Driven by tools/bake_roku.py, which receives the POSTs and writes roku/images/.
function rkPost(name,data,type){const x=new XMLHttpRequest();x.open('POST','/__save?name='+encodeURIComponent(name),false);x.setRequestHeader('Content-Type',type||'text/plain');x.send(data);if(x.status!=200)throw new Error('save failed '+name);}
function rkLog(s){const x=new XMLHttpRequest();x.open('POST','/__log',false);x.send(String(s));}
// colour grade applied to everything the Roku shows (?warm=, default 1; 0 = off; the browser shows the same grade, an SVG filter in index.html): a warmer white balance
// (red up, blue down, like an underwater colour-correction filter) plus a little desaturation of blue-dominant pixels,
// which takes the blue haze off the reef and creatures and turns the open water a softer teal
const RK_WARM=+(qs.get('warm')??1);
function rkGradeRGB(r,g,b,k=RK_WARM){let R=r*(1+.22*k)+g*.03*k,G=g*(1+.03*k),B=b*(1-.16*k);const L=.3*R+.59*G+.11*B,w=Math.min(1,Math.max(0,(B-Math.max(R,G))*4/255))*.25*k;
  return[R*(1-w)+L*w,G*(1-w)+L*w,B*(1-w)+L*w];}
function rkGraded(cv){if(!RK_WARM)return cv;const c=mk(cv.width,cv.height),x=c.getContext('2d');x.drawImage(cv,0,0);const im=x.getImageData(0,0,c.width,c.height),d=im.data;
  for(let i=0;i<d.length;i+=4){if(!d[i+3])continue;const o=rkGradeRGB(d[i],d[i+1],d[i+2]);d[i]=o[0];d[i+1]=o[1];d[i+2]=o[2];}
  x.putImageData(im,0,0);return c;}
const rkHex=(hex)=>{const n=parseInt(hex.slice(1),16),o=rkGradeRGB(n>>16,n>>8&255,n&255).map(v=>Math.round(Math.min(255,Math.max(0,v))));return'0x'+o.map(v=>v.toString(16).padStart(2,'0')).join('').toUpperCase()+'FF';};
const rkSave=(name,cv,type,q)=>{const g=rkGraded(cv);rkPost(name,g.toDataURL(type,q));if(g!==cv)g.width=0;};
const rkPNG=(name,cv)=>rkSave(name,cv,'image/png'),rkJPG=(name,cv,q=.86)=>rkSave(name,cv,'image/jpeg',q);
// tiles <= 1280 wide (some Rokus downscale bitmaps over 2048), cropped to the rows that have content
function rkTiles(prefix,cv,tw=1280){const tiles=[],x=cv.getContext('2d');
  for(let x0=0;x0<cv.width;x0+=tw){const w=Math.min(tw,cv.width-x0),d=x.getImageData(x0,0,w,cv.height).data;let y0=cv.height;
    scan:for(let y=0;y<cv.height;y++)for(let i=y*w*4+3;i<(y+1)*w*4;i+=4)if(d[i]>6){y0=y;break scan;}
    if(y0>=cv.height)continue;y0=Math.max(0,y0-2);const h=cv.height-y0,t=mk(w,h);t.getContext('2d').drawImage(cv,x0,y0,w,h,0,0,w,h);
    const name=`${prefix}_${tiles.length}.png`;rkPNG(name,t);tiles.push({uri:name,x:x0,y:y0,w,h});t.width=0;}
  return tiles;}
// fog a sprite canvas whose top-left sits at band coords (bx,by), like the browser fogs each band's dynamic layer
function rkFog(cv,b,bx,by){if(!(b.fog>.02))return;const x=cv.getContext('2d');x.save();x.globalCompositeOperation='source-atop';x.globalAlpha=b.fog;x.translate(-bx,-by);x.fillStyle=waterGrad(x);x.fillRect(bx,by,cv.width,cv.height);x.restore();}
function rkBBox(cv){const d=cv.getContext('2d').getImageData(0,0,cv.width,cv.height).data;let x0=cv.width,y0=cv.height,x1=-1,y1=-1;
  for(let y=0;y<cv.height;y++)for(let x=0;x<cv.width;x++)if(d[(y*cv.width+x)*4+3]>4){if(x<x0)x0=x;if(x>x1)x1=x;if(y<y0)y0=y;if(y>y1)y1=y;}
  return x1<0?null:[x0,y0,x1,y1];}
// swaying fans / soft corals / anemones: one PNG each, the Roku rocks them about their base
function rkSway(vi,b){const out=[];let i=0;
  for(const[it,amp]of[...(b.sway||[]).map(it=>[it,it.kind=='soft'?.05:.03]),...(b.anemones||[]).filter(a=>a.cv).map(a=>[a,.035])]){
    const c=mk(Math.ceil(it.wid),Math.ceil(it.hgt));c.getContext('2d').drawImage(it.cv,0,0,c.width,c.height);rkFog(c,b,it.x-it.wid/2,it.y-it.hgt);
    const name=`v${vi}_${b.name}_sw${i++}.png`;rkPNG(name,c);out.push({uri:name,x:Math.round(it.x),y:Math.round(it.y),w:c.width,h:c.height,amp,ph:+(it.ph||0).toFixed(2)});c.width=0;}
  return out;}
// moray eels: frames at increasing extension out of the burrow, cropped to the union of their alpha; anchor = the hole
function rkEels(vi,b){const out=[];if(!EEL_IMG)return out;let n=0;
  for(const e of b.eels||[]){const R=Math.ceil(e.Lmax*1.4),C=mk(R*2,R*2),cx=C.getContext('2d'),N=10,frames=[];e.ph=0;
    for(let i=0;i<N;i++){const f=mk(R*2,R*2);e.ext=.06+i/(N-1)*.9;e.ec=null;e.sc=null;e.drawPhoto(f.getContext('2d'),R,R);frames.push(f);cx.drawImage(f,0,0);}
    const bb=rkBBox(C);if(!bb)continue;const[x0,y0,x1,y1]=[bb[0]-2,bb[1]-2,bb[2]+3,bb[3]+3],w=x1-x0,h=y1-y0,pre=`v${vi}_${b.name}_eel${n++}_`;
    frames.forEach((f,i)=>{const t=mk(w,h);t.getContext('2d').drawImage(f,x0,y0,w,h,0,0,w,h);rkFog(t,b,e.x-R+x0,e.y-R+y0);rkPNG(`${pre}${i}.png`,t);});
    out.push({pre,n:N,fw:w,fh:h,ax:R-x0,ay:R-y0,x:Math.round(e.x),y:Math.round(e.y)});}
  return out;}
function rkBandLayer(b){const L=mk(b.width,H),x=L.getContext('2d');x.drawImage(b.reef,0,0);
  // things the browser animates per frame are frozen into the layer at rest (and fogged like the rest of the band)
  const T=mk(b.width,H),t=T.getContext('2d');
  for(const e of b.eggsLive||[]){t.drawImage(e.cv,e.x-e.dx,e.y-e.dy);if(e.lip)t.drawImage(e.lip.cv,e.lip.x,e.lip.y);}
  if(b.fog>.02){t.globalCompositeOperation='source-atop';t.globalAlpha=b.fog;t.fillStyle=waterGrad(t);t.fillRect(0,0,b.width,H);}
  x.drawImage(T,0,0);T.width=0;return L;}
function rkVariant(vi){const v={bands:{}};
  for(const b of BANDS){const meta={par:b.par,scale:b.scale,fog:b.fog,width:b.width};
    if(b.name=='far'){const F=mk(b.width,H),x=F.getContext('2d');x.fillStyle=waterGrad(x);x.fillRect(0,0,b.width,H);
      const sg=x.createRadialGradient(b.width*.5,-H*.1,10,b.width*.5,-H*.1,H*.9);sg.addColorStop(0,'rgba(220,250,255,.2)');sg.addColorStop(1,'rgba(220,250,255,0)');x.fillStyle=sg;x.fillRect(0,0,b.width,H);
      if(!b.noReef)x.drawImage(b.reef,0,0);const half=mk(Math.ceil(b.width/2),H/2);half.getContext('2d').drawImage(F,0,0,half.width,half.height);
      // split in two so neither half exceeds 2048 px
      const hw=Math.ceil(half.width/2);meta.tiles=[];for(let i=0;i<2;i++){const t=mk(Math.min(hw,half.width-i*hw),half.height);t.getContext('2d').drawImage(half,i*hw,0,t.width,t.height,0,0,t.width,t.height);
        const name=`v${vi}_far_${i}.jpg`;rkJPG(name,t,.88);meta.tiles.push({uri:name,x:i*hw*2,y:0,w:t.width*2,h:H});t.width=0;}
      F.width=half.width=0;}
    else{let L=rkBandLayer(b),rs=1;if(b.name=='mid'&&LOOK.name!='clear'){rs=.75;const S=mk(Math.ceil(L.width*rs),Math.ceil(H*rs));S.getContext('2d').drawImage(L,0,0,S.width,S.height);L.width=0;L=S;}
      meta.tiles=rkTiles(`v${vi}_${b.name}`,L).map(t=>({uri:t.uri,x:t.x/rs,y:t.y/rs,w:t.w/rs,h:t.h/rs}));L.width=0;
      meta.sway=rkSway(vi,b);meta.eels=rkEels(vi,b);
      meta.glints=(b.eggs||[]).flatMap(e=>(e.glints||[]).map(g=>[Math.round(g.x),Math.round(g.y)]));
      // where crabs may walk / the octopus may sit (every 16 px), using the browser's own blocking rules
      if(b.name=='near'){const cr=new Crawler(b,'crab_a'),oc=OCTO.some(k=>FXI[k])?new Octopus(b):null;meta.walk='';meta.octo='';
        for(let x=0;x<b.width;x+=16){meta.walk+=(x>60&&x<b.width-60&&!cr.blocked(x)&&b.top(x)<H*.95)?'1':'0';meta.octo+=(oc&&!oc.blocked(x))?'1':'0';}
        meta.floor=[Math.round(H-85*b.scale),Math.round(H-45*b.scale)];}}
    meta.top=[];for(let x=0;x<b.width;x+=16)meta.top.push(Math.round(b.top(x)));
    // see-through openings in the reef (arches, cave mouths): shadows must never fall across them
    meta.voids=(b.voids||[]).map(v=>v.map(Math.round));
    meta.emit=(b.emitters||[]).map(e=>[Math.round(e.x),Math.round(e.y)]);
    meta.anem=(b.anemones||[]).map(a=>[Math.round(a.x),Math.round(a.y),Math.round(a.wid||60),Math.round(a.hgt||60)]);
    meta.eggs=(b.eggs||[]).map(e=>({kind:e.kind,x:Math.round(e.x),y:Math.round(e.y),w:Math.round(e.wid),h:Math.round(e.hgt||0),
      src:(e.gap||e.valve)?[Math.round((e.gap||e.valve)[0]),Math.round((e.gap||e.valve)[1])]:null,port:e.port?[Math.round(e.port[0]),Math.round(e.port[1])]:null}));
    v.bands[b.name]=meta;}
  v.fg={par:FG2.par,y:H-FG2.height+4,x0:-100,tiles:rkTiles(`v${vi}_fg`,FG2)};
  return v;}
// Fish: one sprite sheet per species, played through a clipped window on the Roku (a frame change is one translation:
// no image loads, so it runs at the full 30 fps without flicker). Blocks: 16 swim frames facing right, the same 16 mirrored
// (Roku can't mirror), and 16 frames of the 2.5D turn right -> left (played backwards for a left -> right turn).
// Roku's clip is a screen-aligned box around the rotated window, so the swim cells (the only ones shown tilted, up to
// TILT rad) get transparent gaps wide enough that a neighbour never shows inside that box. Each cell is cropped tight
// to the union of its block's frames; ax/ay is where the fish's centre sits in the cell.
const RK_TILT=.3;
function rkFishSheet(sp,vkey,scale){const f=new Fish(BANDS[2],sp,{x:0,y:0,dir:1,sz:1});f.asset=Object.assign({key:vkey},FISH_ASSETS[vkey]);
  const fk=Object.keys(window.FRONT_ASSETS||{}).filter(k=>FRONT_ASSETS[k].side==vkey&&FRONT[k]);f.front=fk[0]||null;
  const RFS=window.RK_FISH||{},shark=sp=='shark',sc=shark?(RFS.sharkScale||.72):(scale||1.15),base=PHOTO_LEN[sp]||SPECS[sp].len;f.L=base*sc;f.zd=0;f.pitch=0;f.prS=0;f.flash=0;
  const a=f.asset,ar=a.h/a.w,BW=Math.ceil(f.L*1.5),BH=Math.ceil(f.L*Math.max(ar*2.2,.6)),nS=shark?(RFS.sharkFrames||10):12,nT=shark?0:16;
  // render every frame into a big box, centre at (BW/2,BH/2)
  const RF=window.RK_FISH||{turn:'spine',swimAmp:.8};
  const draw=(i)=>{const c=mk(BW,BH),x=c.getContext('2d');if(i<nS){f.turnT=-1;f.dir=1;f.phase=i/nS*TAU;f.ampS=RF.swimAmp;}else{const k=(i-nS+.5)/nT;
      if(RF.turn=='squash')return rkSquashTurn(f,k,BW,BH);
      f.turnT=k;f.dir=1;f.phase=k*TAU*.7;f.ampS=.6;}
    drawPhotoFish(x,f,BW/2,BH/2);return c;};
  const swim=[...Array(nS)].map((_,i)=>draw(i)),turn=[...Array(nT)].map((_,i)=>draw(nS+i));
  const union=frames=>{let b=null;for(const c of frames){const q=rkBBox(c);if(!q)continue;b=b?[Math.min(b[0],q[0]),Math.min(b[1],q[1]),Math.max(b[2],q[2]),Math.max(b[3],q[3])]:q;}return b||[0,0,BW-1,BH-1];};
  const bs=union(swim),bt=nT?union(turn):null,cell=b=>({x0:Math.max(0,b[0]-2),y0:Math.max(0,b[1]-2),w:Math.min(BW,b[2]+3)-Math.max(0,b[0]-2),h:Math.min(BH,b[3]+3)-Math.max(0,b[1]-2)});
  const cs=cell(bs),ct=bt?cell(bt):null;
  // gap so a window rotated by up to RK_TILT never takes in its neighbour (preimage of its screen-aligned bounding box)
  const tilt=shark?.07:RK_TILT,C=Math.cos(tilt),S=Math.sin(tilt),Wa=cs.w*C+cs.h*S,Ha=cs.w*S+cs.h*C,gx=Math.ceil((Wa*C+Ha*S-cs.w)/2)+2,gy=Math.ceil((Wa*S+Ha*C-cs.h)/2)+2;
  // pack: rows of cells, max 2048 wide
  const items=[];for(let i=0;i<nS;i++)items.push({src:swim[i],c:cs,mir:0,gx,gy});for(let i=0;i<nS;i++)items.push({src:swim[i],c:cs,mir:1,gx,gy});for(let i=0;i<nT;i++)items.push({src:turn[i],c:ct,mir:0,gx:2,gy:2,turn:i==0});
  let X=0,Y=0,rowH=0,SW=0;const cells=[];
  for(const it of items){const w=it.c.w+it.gx,h=it.c.h+it.gy;
    // turn cells (shown untilted, so packed tight) start on their own row, a full swim gap below the last swim row:
    // a tilted swim window's clip box must never reach into a turn frame (it showed as a flickering corner)
    if(it.turn){if(X>0){X=0;Y+=rowH;rowH=0;}Y+=Math.ceil(gy/2);}
    if(X+w>2048){X=0;Y+=rowH;rowH=0;}it.x=X+Math.floor(it.gx/2);it.y=Y+Math.floor(it.gy/2);X+=w;rowH=Math.max(rowH,h);SW=Math.max(SW,X);}
  const SH=Y+rowH,cv=mk(SW,SH),x=cv.getContext('2d');
  for(const it of items){const c=it.c;x.save();if(it.mir){x.translate(it.x+c.w,it.y);x.scale(-1,1);}else x.translate(it.x,it.y);x.drawImage(it.src,c.x0,c.y0,c.w,c.h,0,0,c.w,c.h);x.restore();
    const ax=BW/2-c.x0;cells.push([it.x,it.y,c.w,c.h,Math.round(it.mir?c.w-ax:ax),Math.round(BH/2-c.y0)]);}
  if(SW>2048||SH>2048)rkLog(`WARNING sheet ${sp} ${SW}x${SH}`);
  const name=`fish_${sp}.png`;rkPNG(name,cv);rkLog(`fish ${sp}: ${SW}x${SH} = ${(SW*SH*4/1048576).toFixed(1)} MB`);
  const m=Object.assign({},MOTION.default,MOTION[sp]||{});
  return{sheet:name,sw:SW,sh:SH,cells,nS,nT,bakedL:f.L,L:base,speed:SPECS[sp].speed,beh:SPECS[sp].beh,gait:m.gait,turn:m.turn,beat:m.beat,mb:+(SW*SH*4/1048576).toFixed(2)};}
// Turn without the fold (clear look): the browser turns the head ahead of the tail, so mid-turn the body folds at a
// hinge, which shows as a hard vertical cut. Here the whole side view narrows smoothly (cos of the heading) as the fish
// swings round to face us, never thinner than ~22%, then widens again facing the other way. The two facings swap with
// a short cross-fade at the narrow point, which is a little taller (nearer) and darker (we're seeing its back edge-on).
// (The yellow tang's 'head-on' photo is really a 3/4 view, much wider than the narrowed body; fading it in made a
// different-looking fish pop in for two frames, so this turn doesn't use it.)
function rkSquashTurn(f,k,BW,BH){const sm=x=>x<=0?0:x>=1?1:x*x*(3-2*x);
  const side=mk(BW,BH);f.turnT=-1;f.dir=1;f.phase=k*TAU*.7;f.ampS=.5;drawPhotoFish(side.getContext('2d'),f,BW/2,BH/2);
  // body in vertical strips, each foreshortened by its own heading: the head (right) swings round a little ahead of the
  // tail, so the body curves through the turn. Widths use |cos| (never under 20%) and the facing flips for the whole fish
  // at once, so there's no fold. Strips nearer the camera (the head as it comes round) are drawn slightly taller.
  const L=f.L,NS=40,sw=BW/NS,thm=Math.PI*sm(k),cm=Math.cos(thm),edge=1-Math.abs(cm);
  const strips=[];let acc=0;
  for(let i=0;i<NS;i++){const s0=(i+.5)*sw-BW/2,q=clamp((s0+.55*L)/L,0,1),th=Math.PI*sm(clamp((k-.5)*1.3+.5+(q-.5)*.4,0,1)),w=Math.max(.2,Math.abs(Math.cos(th)))*sw;
    strips.push({i,x:acc,w,vy:1+.07*Math.sin(th)*q});acc+=w;}
  const off=BW/2-strips[NS>>1].x,R=mk(BW,BH),rx=R.getContext('2d');
  for(const t of strips){const hh=BH*t.vy;rx.drawImage(side,t.i*sw,0,sw,BH,off+t.x,BH/2-hh/2,t.w+.7,hh);}
  const c=mk(BW,BH),x=c.getContext('2d'),wr=clamp((cm+.05)/.1,0,1);// wr: weight of the right-facing view (a blend only in the last few degrees: wider, it showed as a double image)
  const put=(mir,a)=>{x.save();x.globalAlpha=a;if(mir){x.translate(BW,0);x.scale(-1,1);}x.drawImage(R,0,0);x.restore();};
  if(wr>=.5){put(false,1);if(wr<1)put(true,1-wr);}else{put(true,1);if(wr>0)put(false,wr);}
  // rounded shading while it's narrow: the side toward the sun (upper left) lit, the far side in shadow
  if(edge>.05){const b=rkBBox(c);if(b){const g=x.createLinearGradient(b[0],0,b[2],0);g.addColorStop(0,`rgba(255,248,232,${.3*edge})`);g.addColorStop(.45,'rgba(255,248,232,0)');
      g.addColorStop(.55,'rgba(0,12,20,0)');g.addColorStop(1,`rgba(0,12,20,${.42*edge})`);x.globalCompositeOperation='source-atop';x.fillStyle=g;x.fillRect(0,0,BW,BH);
      x.fillStyle=`rgba(0,12,20,${.14*edge*edge})`;x.fillRect(0,0,BW,BH);x.globalCompositeOperation='source-over';}}
  side.width=R.width=0;return c;}
// one PNG per frame: <pre><i>.png. With mirror, frames N..2N-1 are the left-facing copies: Roku can't mirror a sprite
// (a negative scale is ignored, or turns the sprite upside down once it's rotated), so they're baked.
// crop: render every frame first, then cut them all to the union of their content (horizontally symmetric about the
// centre, so the mirrored frames use the same box): the gliders' frames were ~28% empty, and on the Roku every pixel of
// a frame costs load time & upload when it's shown. Returns cy = where the original centre is in the cropped frame.
const RK_LOOK_DEFAULT={};
function rkFramesCropped(pre,N,fw,fh,draw,mirror){const fr=[];
  for(let i=0;i<N;i++){const c=mk(fw,fh),x=c.getContext('2d');x.save();draw(x,i,0,0);x.restore();fr.push(c);}
  let b=null;for(const c of fr){const q=rkBBox(c);if(q)b=b?[Math.min(b[0],q[0]),Math.min(b[1],q[1]),Math.max(b[2],q[2]),Math.max(b[3],q[3])]:q;}
  const x0=Math.max(0,Math.min(b[0],fw-1-b[2])-2),y0=Math.max(0,b[1]-2),y1=Math.min(fh,b[3]+3),W2=fw-2*x0,H2=y1-y0,o=mk(W2,H2),ox=o.getContext('2d');
  const out=(name,src,mir)=>{ox.setTransform(1,0,0,1,0,0);ox.clearRect(0,0,W2,H2);if(mir)ox.setTransform(-1,0,0,1,W2,0);ox.drawImage(src,x0,y0,W2,H2,0,0,W2,H2);rkPNG(name,o);};
  fr.forEach((c,i)=>{out(`${pre}${i}.png`,c,false);if(mirror)out(`${pre}${i+N}.png`,c,true);c.width=0;});
  return{pre,fw:W2,fh:H2,cy:Math.round(fh/2-y0),n:mirror?N*2:N,half:N,mir:!!mirror};}
function rkFrames(pre,N,fw,fh,draw,mirror){const cv=mk(fw,fh),x=cv.getContext('2d'),M=mk(fw,fh),mx=M.getContext('2d');
  for(let i=0;i<N;i++){x.clearRect(0,0,fw,fh);x.save();draw(x,i,0,0);x.restore();rkPNG(`${pre}${i}.png`,cv);
    if(mirror){mx.setTransform(1,0,0,1,0,0);mx.clearRect(0,0,fw,fh);mx.setTransform(-1,0,0,1,fw,0);mx.drawImage(cv,0,0);rkPNG(`${pre}${i+N}.png`,M);}}
  return{pre,fw,fh,n:mirror?N*2:N,half:N,mir:!!mirror};}
function rkGlider(key,L,N){const im=FXI[key];if(!im)return null;const g=new Glider(BANDS[2],key,1,0);g.L=L;g.vy=0;const h=im.height*L/im.width,fw=Math.ceil(L*1.12),fh=Math.ceil(h*1.3)+4;
  const r=((window.RK_LOOK||RK_LOOK_DEFAULT).cropGliders?rkFramesCropped:rkFrames)(`gl_${key}_`,N,fw,fh,(x,i,cx,cy)=>{g.ph=i/N*TAU;g.draw(x,cx+fw/2,cy+fh/2);},true);return Object.assign(r,{kind:g.kind,L});}
function rkCrawler(key){const im=FXI[key];if(!im)return null;const T0=T,cr=new Crawler(BANDS[2],key);cr.gone=false;cr.w=100;cr.tilt=0;cr.dir=1;cr.faceS=1;cr.x=0;cr.noShadow=true;
  const h=im.height*cr.w/im.width,fw=Math.ceil(cr.w*1.35),fh=Math.ceil(h*1.3)+10,NW=8,NP=6;
  const r=rkFrames(`cr_${key}_`,NW+NP,fw,fh,(x,i)=>{if(i<NW){cr.speed=20;cr.ph=i/NW*TAU/2.2;T=T0;}else{cr.speed=0;cr.ph=0;T=(i-NW)/NP*TAU/2.3;}cr.draw(x,fw/2,fh-6);},CRAWL[key].kind!='crab');
  // the contact shadow is a separate, steady sprite under the frames: baked into every frame, it doubled up while the
  // Roku cross-fades two frames and pulsed with each step. Ellipse centre & radii in frame pixels (cr_shadow.png)
  const rw=cr.w*.4;
  T=T0;return Object.assign(r,{nW:NW,nP:NP,w:cr.w,ay:fh-6,kind:CRAWL[key].kind,wr:CRAWL[key].w,shadow:[Math.round(fw/2),Math.round(fh-6-h*.12),Math.round(rw),Math.round(rw*.3)]});}
// fish shadow on the reef: very soft (a long, gentle falloff with no defined rim), wider than the crab's
function rkFishShadow(){const w=256,h=72,c=mk(w,h),x=c.getContext('2d'),g=x.createRadialGradient(0,0,0,0,0,1);
  for(const[t,a]of[[0,.8],[.2,.66],[.4,.42],[.6,.2],[.8,.06],[1,0]])g.addColorStop(t,`rgba(0,10,18,${a})`);
  x.translate(w/2,h/2);x.scale(w/2,h/2);x.fillStyle=g;x.fillRect(-1,-1,2,2);rkPNG('fish_shadow.png',c);}
function rkCrawlerShadow(){const w=128,h=40,c=mk(w,h),x=c.getContext('2d'),g=x.createRadialGradient(0,0,0,0,0,1);
  g.addColorStop(0,'rgba(0,8,14,.5)');g.addColorStop(.55,'rgba(0,8,14,.22)');g.addColorStop(1,'rgba(0,8,14,0)');
  x.translate(w/2,h/2);x.scale(w/2,h/2);x.fillStyle=g;x.fillRect(-1,-1,2,2);rkPNG('cr_shadow.png',c);}
function rkOcto(){const ks=OCTO.filter(k=>FXI[k]);if(!ks.length)return null;const key=ks[0],T0=T,o=new Octopus(BANDS[2]);o.key=key;o.w=240;o.dir=1;o.face0=1;o.x=0;o.off=0;o.jy=0;o.jetK=0;o.camo=0;o.chroma=0;o.tilt=0;o.ink=[];o.b={top:()=>0};
  const im=FXI[key],k=o.w/im.width,fw=Math.ceil(o.w*1.5),fh=Math.ceil(im.height*k*1.45),NC=8,NR=6;
  const r=rkFrames(`octo_`,NC+NR,fw,fh,(x,i)=>{if(i<NC){o.state='crawl';o.cyc=i/NC*TAU;o.ph=0;o.bph=0;T=T0;}else{const u=(i-NC)/NR;o.state='rest';o.t=1;o.dur=99;o.cyc=0;o.bph=u*TAU;o.ph=u*2.2;T=T0+u*2.4;}
    o.draw(x,fw/2,fh*.82);});
  T=T0;return Object.assign(r,{nC:NC,nR:NR,w:o.w,ay:Math.round(fh*.82)});}
// solid (clear look): the browser glows jellies with a screen blend; on the Roku they're plain alpha, where the photo's
// own transparency (at most 68-90% opaque) made them washed-out and see-through. So: the strip gaps the slice renderer
// leaves (thin horizontal stripes) filled from the rows above & below, the alpha raised so the bell reads as solid, and
// the colour lifted a little toward the browser's glow
function rkJellySolid(x,fw,fh,key){const c=x.canvas,T2=mk(fw,fh),t=T2.getContext('2d');t.drawImage(c,0,0);
  t.globalCompositeOperation='destination-over';t.globalAlpha=.9;t.drawImage(c,0,1);t.drawImage(c,0,-1);t.globalAlpha=1;t.globalCompositeOperation='source-over';
  const im=t.getImageData(0,0,fw,fh),d=im.data,ka=key=='jelly_gold'?1.55:1.4;
  for(let i=0;i<d.length;i+=4){if(!d[i+3])continue;d[i+3]=Math.min(255,d[i+3]*ka);}
  t.putImageData(im,0,0);t.globalCompositeOperation='source-atop';if(key=='jelly_gold'){t.fillStyle='rgba(255,236,190,.12)';t.fillRect(0,0,fw,fh);}
  else{// moon jelly: milky white, not the photo's tan (desaturated on a copy cut back to its shape: a blend mode would
    // also paint the empty pixels), lifted with a cool white that the warm colour grade brings back to neutral
    const U=mk(fw,fh),u=U.getContext('2d');u.drawImage(T2,0,0);u.globalCompositeOperation='saturation';u.fillStyle='rgba(128,128,128,.7)';u.fillRect(0,0,fw,fh);
    u.globalCompositeOperation='destination-in';u.drawImage(T2,0,0);t.globalCompositeOperation='copy';t.drawImage(U,0,0);U.width=0;
    t.globalCompositeOperation='source-atop';t.fillStyle='rgba(215,235,255,.45)';t.fillRect(0,0,fw,fh);}
  x.clearRect(0,0,fw,fh);x.drawImage(T2,0,0);T2.width=0;}
function rkJelly(key,N,solid){if(!FXI[key])return null;const j=new Jelly(BANDS[2],0,0);j.key=key;j.r=40;j.vx=0;const im=FXI[key],w=j.r*3.4,h=im.height*w/im.width,fw=Math.ceil(w*1.4),fh=Math.ceil(h*1.3)+4;
  const r=rkFrames(`jelly_${key}_`,N,fw,fh,(x,i,cx,cy)=>{j.ph=i/N*TAU;drawJellyPhoto(x,j,cx+fw/2,cy+h*.42);if(solid){x.save();x.setTransform(1,0,0,1,0,0);rkJellySolid(x,fw,fh,key);x.restore();}});
  // vertical thrust per frame (jellyPulse) so the Roku moves the bell in step with its stroke
  r.thrust=[...Array(N)].map((_,i)=>+Math.max(0,-jellyPulse(i/N*TAU)).toFixed(3));return Object.assign(r,{w,r:j.r});}
function rkFx(){const fx={};
  rkPNG('bubble.png',BUB||(BUB=bubbleSprite()));fx.bubble={uri:'bubble.png',w:64};
  rkPNG('ray.png',RAY);fx.ray={uri:'ray.png',w:256,h:1024};
  // caustics: the browser's rippling light net (two copies drifting apart shimmer where they cross), as one texture that
  // tiles horizontally every 512 px. It fades in from the top (open water above the reef stays clear), is strongest on
  // the upper reef and weaker toward the sand, like light that has come through more water
  // (the fade-in at the top is kept short: on this fill-rate-bound TV every transparent pixel of a layer still costs)
  if((window.RK_LOOK||{}).caustics){const C=mk(1024,640),x=C.getContext('2d');for(const[cx,cy]of[[0,0],[512,0],[0,512],[512,512]])x.drawImage(caustic,cx,cy);
   const g=x.createLinearGradient(0,0,0,640);g.addColorStop(0,'rgba(0,0,0,0)');g.addColorStop(.18,'rgba(0,0,0,1)');g.addColorStop(.6,'rgba(0,0,0,.8)');g.addColorStop(1,'rgba(0,0,0,.4)');
   x.globalCompositeOperation='destination-in';x.fillStyle=g;x.fillRect(0,0,1024,640);rkPNG('caustic.png',C);fx.caustic={uri:'caustic.png',w:1024,h:640,period:512};C.width=0;}
  // surface shimmer strip: tileable horizontally every 1024 px, fading out downward
  {const S=mk(1024,140),x=S.getContext('2d'),pat=x.createPattern(causticSoft,'repeat');for(const[kx,ky,al]of[[1,.3,.8],[2,.22,.6]]){x.save();x.globalAlpha=al;x.scale(kx,ky);x.fillStyle=pat;x.fillRect(0,0,1024/kx,140/ky);x.restore();}
   x.globalAlpha=1;x.globalCompositeOperation='destination-in';const g=x.createLinearGradient(0,0,0,140);g.addColorStop(0,'rgba(0,0,0,.9)');g.addColorStop(.35,'rgba(0,0,0,.45)');g.addColorStop(1,'rgba(0,0,0,0)');x.fillStyle=g;x.fillRect(0,0,1024,140);
   rkPNG('surface.png',S);fx.surface={uri:'surface.png',w:1024,h:140};}
  // marine snow: a soft mote sprite; the Roku scatters ~45 small copies (a full-screen alpha layer costs too much fill)
  {const S=mk(32,32),x=S.getContext('2d'),g=x.createRadialGradient(16,16,0,16,16,16);g.addColorStop(0,'rgba(225,245,255,.9)');g.addColorStop(.35,'rgba(225,245,255,.45)');g.addColorStop(1,'rgba(225,245,255,0)');x.fillStyle=g;x.fillRect(0,0,32,32);
   rkPNG('mote.png',S);fx.mote={uri:'mote.png',w:32};}
  // vignette: darkening that is exactly zero over the central rectangle and ramps up only inside the edge bands, so the Roku
  // can draw just the four bands (a full-screen alpha layer costs too much fill on small devices). Half res, shown at 2x.
  {const VW=960,VH=540,BX=140,BY=70,S=mk(VW,VH),x=S.getContext('2d'),id=x.createImageData(VW,VH),d=id.data;
   for(let y=0;y<VH;y++)for(let X=0;X<VW;X++){const a=Math.max(0,1-Math.min(X,VW-1-X)/BX),b=Math.max(0,1-Math.min(y,VH-1-y)/BY),k=Math.min(1,Math.hypot(a,b)),i=(y*VW+X)*4;
     d[i]=0;d[i+1]=10;d[i+2]=25;d[i+3]=Math.round(255*.5*Math.pow(k,1.7));}
   x.putImageData(id,0,0);
   fx.vignette=[];for(const[n,sx,sy,sw,sh]of[['vig_t',0,0,VW,BY],['vig_b',0,VH-BY,VW,BY],['vig_l',0,BY,BX,VH-2*BY],['vig_r',VW-BX,BY,BX,VH-2*BY]]){const t=mk(sw,sh);t.getContext('2d').drawImage(S,sx,sy,sw,sh,0,0,sw,sh);rkPNG(n+'.png',t);fx.vignette.push({uri:n+'.png',x:sx*2,y:sy*2,w:sw*2,h:sh*2});}}
  // sun glint on gold / glass: soft core with a 4-point flare
  {const S=mk(48,48),x=S.getContext('2d'),g=x.createRadialGradient(24,24,0,24,24,9);g.addColorStop(0,'rgba(255,250,225,1)');g.addColorStop(1,'rgba(255,250,225,0)');x.fillStyle=g;x.fillRect(0,0,48,48);
   x.strokeStyle='rgba(255,250,230,.75)';x.lineWidth=1.2;x.beginPath();x.moveTo(2,24);x.lineTo(46,24);x.moveTo(24,6);x.lineTo(24,42);x.stroke();rkPNG('glint.png',S);fx.glint={uri:'glint.png',w:48};}
  {const S=mk(64,64),x=S.getContext('2d');for(let i=0;i<14;i++){x.fillStyle=`rgba(225,215,190,${rr(.3,.8)})`;x.fillRect(rr(0,62),rr(0,62),rr(1,2.2),rr(1,2.2));}rkPNG('silt.png',S);fx.silt={uri:'silt.png',w:64};}
  return fx;}
function bakeRoku(){try{
  // zoom: every band's scale is raised, so corals, rock, structures and creatures are generated larger at full resolution
  const Z=+(qs.get('zoom')||1.25);if(!BANDS.zoomed){for(const b of BANDS)b.scale*=Z;BANDS.zoomed=Z;}
  if(qs.has('scan')){for(const sd of qs.get('scan').split(',').map(Number)){SEED=sd;build();rkLog(`seed ${sd}: `+BANDS.map(b=>(b.eggs||[]).map(e=>e.kind).join('+')||'-').join(' / '));}
    const x=new XMLHttpRequest();x.open('POST','/__done',false);x.send('1');return;}
  const seeds=(qs.get('seeds')||'7311').split(',').map(Number),meta={W,H,PAN,zoom:Z,warm:RK_WARM,variants:[],fish:{},gliders:{},jellies:{},fx:{},
    // the Roku's flat colours, graded like the images: cover = the load/reef-change cover and splash, water = behind everything
    colors:{cover:rkHex('#062a44'),water:rkHex('#0a4f7e'),dim:rkHex('#03182a')}};
  seeds.forEach((sd,vi)=>{SEED=sd;build();rkLog(`variant ${vi} seed ${sd}: eggs `+BANDS.map(b=>(b.eggs||[]).map(e=>e.kind).join('+')).join(' / '));meta.variants.push(rkVariant(vi));
    if(vi==0){for(let i=0;i<240;i++)update(1/30);render();
      // the splash is plain cover colour: launch goes splash -> cover -> reef fading in, with no jump in between
      {const S=mk(W,H),sx=S.getContext('2d');sx.fillStyle='#062a44';sx.fillRect(0,0,W,H);rkJPG('splash_fhd.jpg',S,.9);S.width=0;}
      for(const[n,w,h]of[['icon_fhd.png',540,405],['icon_hd.png',290,218]]){const I=mk(w,h),ix=I.getContext('2d'),sw=H*w/h;ix.drawImage(cv,(W-sw)/2,0,sw,H,0,0,w,h);ix.fillStyle='rgba(0,20,40,.35)';ix.fillRect(0,h*.74,w,h*.26);
        ix.fillStyle='#e8f8ff';ix.font=`600 ${Math.round(h*.13)}px Helvetica, Arial, sans-serif`;ix.textAlign='center';ix.fillText('Roku Reef',w/2,h*.92);rkPNG(n,I);}}});
  // one photo variant per species (texture memory on small Rokus is the limit)
  // the largest sheets (grouper, triggerfish, parrotfish, lionfish) are left out on the Roku: texture memory is the limit
  // the Roku's share of the look preset (poc/index.html LOOKS): which solo species, how big, how many fish, camera, vignette
  const RL={reef:{solo:null,soloScale:1.15,vignette:true,panSpeed:1,column:false,depth:0,
      pop:{near:{school:[9,12],cloud:[5,7],solo:5,soloSz:[.82,1.15]},mid:{school:[8,11],cloud:[0,0],solo:5,soloSz:[.82,1.15]}}},
    clear:{solo:['queenangel','idol','bluetang','yellowtang','butterfly'],soloScale:1.7,vignette:false,panSpeed:.4,column:true,depth:.17,caustics:false,
      // which photo to use where a species has several: clown_a has a strong green-cyan cast (its white stripes are mint)
      photo:{clown:'clown_b'},
      // shark: 16 tail frames (10 gave ~5 poses a second) cross-faded on the TV; baked a little smaller and shown smaller
      sharkFrames:16,sharkScale:.66,sharkSz:[.74,.94],sharkBlend:true,
      // the spiny lobster photo is head-on: two long antennae in a V over splayed legs, which reads as a spider
      crawlers:['crab_a','crab_b','hermit_a','shrimp_a'],glN:{turtle:36,ray:36},cropGliders:true,jellyN:24,jellySolid:true,jellyOp:1,turn:'squash',swimAmp:1.15,fishShadows:true,
      pop:{near:{school:[6,8],cloud:[4,6],solo:4,soloSz:[1.15,1.4]},mid:{school:[5,7],cloud:[0,0],solo:2,soloSz:[1,1.2]}}}}[LOOK.name];
  meta.look=Object.assign({name:LOOK.name},RL);
  window.RK_FISH={turn:RL.turn||'spine',swimAmp:RL.swimAmp||.8,sharkFrames:RL.sharkFrames,sharkScale:RL.sharkScale};window.RK_LOOK=RL;
  const species=[...new Set([...(RL.solo||Object.keys(SOLO_W)),'gramma','clown','anthias','chromis','shark'])].filter(k=>!['grouper','trigger','parrot','lion'].includes(k));
  for(const sp of species){const ph=(PHOTO[sp]||[]).filter(k=>IMG[k]);if(!ph.length)continue;const pref=(RL.photo||{})[sp];if(pref&&ph.includes(pref))ph.unshift(pref);meta.fish[sp]=rkFishSheet(sp,ph[0],RL.solo&&RL.solo.includes(sp)?RL.soloScale:1.15);}
  meta.solo=Object.fromEntries(Object.entries(SOLO_W).filter(([k])=>meta.fish[k]&&(!RL.solo||RL.solo.includes(k))));
  // frames per stroke cycle: each is its own PNG loaded as it's needed (only two per creature in memory at a time), so
  // more frames cost package space, not texture memory. 12 left each pose on screen ~0.5 s, cross-fading into the next
  const GN=RL.glN||{turtle:12,ray:12},JN=RL.jellyN||12;
  for(const[k,L]of[['turtle_a',300],['turtle_b',300],['manta_a',400],['ray_a',320]]){const g=rkGlider(k,L,k.startsWith('turtle')?GN.turtle:GN.ray);if(g)meta.gliders[k]=g;}
  for(const k of['jelly_moon','jelly_gold']){const j=rkJelly(k,JN,RL.jellySolid);if(j)meta.jellies[k]=j;}
  rkCrawlerShadow();rkFishShadow();meta.crawlers={};for(const k of(RL.crawlers||['crab_a','crab_b','hermit_a','lobster_a','shrimp_a'])){const c=rkCrawler(k);if(c)meta.crawlers[k]=c;}
  meta.octo=rkOcto();
  meta.fx=rkFx();
  rkPost('meta.json',JSON.stringify(meta),'application/json');rkLog('meta written');
 }catch(e){rkLog('BAKE ERROR '+e.message+' '+e.stack);}
 const x=new XMLHttpRequest();x.open('POST','/__done',false);x.send('1');}
