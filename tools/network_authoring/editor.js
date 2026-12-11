(()=>{
"use strict";
const $=id=>document.getElementById(id), NS="http://www.w3.org/2000/svg";
const types={RLY:"Radio relay",GTE:"Gateway",WX:"Weather centre",OBS:"Scientific monitoring centre",RES:"Research station",LOG:"Logistics facility",CTL:"Control centre",MIL:"Military installation"};
const defaults={RLY:[true,true,0,true],GTE:[true,true,1,true],WX:[false,true,0,false],OBS:[false,true,0,false],RES:[true,true,1,false],LOG:[true,true,0,false],CTL:[true,true,1,true],MIL:[true,true,1,false]};
const clone=x=>JSON.parse(JSON.stringify(x));
let d, revision, token, saved, selected=null, tool="select", first=null, history=[], future=[], drag=null, busy=false;
let center=864;
const svg=$("map"), MAP_WIDTH=2880, GROUND_TOP=150, GROUND_BOTTOM=450, GROUND_HEIGHT=GROUND_BOTTOM-GROUND_TOP;
let dynamicLayer, coverageLayer;
const glyphs=new Map(), incident=new Map(), rings=new Map();
function remember(id, update){if(!incident.has(id))incident.set(id,[]);incident.get(id).push(update);}
function coords(line,a,b,ox=0,oy=0){for(const [key,value] of Object.entries({x1:a.x+ox,y1:a.y+oy,x2:b.x+ox,y2:b.y+oy}))line.setAttribute(key,value);}
function updateCoverage(){
  const show=$("coverage").checked, half=d.coverage_width/2, left=Math.max(0,center-half),right=Math.min(MAP_WIDTH,center+half);
  coverageLayer.replaceChildren();
  if(show){el("rect",{x:left,y:GROUND_TOP,width:right-left,height:GROUND_HEIGHT,fill:"#78b7df","fill-opacity":.13,stroke:"#78b7df","stroke-width":2,"stroke-dasharray":"8 6","pointer-events":"none"},coverageLayer);el("line",{x1:center,y1:GROUND_TOP,x2:center,y2:GROUND_BOTTOM,stroke:"#78b7df","stroke-opacity":.8,"pointer-events":"none"},coverageLayer);}
  updateCoverageMembership();
}
function updateCoverageMembership(){
  const show=$("coverage").checked, half=d.coverage_width/2, covered=d.nodes.filter(n=>n.sat_dishes>0&&Math.abs(n.x-center)<=half), ids=new Set(covered.map(n=>n.id));
  const summary=show?covered.length+" dish-equipped: "+(covered.map(n=>n.id).join(", ")||"none"):"";
  if($("covered").textContent!==summary)$("covered").textContent=summary;
  for(const [id,ring] of rings){const stroke=same(selected,{group:"nodes",id})?"#fff":first===id?"#f5d274":show&&ids.has(id)?"#80d5ac":"none";if(ring.getAttribute("stroke")!==stroke)ring.setAttribute("stroke",stroke);}
}
function el(tag, attrs={}, parent=svg){const n=document.createElementNS(NS,tag);for(const [k,v] of Object.entries(attrs))n.setAttribute(k,String(v));parent.append(n);return n;}
function txt(parent,x,y,value,attrs={}){const n=el("text",{x,y,...attrs},parent);n.textContent=value;return n;}
function node(id){return d.nodes.find(n=>n.id===id);}
function item(s=selected){return s&&d[s.group].find(n=>n.id===s.id);}
function allIDs(){return new Set([...d.nodes,...d.edges,...d.posts].map(n=>n.id));}
function nextID(prefix){let i=1, ids=allIDs();while(ids.has(prefix+"-"+String(i).padStart(2,"0")))i++;return prefix+"-"+String(i).padStart(2,"0");}
function showStatus(message,kind=""){ $("status").textContent=message;$("status").className=kind||"muted"; }
function record(before){if(JSON.stringify(before)===JSON.stringify(d))return;history.push(before);if(history.length>100)history.shift();future=[];refreshButtons();}
function change(fn){const before=clone(d);fn();record(before);render();}
function refreshButtons(){if(!d)return;$("dirty").textContent=JSON.stringify(d)===saved?"Saved":"Unsaved changes";$("undo").disabled=busy||!history.length;$("redo").disabled=busy||!future.length;$("save").disabled=busy;$("validate").disabled=busy;}
function choose(group,id){selected={group,id};render();}
function setTool(t){tool=t;first=null;render();}
function point(event){const p=svg.createSVGPoint();p.x=event.clientX;p.y=event.clientY;const q=p.matrixTransform(svg.getScreenCTM().inverse());return {x:Math.round(Math.max(0,Math.min(2880,q.x))*10)/10,y:Math.round(Math.max(GROUND_TOP,Math.min(GROUND_BOTTOM,q.y))*10)/10};}
function groupTarget(event){const target=event.target.closest("[data-group]");return target?{group:target.dataset.group,id:target.dataset.id}:null;}
function same(a,b){return !!a&&!!b&&a.group===b.group&&a.id===b.id;}
function drawMap(){
  // Retain the large terrain image across all edits and pointer updates.
  if(!dynamicLayer){
    el("image",{href:"/terrain.svg",x:0,y:0,width:2880,height:450,"pointer-events":"none"});
    coverageLayer=el("g",{"pointer-events":"none"});
    dynamicLayer=el("g");
  }
  dynamicLayer.replaceChildren();glyphs.clear();incident.clear();rings.clear();
  for(const p of d.posts){
    const a=node(p.parent);if(!a)continue;
    const line=el("line",{stroke:"#b9a2d8","stroke-width":1.5,"stroke-dasharray":"2 5","pointer-events":"none"},dynamicLayer);
    const update=()=>coords(line,a,p);update();remember(a.id,update);remember(p.id,update);
  }
  for(const e of d.edges){
    const a=node(e.a),b=node(e.b);if(!a||!b)continue;
    const g=el("g",{"data-group":"edges","data-id":e.id,class:"edge"},dynamicLayer);
    const chosen=same(selected,{group:"edges",id:e.id});
    const hit=el("line",{stroke:chosen?"#f9f0c2":"transparent","stroke-opacity":chosen?.5:0,"stroke-width":15},g);
    const bands=[];
    for(const band of ["vhf","hf"]){if(!e[band])continue;const line=el("line",{stroke:band==="hf"?"#e2b16d":"#80d5ac","stroke-width":2.5,"stroke-dasharray":band==="hf"?"8 6":"none","pointer-events":"none"},g);bands.push({line,off:e.hf&&e.vhf?(band==="hf"?4:-4):0});}
    const update=()=>{coords(hit,a,b);const dx=b.x-a.x,dy=b.y-a.y,len=Math.hypot(dx,dy)||1;for(const {line,off} of bands)coords(line,a,b,-dy/len*off,dx/len*off);};
    update();remember(a.id,update);remember(b.id,update);
  }
  for(const p of d.posts){const g=el("g",{"data-group":"posts","data-id":p.id,class:"glyph",transform:"translate("+p.x+" "+p.y+")"},dynamicLayer);glyphs.set(p.id,g);el("circle",{r:14,fill:"transparent",stroke:same(selected,{group:"posts",id:p.id})?"#fff":"none"},g);el("path",{d:"M0 -7 L7 0 0 7 -7 0 Z",fill:p.online?"#b9a2d8":"#574956",stroke:"#e2c7ee","stroke-width":1.4},g);txt(g,0,20,p.id,{"font-size":10,"text-anchor":"middle"});}
  for(const n of d.nodes){
    const isSelected=same(selected,{group:"nodes",id:n.id}),g=el("g",{"data-group":"nodes","data-id":n.id,class:"glyph"+(isSelected?" selected":""),transform:"translate("+n.x+" "+n.y+")"},dynamicLayer);glyphs.set(n.id,g);
    const color=n.initially_known?"#e3d6af":"#bc9dda";
    if(n.id==="MERIDIAN"){el("image",{href:"/station.svg",x:-33.333,y:-34.896,width:66.667,height:50},g);}
    else if(n.kind==="RLY"||n.kind==="GTE"){el("path",{d:"M0 -16 L15 12 -15 12 Z",fill:"#263943",stroke:color,"stroke-width":2},g);el("path",{d:"M0 -8 V8 M-6 2 H6",stroke:color,"stroke-width":1.5},g);}
    else if(n.kind==="WX"||n.kind==="OBS"){el("circle",{r:15,fill:"#263943",stroke:color,"stroke-width":2},g);txt(g,0,4,n.kind,{"font-size":10,"text-anchor":"middle"});}
    else{el("rect",{x:-15,y:-13,width:30,height:26,rx:3,fill:"#263943",stroke:color,"stroke-width":2},g);txt(g,0,4,n.kind,{"font-size":10,"text-anchor":"middle"});}
    rings.set(n.id,el("circle",{r:22,fill:"transparent",stroke:"none","stroke-width":2},g));
    if(n.sat_dishes>0&&n.id!=="MERIDIAN")el("path",{d:"M-7 -20 Q-7 -8 6 -12 L-7 -20 M0 -15 L7 -22",stroke:"#80bce0",fill:"none","stroke-width":1.5,"pointer-events":"none"},g);
    if(!n.online)txt(g,0,-29,"OFFLINE",{"font-size":9,"text-anchor":"middle"});
    txt(g,0,30,n.id,{"font-size":12,"font-weight":600,"text-anchor":"middle"});
  }
  updateCoverage();
}
function renderRegister(){
  const filter=$("filter").value.trim().toLowerCase(),r=$("register");r.replaceChildren();
  for(const group of ["nodes","posts","edges"]){for(const v of d[group]){
    const label=group==="edges"?v.id+" · "+v.a+" ↔ "+v.b:group==="posts"?v.id+" · "+v.parent:v.id+" · "+(v.name||types[v.kind]||v.kind);
    if(!label.toLowerCase().includes(filter)&&!(v.kind||"").toLowerCase().includes(filter))continue;
    const b=document.createElement("button");b.textContent=label;b.className=same(selected,{group,id:v.id})?"active":"";b.onclick=()=>{choose(group,v.id);focusItem(v);};r.append(b);
  }}
}
function focusItem(v){const x=v.x??((node(v.a)?.x??0)+(node(v.b)?.x??0))/2;const scale=svg.getBoundingClientRect().width/2880;$("scroll").scrollLeft=x*scale-$("scroll").clientWidth/2;}
function field(container,label,value,kind,fn,opts={}){
  const l=document.createElement("label");l.className=kind==="checkbox"?"":"field";const t=document.createElement("span");t.textContent=label;
  const input=document.createElement(kind==="textarea"?"textarea":kind==="select"?"select":"input");
  if(kind==="select"){for(const [v,name] of Object.entries(opts.options||{})){const o=document.createElement("option");o.value=v;o.textContent=name;input.append(o);}}
  else if(kind!=="textarea")input.type=kind;
  if(kind==="checkbox")input.checked=!!value;else input.value=value;
  if(opts.min!==undefined)input.min=opts.min;if(opts.max!==undefined)input.max=opts.max;if(opts.step!==undefined)input.step=opts.step;input.disabled=!!opts.disabled;
  input.onchange=()=>{if(kind==="number"&&(!input.checkValidity()||input.value==="")){input.value=value;return;}fn(kind==="checkbox"?input.checked:kind==="number"?Number(input.value):input.value);};
  if(kind==="checkbox")l.append(input,t);else l.append(t,input);container.append(l);
}
function action(container,label,fn,disabled=false){const b=document.createElement("button");b.textContent=label;b.onclick=fn;b.disabled=disabled;container.append(b);}
function props(){
  const p=$("properties");p.replaceChildren();const v=item();if(!v){p.textContent="Select an installation, post or link.";return;}
  const group=selected.group,fixed=v.id==="MERIDIAN";
  const update=(k,x)=>change(()=>{v[k]=x;});
  field(p,"ID",v.id,"text",x=>{x=x.trim().toUpperCase();if(!/^[A-Z][A-Z0-9_-]{0,63}$/.test(x)||(x!==v.id&&allIDs().has(x))){showStatus("Invalid or duplicate ID","error");render();return;}change(()=>{const old=v.id;v.id=x;selected.id=x;if(group==="nodes"){for(const e of d.edges){if(e.a===old)e.a=x;if(e.b===old)e.b=x;}for(const m of d.posts)if(m.parent===old)m.parent=x;}});},{disabled:fixed});
  if(group==="edges"){
    const label=document.createElement("p");label.textContent=v.a+" ↔ "+v.b;p.append(label);
    for(const band of ["hf","vhf"])field(p,band.toUpperCase(),v[band],"checkbox",x=>update(band,x),{disabled:!(node(v.a)?.[band]&&node(v.b)?.[band])&&!v[band]});
  }else{
    field(p,"Name",v.name,"text",x=>update("name",x));
    field(p,"Map X",v.x,"number",x=>update("x",x),{min:0,max:2880,step:.1,disabled:fixed});field(p,"Map Y",v.y,"number",x=>update("y",x),{min:GROUND_TOP,max:GROUND_BOTTOM,step:.1,disabled:fixed});
    if(group==="nodes"){
      field(p,"Category",v.kind,"select",x=>change(()=>{if(!["WX","OBS"].includes(x)&&d.posts.some(m=>m.parent===v.id)){showStatus("Remove or reassign monitoring posts before changing category","error");return;}v.kind=x;if(x==="RLY")v.sat_dishes=0;if(x==="GTE")v.sat_dishes=Math.max(1,v.sat_dishes);if(["RLY","GTE"].includes(x))v.forwarding=true;}),{options:fixed?{MERIDIAN:"Meridian"}:types,disabled:fixed});
      for(const band of ["hf","vhf"])field(p,band.toUpperCase(),v[band],"checkbox",x=>update(band,x),{disabled:fixed});
      field(p,"SAT dishes",v.sat_dishes,"number",x=>update("sat_dishes",x),{min:v.kind==="GTE"?1:0,max:16,step:1,disabled:fixed||v.kind==="RLY"});
      field(p,"Forwarding",v.forwarding,"checkbox",x=>update("forwarding",x),{disabled:fixed||["RLY","GTE"].includes(v.kind)});
      field(p,"Initially known",v.initially_known,"checkbox",x=>update("initially_known",x),{disabled:fixed});
      if(["WX","OBS"].includes(v.kind))action(p,"Add monitoring post",()=>setTool("post"));
    }else{
      field(p,"Parent",v.parent,"select",x=>update("parent",x),{options:Object.fromEntries(d.nodes.filter(n=>["WX","OBS"].includes(n.kind)).map(n=>[n.id,n.id+" · "+n.name]))});
    }
    field(p,"Initially online",v.online,"checkbox",x=>update("online",x),{disabled:fixed});
  }
  field(p,"Author notes",v.notes,"textarea",x=>update("notes",x));
  action(p,"Delete",()=>{if(fixed)return;const connected=group==="nodes"?d.edges.filter(e=>e.a===v.id||e.b===v.id).length+d.posts.filter(m=>m.parent===v.id).length:0;if(!confirm("Delete "+v.id+(connected?" and "+connected+" dependent objects":"")+"?"))return;change(()=>{d[group]=d[group].filter(n=>n.id!==v.id);if(group==="nodes"){d.edges=d.edges.filter(e=>e.a!==v.id&&e.b!==v.id);d.posts=d.posts.filter(m=>m.parent!==v.id);}selected=null;});},fixed);
}
function render(){
  if(!d)return;if(selected&&!item())selected=null;
  drawMap();renderRegister();props();refreshButtons();
  $("width").value=d.coverage_width;
  for(const [id,t] of [["add","add"],["connect","connect"],["post","post"]])$(id).classList.toggle("active",tool===t);
  $("hint").textContent=tool==="add"?"Click terrain to place "+$("kind").value:tool==="connect"?(first?"Select second installation":"Select first installation"):tool==="post"?"Click terrain to place a post for the selected centre":"Click to select · drag an installation to move · scroll or zoom to navigate";
}
svg.addEventListener("pointerdown",e=>{
  if(!d||busy||e.button!==0)return;const target=groupTarget(e),p=point(e);
  if(tool==="add"){
    const kind=$("kind").value,[hf,vhf,sat_dishes,forwarding]=defaults[kind],id=nextID(kind);
    change(()=>{d.nodes.push({id,kind,name:"",...p,hf,vhf,sat_dishes,forwarding,initially_known:kind!=="MIL",online:true,notes:""});selected={group:"nodes",id};tool="select";});return;
  }
  if(tool==="post"){
    const parent=item();if(selected?.group!=="nodes"||!["WX","OBS"].includes(parent?.kind)){showStatus("Select a WX or OBS centre first","error");setTool("select");return;}
    const id=nextID(parent.id+"-P");change(()=>{d.posts.push({id,parent:parent.id,name:"",...p,online:true,notes:""});selected={group:"posts",id};tool="select";});return;
  }
  if(tool==="connect"){
    if(target?.group!=="nodes")return;
    if(!first){first=target.id;render();return;}
    if(first===target.id){first=null;render();return;}
    const a=node(first),b=node(target.id),existing=d.edges.find(x=>(x.a===a.id&&x.b===b.id)||(x.a===b.id&&x.b===a.id));
    if(existing){tool="select";first=null;choose("edges",existing.id);return;}
    const hf=a.hf&&b.hf,vhf=a.vhf&&b.vhf;if(!hf&&!vhf){showStatus("No common HF/VHF capability","error");first=null;render();return;}
    const id=nextID("T");change(()=>{d.edges.push({id,a:a.id,b:b.id,hf,vhf,notes:""});selected={group:"edges",id};tool="select";first=null;});return;
  }
  if(!target){selected=null;render();return;}
  selected=target;
  const v=item();if(target.group!=="edges"&&v.id!=="MERIDIAN"){drag={pointer:e.pointerId,before:clone(d),v,dx:v.x-p.x,dy:v.y-p.y,frame:0,pending:null};svg.setPointerCapture(e.pointerId);}
  render();
});
function applyDrag(active){
  if(!active.pending)return;
  const p=active.pending;active.pending=null;const v=active.v;
  const x=Math.round(Math.max(0,Math.min(MAP_WIDTH,p.x+active.dx))*10)/10,y=Math.round(Math.max(GROUND_TOP,Math.min(GROUND_BOTTOM,p.y+active.dy))*10)/10;
  if(x===v.x&&y===v.y)return;
  v.x=x;v.y=y;glyphs.get(v.id)?.setAttribute("transform","translate("+x+" "+y+")");
  for(const update of incident.get(v.id)||[])update();
  if(v.sat_dishes>0)updateCoverageMembership();
}
svg.addEventListener("pointermove",e=>{
  if(!drag||drag.pointer!==e.pointerId)return;
  const active=drag;active.pending=point(e);
  if(!active.frame)active.frame=requestAnimationFrame(()=>{active.frame=0;if(drag===active)applyDrag(active);});
});
function endDrag(e,cancel=false){
  if(!drag||drag.pointer!==e.pointerId)return;
  const active=drag;cancelAnimationFrame(active.frame);
  if(!cancel)applyDrag(active);
  drag=null;if(cancel)d=active.before;else record(active.before);render();
}
svg.addEventListener("pointerup",e=>endDrag(e));svg.addEventListener("pointercancel",e=>endDrag(e,true));svg.addEventListener("lostpointercapture",e=>endDrag(e,true));
function setZoom(z){const old=svg.getBoundingClientRect().width||2880;const anchor=($("scroll").scrollLeft+$("scroll").clientWidth/2)/old;svg.style.width=(2880*z)+"px";svg.style.height=(GROUND_HEIGHT*z)+"px";$("zoom").value=z;$("scroll").scrollLeft=anchor*2880*z-$("scroll").clientWidth/2;}
$("zoom").oninput=()=>setZoom(Number($("zoom").value));$("fit").onclick=()=>setZoom($("scroll").clientWidth/2880);$("recenter").onclick=()=>focusItem(node("MERIDIAN"));
$("kind").onchange=render;$("add").onclick=()=>setTool("add");$("connect").onclick=()=>setTool("connect");$("cancel").onclick=()=>setTool("select");
$("post").onclick=()=>{if(selected?.group!=="nodes"||!["WX","OBS"].includes(item()?.kind)){showStatus("Select a WX or OBS centre first","error");return;}setTool("post");};
$("filter").oninput=renderRegister;$("coverage").onchange=updateCoverage;$("center").oninput=()=>{center=Number($("center").value);updateCoverage();};
$("width").onchange=()=>{const v=Number($("width").value);if(v>=1&&v<=2880)change(()=>{d.coverage_width=v;});else render();};
function undo(){if(!history.length||busy||drag)return;future.push(clone(d));d=history.pop();tool="select";first=null;selected=null;render();}
function redo(){if(!future.length||busy||drag)return;history.push(clone(d));d=future.pop();tool="select";first=null;selected=null;render();}
$("undo").onclick=undo;$("redo").onclick=redo;
document.addEventListener("keydown",e=>{if(e.key==="Escape"){setTool("select");return;}if(e.target.matches("input,textarea,select")||!(e.ctrlKey||e.metaKey))return;if(e.key.toLowerCase()==="z"){e.preventDefault();e.shiftKey?redo():undo();}if(e.key.toLowerCase()==="y"){e.preventDefault();redo();}});
window.addEventListener("beforeunload",e=>{if(d&&JSON.stringify(d)!==saved){e.preventDefault();e.returnValue="";}});
async function request(save){
  if(busy||drag)return;busy=true;refreshButtons();const snapshot=clone(d);try{
    const r=await fetch(save?"/api/save":"/api/validate",{method:"POST",headers:{"Content-Type":"application/json","X-Editor-Token":token},body:JSON.stringify({draft:snapshot,revision})});const result=await r.json();if(!r.ok)throw Error(result.error||"Request failed");
    if(save){revision=result.revision;saved=JSON.stringify(snapshot);}
    const errors=result.errors||[], warnings=result.warnings||[];
    showStatus([save?"Saved tools/network_authoring/network.json":errors.length?"Validation failed":"Validation passed",...errors.map(x=>"ERROR: "+x),...warnings.map(x=>"WARNING: "+x)].join("\n"),errors.length?"error":"ok");
  }catch(e){showStatus(e.message,"error");}finally{busy=false;refreshButtons();}
}
$("save").onclick=()=>request(true);$("validate").onclick=()=>request(false);
let ready=false;
function startupError(message){
  const banner=$("startup");banner.hidden=false;banner.textContent=message;
  document.querySelectorAll("header, body > nav, main").forEach(n=>n.inert=true);
  showStatus(message,"error");
}
function loadArtwork(path){
  return new Promise((resolve,reject)=>{
    const image=new Image();
    const timeout=setTimeout(()=>reject(Error("Timed out loading "+path)),10000);
    image.onload=()=>{clearTimeout(timeout);resolve();};
    image.onerror=()=>{clearTimeout(timeout);reject(Error("Could not load "+path));};
    image.src=path;
  });
}
window.addEventListener("error",event=>{
  if(!ready)startupError("Editor startup error: "+(event.message||"Resource failed to load")+"\nLaunch using Network Editor.bat.");
});
async function init(){
  if(location.protocol==="file:"){
    startupError("This HTML file was opened directly from disk. Close this tab and double-click Network Editor.bat in the repository root. The local server must remain open.");
    return;
  }
  try{
    const response=await fetch("/api/state",{signal:AbortSignal.timeout(10000)});
    const data=await response.json();if(!response.ok)throw Error(data.error||"HTTP "+response.status);
    if(!data.draft||!Array.isArray(data.draft.nodes)||!Array.isArray(data.draft.edges)||!Array.isArray(data.draft.posts)||!data.revision||!data.token)throw Error("Invalid network draft response");
    await Promise.all([loadArtwork("/terrain.svg"),loadArtwork("/station.svg")]);
    d=data.draft;revision=data.revision;token=data.token;saved=JSON.stringify(d);
    for(const [id,name] of Object.entries(types)){const o=document.createElement("option");o.value=id;o.textContent=id+" — "+name;$("kind").append(o);}
    render();setZoom(Math.min(2.5,Math.max(1,($("scroll").clientHeight-18)/GROUND_HEIGHT)));focusItem(node("MERIDIAN"));
    document.querySelectorAll("header, body > nav, main").forEach(n=>n.inert=false);
    $("startup").hidden=true;ready=true;
    showStatus("Draft loaded. Place installations or draw links.","ok");
  }catch(e){startupError("Unable to start network editor: "+e.message+"\nCheck that Network Editor.bat is running and that the repository files are present. Reload this tab after correcting the problem.");}
}
init();

})();
