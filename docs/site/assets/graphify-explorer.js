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
  let graphLinks = [], points = new Map(), domainOrder = [];
  const domains = [
    ["Интерфейс", ["lib/ui/"], "#4265ca", "#a9bcff"],
    ["Правила и данные", ["lib/logic/", "lib/data/", "lib/core/", "lib/main.dart"], "#087a78", "#75dfd4"],
    ["Нативная часть", ["scripts/widgets/", "scripts/icons/", "android/", "ios/"], "#9b4b73", "#ffacd2"],
    ["Проверки", ["test/", "scripts/acceptance/"], "#805e08", "#ffd77d"],
    ["Документация", ["docs/", "README.md", "CONTRIBUTING.md", "CHANGELOG.md"], "#6745a3", "#d4b8ff"],
    ["Сборка и инструменты", ["scripts/", ".github/", ".agents/", "graphify/"], "#565f86", "#b8c5f6"],
    ["Ресурсы и остальное", [""], "#934826", "#f7b990"],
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

  function layoutGraph() {
    const groups = domains.map(() => []);
    for (const node of nodes) {
      const area = domains.findIndex(([, prefixes]) =>
        prefixes.some(prefix => (node.source_file || "").startsWith(prefix)));
      groups[area].push(node);
    }
    const scale = Math.PI * 2 / Math.max(nodes.length, 1);
    let at = -Math.PI / 2;
    points = new Map();
    domainOrder = [];
    groups.forEach((group, area) => {
      if (!group.length) return;
      domainOrder.push(area);
      const span = scale * group.length;
      const gap = Math.min(.025, span * .12);
      group.sort((a, b) => String(a.source_file).localeCompare(String(b.source_file)) || a.id.localeCompare(b.id));
      group.forEach((node, i) => {
        const angle = at + gap + (span - 2 * gap) * (i + .5) / group.length;
        const hash = [...node.id].reduce((n, ch) => Math.imul(n ^ ch.codePointAt(0), 16777619) >>> 0, 2166136261);
        const radial = (hash % 1009) / 1009;
        const radius = 112 + Math.sqrt(radial) * 241;
        points.set(node.id, {x: 480 + Math.cos(angle) * radius * 1.24,
          y: 380 + Math.sin(angle) * radius, area, file: node.id.startsWith("file:")});
      });
      at += span;
    });
  }

  function paintGraph() {
    if (mapView.hidden || !points.size) return;
    const c = canvas.getContext("2d");
    if (!c) return;
    const style = getComputedStyle(document.documentElement);
    const color = key => style.getPropertyValue(key).trim();
    const night = style.colorScheme === "dark";
    const scale = Math.min(window.devicePixelRatio || 1, 2);
    const w = Math.round(960 * scale), h = Math.round(760 * scale);
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
    }
    c.setTransform(scale, 0, 0, scale, 0, 0);
    c.clearRect(0, 0, 960, 760);
    c.globalAlpha = night ? .15 : .12;
    c.strokeStyle = color("--primary");
    c.lineWidth = .55;
    c.beginPath();
    for (const edge of graphLinks) {
      const a = points.get(edge.source), b = points.get(edge.target);
      c.moveTo(a.x, a.y);
      if (a.x === b.x && a.y === b.y) c.arc(a.x + 1.4, a.y, 1.4, Math.PI, 3 * Math.PI);
      else c.lineTo(b.x, b.y);
    }
    c.stroke();
    c.globalAlpha = 1;
    for (const area of domainOrder) {
      c.fillStyle = domains[area][night ? 3 : 2];
      c.beginPath();
      for (const point of points.values()) if (point.area === area) {
        const radius = point.file ? 1.75 : 1.15;
        c.moveTo(point.x + radius, point.y);
        c.arc(point.x, point.y, radius, 0, 2 * Math.PI);
      }
      c.fill();
    }
    const current = points.get(selected);
    if (current) {
      c.strokeStyle = color("--ink");
      c.lineWidth = 2.2;
      c.beginPath();
      c.arc(current.x, current.y, 5.2, 0, 2 * Math.PI);
      c.stroke();
    }
    legend.replaceChildren(...domainOrder.map(area => {
      const key = document.createElement("li"), dot = document.createElement("span");
      dot.style.backgroundColor = domains[area][night ? 3 : 2];
      key.append(dot, domains[area][0]);
      return key;
    }));
  }

  function chooseOnMap(event) {
    const box = canvas.getBoundingClientRect();
    const x = (event.clientX - box.left) * 960 / box.width;
    const y = (event.clientY - box.top) * 760 / box.height;
    let id = null, best = Math.pow(15 * 960 / box.width, 2);
    for (const [key, point] of points) {
      const d = (point.x - x) ** 2 + (point.y - y) ** 2;
      if (d < best) { id = key; best = d; }
    }
    if (id) reveal(id);
  }

  function reveal(id) {
    selected = id;
    if (!positions.has(id)) { field.value = ""; filter(); }
    page = Math.floor(positions.get(id) / pageSize);
    updatePage();
    title.focus();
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
      start.hidden = true;
      filter();
      field.focus();
    } catch {
      status.textContent = "Не удалось открыть снимок. Попробуйте ещё раз или скачайте архив.";
      start.disabled = false;
    }
  });
  canvas.addEventListener("click", chooseOnMap);
  const cssChange = new MutationObserver(paintGraph);
  cssChange.observe(document.documentElement, {attributes:true, attributeFilter:["data-theme"]});
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", paintGraph);
  field.addEventListener("input", filter);
  select.addEventListener("change", () => choose(select.value));
  prev.addEventListener("click", () => { if (!prev.disabled) { page--; updatePage(); } });
  next.addEventListener("click", () => { if (!next.disabled) { page++; updatePage(); } });
})();
