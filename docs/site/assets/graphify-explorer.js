(() => {
  "use strict";
  const explorer = document.querySelector("[data-graphify]");
  if (!explorer) return;
  const get = name => explorer.querySelector(`[data-graph-${name}]`);
  const start = get("start"), view = get("view"), status = get("status");
  const field = get("search"), select = get("select"), prev = get("prev"), next = get("next");
  const title = get("title"), source = get("source"), svg = get("svg"), edges = get("edges");
  const map = new Map(), adjacent = new Map();
  const canvas = get("canvas"), mapView = get("map"), legend = get("legend");
  const gestureButton = get("gestures");
  let graphLinks = [], points = new Map(), domainOrder = [];
  const domains = [
    ["Интерфейс", ["lib/ui/"], "#284eb9", "#94adff"],
    ["Правила и данные", ["lib/logic/", "lib/data/", "lib/core/", "lib/main.dart"], "#087262", "#53e1c5"],
    ["Нативная часть", ["scripts/widgets/", "scripts/icons/", "android/", "ios/"], "#a62864", "#ff92c2"],
    ["Проверки", ["test/", "scripts/acceptance/"], "#8b5500", "#ffd166"],
    ["Документация", ["docs/", "README.md", "CONTRIBUTING.md", "CHANGELOG.md"], "#6a37b2", "#c7a1ff"],
    ["Сборка и инструменты", ["scripts/", ".github/", ".agents/", "graphify/"], "#08658d", "#7ddaff"],
    ["Ресурсы и остальное", [""], "#a64324", "#ffab7b"],
  ];
  const pageSize = 40, svgNS = "http://www.w3.org/2000/svg";
  let nodes = [], filtered = [], positions = new Map(), page = 0, selected = null;

  function svgNode(tag, attrs, value = "") {
    const item = document.createElementNS(svgNS, tag);
    for (const [k, v] of Object.entries(attrs)) item.setAttribute(k, v);
    item.textContent = value;
    svg.append(item);
  }

  function svgLabel(value, size) {
    return value.length > size ? value.slice(0, size - 1) + "…" : value;
  }

  function picture(node, nearby) {
    svg.replaceChildren();
    for (const [i, edge] of nearby.slice(0, 12).entries()) {
      const left = i % 2 === 0;
      const x = left ? 12 : 455, y = 15 + Math.floor(i / 2) * 70;
      const boundary = left ? x + 172 : x, center = left ? 232 : 408;
      const origin = edge.out ? center : boundary;
      const dest = edge.out ? boundary : center;
      const originY = edge.out ? 218 : y + 23;
      const destY = edge.out ? y + 23 : 218;
      svgNode("path", {d: `M${origin} ${originY} C${(origin + dest) / 2} ${originY}, ${(origin + dest) / 2} ${destY}, ${dest} ${destY}`, class: "graph-link"});
      const sign = dest > origin ? -1 : 1;
      svgNode("path", {d: `M${dest} ${destY} l${sign * 6} -4 v8 Z`, class: "graph-arrow"});
      svgNode("rect", {x, y, width: 172, height: 46, rx: 17, class: "graph-node"});
      svgNode("text", {x: x + 86, y: y + 28, "text-anchor": "middle"}, svgLabel(map.get(edge.id).label, 20));
    }
    svgNode("rect", {x: 232, y: 189, width: 176, height: 58, rx: 29, class: "graph-center"});
    svgNode("text", {x: 320, y: 225, "text-anchor": "middle", class: "graph-center-label"}, svgLabel(node.label, 22));
  }

  const context = canvas.getContext("2d"), tooltip=get("tooltip"), layoutStatus=get("layout-status");
  let width=960,height=760;
  const camera={x:width/2,y:height/2,k:1}, gestures=new Map();
  let bounds=null, baseScale=1, hover=null, frame=0, moved=false, pinch=null, legendTheme=null;
  let gestureMode = false;

  function layoutGraph() {
    layoutStatus.textContent="Рассчитываю расположение узлов…";
    if (!context || typeof Worker !== "function") {
      layoutStatus.textContent="Карта недоступна в этом браузере. Ниже работает поиск по всем узлам.";
      return;
    }
    const ids=new Map(nodes.map((node,i)=>[node.id,i]));
    const areas=Uint32Array.from(nodes,node=>domains.findIndex(([,prefixes])=>prefixes.some(prefix=>(node.source_file||"").startsWith(prefix))));
    const salt=Uint32Array.from(nodes,node=>[...node.id].reduce((n,c)=>Math.imul(n^c.codePointAt(0),16777619)>>>0,2166136261));
    const links=new Uint32Array(graphLinks.length*2);
    for(const [i,e] of graphLinks.entries()){links[i*2]=ids.get(e.source); links[i*2+1]=ids.get(e.target);}
    let worker;
    try {
      const url=new URL(explorer.dataset.worker,document.baseURI);
      worker=new Worker(url);
    } catch { layoutStatus.textContent="Не удалось открыть карту. Поиск по узлам доступен ниже."; return; }
    const fail=()=>{
      worker.terminate();
      layoutStatus.textContent="Не удалось рассчитать карту. Поиск по узлам доступен ниже.";
    };
    const timer=setTimeout(fail,15000);
    worker.addEventListener("error",()=>{clearTimeout(timer);fail();});
    worker.addEventListener("message",({data})=>{
      clearTimeout(timer);
      worker.terminate();
      if(data.pos.length!==nodes.length*2 || !data.bounds.every(Number.isFinite)){fail();return;}
      points=new Map(nodes.map((node,i)=>[node.id,{x:data.pos[i*2],y:data.pos[i*2+1],area:areas[i],file:node.id.startsWith("file:"),weight:adjacent.get(node.id)?.length||0}]));
      domainOrder=[...new Set(areas)].sort((a,b)=>a-b);
      bounds=data.bounds;
      legendTheme=null;
      for(const name of ["zoom-in","zoom-out","fit","center","gestures"])get(name).disabled=false;
      layoutStatus.textContent=`Карта готова: ${nodes.length} узлов и ${graphLinks.length} связей.`;
      canvas.dataset.layout="ready";
      resize(true);
    },{once:true});
    worker.postMessage({areas,edges:links,salt},[links.buffer,salt.buffer]);
  }

  function fittingScale() {
    const [x0,y0,x1,y1]=bounds;
    const margin=Math.min(105,Math.max(28,Math.min(width,height)*.13));
    return Math.min((width-margin)/Math.max(x1-x0,1),(height-margin)/Math.max(y1-y0,1));
  }

  function resize(force=false){
    const box=canvas.getBoundingClientRect();
    if(!bounds || !box.width || !box.height)return;
    if(!force && box.width===width && box.height===height)return;
    const wx=(width/2-camera.x)/camera.k, wy=(height/2-camera.y)/camera.k;
    const relative=camera.k/baseScale;
    width=box.width; height=box.height;
    if(force || Math.abs(relative-1)<.01){fit();return;}
    baseScale=fittingScale();camera.k=baseScale*relative;
    camera.x=width/2-wx*camera.k;camera.y=height/2-wy*camera.k;
    hideTip();paintGraph();
  }

  function fit() {
    if(!bounds)return;
    const [x0,y0,x1,y1]=bounds;
    baseScale=fittingScale();
    camera.k=baseScale;
    camera.x=width/2-(x0+x1)/2*camera.k;
    camera.y=height/2-(y0+y1)/2*camera.k;
    hideTip();paintGraph();
  }

  function centerNode() {
    const p=points.get(selected);
    if(!p)return;
    camera.k=Math.max(camera.k,baseScale*2.7);
    camera.x=width/2-p.x*camera.k; camera.y=height/2-p.y*camera.k;
    hideTip();paintGraph();
  }

  function paintGraph() {
    if(frame || mapView.hidden || !points.size)return;
    frame=requestAnimationFrame(()=>{
      frame=0;
      const c=context;
      get("zoom-value").textContent=`${Math.round(camera.k/baseScale*100)}%`;
      const style=getComputedStyle(canvas);
      const rootStyle=getComputedStyle(document.documentElement);
      const dark=rootStyle.colorScheme.includes("dark");
      const color=(key,fallback)=>style.getPropertyValue(key).trim()||fallback;
      const areaColor=area=>domains[area][dark?3:2];
      if(legendTheme!==dark){
        legendTheme=dark;
        legend.replaceChildren(...domainOrder.map(area=>{
          const key=document.createElement("li"),dot=document.createElement("span");
          dot.style.backgroundColor=areaColor(area);key.append(dot,domains[area][0]);
          return key;
        }));
      }
      const scale=Math.min(window.devicePixelRatio||1,2);
      const w=Math.round(width*scale), h=Math.round(height*scale);
      if(canvas.width!==w || canvas.height!==h){canvas.width=w;canvas.height=h;}
      c.setTransform(scale,0,0,scale,0,0);
      c.clearRect(0,0,width,height);
      c.translate(camera.x,camera.y);c.scale(camera.k,camera.k);
      c.strokeStyle=color("--graph-edge",dark?"#9aaed6":"#52658f");
      c.globalAlpha=dark ? .24 : .19; c.lineWidth=.72/camera.k; c.beginPath();
      for(const edge of graphLinks){
        const a=points.get(edge.source),b=points.get(edge.target);
        c.moveTo(a.x,a.y);
        if(edge.source===edge.target)c.arc(a.x+2,a.y,2,Math.PI,3*Math.PI);
        else c.lineTo(b.x,b.y);
      }
      c.stroke();c.globalAlpha=.95;
      for(const area of domainOrder){
        c.fillStyle=areaColor(area);c.beginPath();
        for(const p of points.values())if(p.area===area){
          const radius=Math.min(3.65,(p.file?1.9:1.04)+Math.sqrt(p.weight)*.14)/Math.pow(camera.k,.28);
          c.moveTo(p.x+radius,p.y);c.arc(p.x,p.y,radius,0,2*Math.PI);
        }
        c.fill();
      }
      const active=points.get(hover||selected);
      if(active){
        c.globalAlpha=.78;
        c.strokeStyle=areaColor(active.area);c.lineWidth=1.6/camera.k;
        c.beginPath();
        for(const edge of adjacent.get(hover||selected)||[]){
          const b=points.get(edge.id);c.moveTo(active.x,active.y);c.lineTo(b.x,b.y);
        }
        c.stroke();
        c.globalAlpha=1;
        c.strokeStyle=color("--graph-selected",dark?"#ebefff":"#1c2a66");c.lineWidth=1.9/camera.k;
        c.beginPath();c.arc(active.x,active.y,6/camera.k,0,2*Math.PI);c.stroke();
        if(!hover){
          const label=svgLabel(map.get(selected).label,38);
          c.font=`650 ${14/camera.k}px system-ui,sans-serif`;
          const textWidth=c.measureText(label).width;
          const sx=active.x*camera.k+camera.x, sy=active.y*camera.k+camera.y;
          if(sx>=0 && sx<=width && sy>=0 && sy<=height){
            const tx=Math.max((6-camera.x)/camera.k,Math.min(active.x+10/camera.k,(width-6-camera.x)/camera.k-textWidth));
            const ty=Math.max((16-camera.y)/camera.k,active.y-9/camera.k);
            c.lineJoin="round";c.lineWidth=3.5/camera.k;
            c.strokeStyle=rootStyle.getPropertyValue("--bg").trim() || (dark?"#161821":"#f9f9ff");
            c.strokeText(label,tx,ty);
            c.fillStyle=color("--graph-node-label",dark?"#f1f3ff":"#20274c");
            c.fillText(label,tx,ty);
          }
        }
      }
    });
  }

  function screen(event) {
    const box=canvas.getBoundingClientRect();
    return {x:(event.clientX-box.left)*width/box.width,y:(event.clientY-box.top)*height/box.height};
  }
  function zoom(factor,at={x:width/2,y:height/2}) {
    if(!bounds)return;
    if(document.activeElement!==canvas) hideTip();
    const k=camera.k, next=Math.min(baseScale*20,Math.max(baseScale*.38,k*factor));
    camera.x=at.x-(at.x-camera.x)*next/k; camera.y=at.y-(at.y-camera.y)*next/k; camera.k=next;
    paintGraph();
  }
  function closest(at,radius) {
    const wx=(at.x-camera.x)/camera.k,wy=(at.y-camera.y)/camera.k;
    let id=null,best=(radius/camera.k)**2;
    for(const [key,p] of points){
      const d=(p.x-wx)**2+(p.y-wy)**2;
      if(d<best){id=key;best=d;}
    }
    return id;
  }
  function hideTip(){hover=null;tooltip.hidden=true;}
  function showTip(id,event){
    if(!id){hideTip();return;}
    const box=canvas.getBoundingClientRect();
    hover=id;tooltip.textContent=map.get(id).label;
    tooltip.style.left=`${Math.max(4,Math.min(box.width-150,event.clientX-box.left+10))}px`;
    tooltip.style.top=`${event.clientY-box.top+12}px`;tooltip.hidden=false;
  }
  const span=()=>{const [a,b]=gestures.values();return a&&b?{d:Math.hypot(a.x-b.x,a.y-b.y),x:(a.x+b.x)/2,y:(a.y+b.y)/2}:null;};
  function setGestureMode(enabled) {
    gestureMode = enabled;
    mapView.dataset.gestureMode = enabled ? "on" : "off";
    gestureButton.setAttribute("aria-pressed", String(enabled));
    const pointers = [...gestures.keys()];
    gestures.clear();
    pinch = null;
    moved = false;
    for (const id of pointers) {
      if (canvas.hasPointerCapture(id)) canvas.releasePointerCapture(id);
    }
    hideTip();
    paintGraph();
  }
  gestureButton.addEventListener("click", () => setGestureMode(!gestureMode));
  mapView.addEventListener("keydown", event => {
    if (event.key !== "Escape" || !gestureMode) return;
    event.preventDefault();
    setGestureMode(false);
    gestureButton.focus({preventScroll:true});
  });
  const canDrag = event => gestureMode || event.pointerType === "mouse";
  canvas.addEventListener("pointerdown",event=>{
    if(!bounds || event.button!==0)return;
    if(canDrag(event)) canvas.setPointerCapture(event.pointerId);
    if(!gestures.size)moved=false;
    const at=screen(event);
    gestures.set(event.pointerId,{...at,startX:at.x,startY:at.y});
    pinch=span();
    if(pinch)moved=true;
    hideTip();paintGraph();
  });
  canvas.addEventListener("pointermove",event=>{
    if(!bounds)return;
    const at=screen(event), before=gestures.get(event.pointerId);
    if(before){
      gestures.set(event.pointerId,{...before,...at});
      if (!canDrag(event)) {
        moved ||= Math.hypot(at.x-before.startX,at.y-before.startY)>4;
        return;
      }
      const next=span();
      if(next && pinch){
        if(pinch.d>1 && next.d>1)zoom(next.d/pinch.d,pinch);
        camera.x+=next.x-pinch.x;camera.y+=next.y-pinch.y;pinch=next;
      }else if(!next){
        moved ||= Math.hypot(at.x-before.startX,at.y-before.startY)>4;
        if(moved){camera.x+=at.x-before.x;camera.y+=at.y-before.y;}
      }
      hideTip();paintGraph();
    }else if(event.pointerType==="mouse"){
      const id=closest(at,11);
      if(id!==hover){showTip(id,event);paintGraph();}
    }
  });
  function release(event,allowSelect){
    if(!gestures.has(event.pointerId))return;
    if(allowSelect&&!moved){
      const id=closest(screen(event),event.pointerType==="touch"?22:13);
      if(id){ reveal(id,false);canvas.focus({preventScroll:true}); }
    }
    gestures.delete(event.pointerId);pinch=span();
  }
  canvas.addEventListener("pointerup",event=>release(event,true));
  canvas.addEventListener("pointercancel",event=>release(event,false));
  canvas.addEventListener("lostpointercapture",event=>release(event,false));
  canvas.addEventListener("pointerleave",()=>{hideTip();paintGraph();});
  canvas.addEventListener("wheel",event=>{
    if (!bounds || !gestureMode || !event.ctrlKey) return;
    event.preventDefault();hideTip();zoom(Math.exp(-event.deltaY*.0017),screen(event));
  },{passive:false});
  canvas.addEventListener("keydown",event=>{
    if(!bounds)return;
    const dir={ArrowLeft:[38,0],ArrowRight:[-38,0],ArrowUp:[0,38],ArrowDown:[0,-38]}[event.key];
    if(dir){camera.x+=dir[0];camera.y+=dir[1];paintGraph();}
    else if(event.key==="+" || event.key==="=")zoom(1.25);
    else if(event.key==="-")zoom(.8);
    else if(event.key==="Home")fit();
    else if(event.key==="Enter")centerNode();
    else return;
    event.preventDefault();
  });
  get("zoom-in").addEventListener("click",()=>zoom(1.25));
  get("zoom-out").addEventListener("click",()=>zoom(.8));
  get("fit").addEventListener("click",fit);
  get("center").addEventListener("click",centerNode);

  function reveal(id, focus=true) {
    selected = id;
    if (!positions.has(id)) { field.value = ""; filter(); }
    page = Math.floor(positions.get(id) / pageSize);
    updatePage();
    if(focus)title.focus();
  }

  function choose(id, focus = false) {
    const node = map.get(id);
    if (!node) return;
    selected = id;
    title.textContent = node.label;
    source.replaceChildren();
    const path = node.source_file;
    if (path && !path.startsWith("/") && !path.includes("\\") && !path.split("/").includes("..")) {
      const link = document.createElement("a");
      const line = /^L([1-9][0-9]*)$/.exec(node.source_location || "");
      link.href = `${explorer.dataset.repo}/blob/${explorer.dataset.revision}/${path.split("/").map(encodeURIComponent).join("/")}${line ? "#L" + line[1] : ""}`;
      link.textContent = path;
      source.append(link);
    }
    const nearby = adjacent.get(id) || [];
    picture(node, nearby);
    edges.replaceChildren();
    for (const edge of nearby) {
      const row = document.createElement("li"), button = document.createElement("button");
      button.type = "button";
      button.textContent = map.get(edge.id).label;
      row.append(edge.out ? "Исходящая · " : "Входящая · ", edge.relation, " · ", button);
      edges.append(row);
      button.addEventListener("click", () => reveal(edge.id));
    }
    get("count").textContent = nearby.length ? `Связей: ${nearby.length}. На схеме: ${Math.min(nearby.length, 12)}.` : "У этого узла нет извлечённых связей.";
    if (focus) title.focus();
    paintGraph();
  }

  function updatePage() {
    const total = Math.max(1, Math.ceil(filtered.length / pageSize));
    const offset = page * pageSize;
    const batch = filtered.slice(offset, offset + pageSize);
    select.replaceChildren(...batch.map(node => new Option(node.label + (node.source_file !== node.label ? ` · ${node.source_file || ""}` : ""), node.id)));
    select.disabled = !batch.length;
    prev.disabled = page === 0;
    next.disabled = page >= total - 1;
    get("page").textContent = `${page + 1} / ${total}`;
    status.textContent = `Найдено узлов: ${filtered.length}.`;
    if (batch.length) {
      select.value = batch.some(node => node.id === selected) ? selected : batch[0].id;
      choose(select.value);
    } else {
      selected = null;
      title.textContent = "Ничего не найдено";
      source.replaceChildren();
      svg.replaceChildren();
      edges.replaceChildren();
      get("count").textContent = "";
      paintGraph();
    }
  }

  function filter() {
    const query = field.value.trim().toLocaleLowerCase();
    filtered = query ? nodes.filter(node => [node.label, node.source_file, node.id].some(value =>
      String(value || "").toLocaleLowerCase().includes(query))) : nodes;
    positions = new Map(filtered.map((node, at) => [node.id, at]));
    page = positions.has(selected) ? Math.floor(positions.get(selected) / pageSize) : 0;
    updatePage();
  }

  async function local(path) {
    const url = new URL(explorer.dataset.root + path, document.baseURI);
    url.searchParams.set("v", explorer.dataset.jsonHash);
    const response = await fetch(url, {credentials: "same-origin"});
    if (!response.ok) throw new Error("Graphify snapshot unavailable");
    return response;
  }

  async function decodeGraph(response) {
    const bytes = await response.arrayBuffer();
    if (globalThis.crypto?.subtle) {
      const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
      const hex = Array.from(digest, byte => byte.toString(16).padStart(2, "0")).join("");
      if (hex !== explorer.dataset.jsonHash) throw new Error("Graphify snapshot digest mismatch");
    }
    return JSON.parse(new TextDecoder("utf-8", {fatal:true}).decode(bytes));
  }

  async function fetchGraph() {
    if (typeof DecompressionStream === "function") {
      try {
        const response = await local("snapshot.json.gz");
        return await decodeGraph(new Response(response.body.pipeThrough(new DecompressionStream("gzip"))));
      } catch {
        // Some hosts or browsers transparently decode gzip; use the plain mirror.
      }
    }
    return decodeGraph(await local("snapshot.json"));
  }

  start.hidden = false;
  start.addEventListener("click", async () => {
    const openedFromStart = document.activeElement === start;
    start.disabled = true;
    status.textContent = "Загружаю граф Graphify…";
    try {
      const data = await fetchGraph();
      if (!Array.isArray(data.nodes) || !Array.isArray(data.links) ||
          data.nodes.length !== Number(explorer.dataset.nodes) ||
          data.links.length !== Number(explorer.dataset.links)) throw new Error("Unexpected graph shape");
      map.clear();
      adjacent.clear();
      graphLinks = data.links;
      for (const node of data.nodes) map.set(node.id, node);
      for (const edge of data.links) {
        if (!map.has(edge.source) || !map.has(edge.target)) throw new Error("Dangling Graphify edge");
        for (const [from, to, out] of [[edge.source, edge.target, true], [edge.target, edge.source, false]]) {
          if (!adjacent.has(from)) adjacent.set(from, []);
          adjacent.get(from).push({id: to, relation: edge.relation, out});
        }
      }
      nodes = data.nodes.slice().sort((a, b) => a.label.localeCompare(b.label) || a.id.localeCompare(b.id));
      selected = map.has("file:lib/main.dart") ? "file:lib/main.dart" : nodes[0]?.id;
      layoutGraph();
      mapView.hidden = false;
      view.hidden = false;
      const focusStillHere = [start, document.body].includes(document.activeElement);
      start.hidden = true;
      filter();
      if (openedFromStart && focusStillHere) {
        const heading = mapView.getClientRects().length ? get("map-heading") : title;
        heading.focus({preventScroll:true});
      }
    } catch {
      status.textContent = "Не удалось открыть снимок. Попробуйте ещё раз или скачайте архив.";
      start.disabled = false;
    }
  });
  if(typeof ResizeObserver==="function")new ResizeObserver(()=>resize()).observe(canvas);
  else window.addEventListener("resize",()=>resize());
  const cssChange = new MutationObserver(paintGraph);
  cssChange.observe(document.documentElement, {attributes:true, attributeFilter:["data-theme"]});
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", paintGraph);
  field.addEventListener("input", filter);
  select.addEventListener("change", () => choose(select.value));
  prev.addEventListener("click", () => { if (!prev.disabled) { page--; updatePage(); } });
  next.addEventListener("click", () => { if (!next.disabled) { page++; updatePage(); } });
})();
