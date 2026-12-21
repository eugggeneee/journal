/* Local bounded force layout. This worker receives only IDs represented by array indices. */
"use strict";

const hypot = Math.hypot;

function forceLayout(areas, links, salt) {
  const count = areas.length;
  const x = new Float64Array(count), y = new Float64Array(count);
  const fx = new Float64Array(count), fy = new Float64Array(count);
  const degree = new Uint32Array(count);
  const groups = 1 + areas.reduce((max, value) => Math.max(max, value), 0);
  const centers = Array.from({length: groups}, (_, i) => {
    const angle = i * 2.39996323 - .7;
    const r = i ? .9 * Math.sqrt(i / groups) : 0;
    return [425 * Math.cos(angle) * r, 385 * Math.sin(angle) * r];
  });
  const sizes = new Uint32Array(groups);
  const random = v => {
    v ^= v >>> 16; v = Math.imul(v, 0x7feb352d); v ^= v >>> 15;
    v = Math.imul(v, 0x846ca68b); return ((v ^ (v >>> 16)) >>> 0) / 4294967296;
  };
  for (const area of areas) sizes[area]++;
  for (let i = 0; i < links.length; i++) degree[links[i]]++;
  for (let i = 0; i < count; i++) {
    const center = centers[areas[i]], angle = random(salt[i]) * Math.PI * 2;
    const spread = 38 + Math.sqrt(sizes[areas[i]]) * 3.9;
    const radius = Math.sqrt(random(salt[i] ^ 0x9e3779b9)) * spread;
    x[i] = center[0] + Math.cos(angle) * radius;
    y[i] = center[1] + Math.sin(angle) * radius;
  }

  function cell(cx, cy, half) { return {cx, cy, half, mass: 0, x: 0, y: 0, point: -1, quads: null}; }
  function quadrant(c, i) { return (x[i] >= c.cx ? 1 : 0) + (y[i] >= c.cy ? 2 : 0); }
  function insert(c, i, depth = 0) {
    c.mass++; c.x += x[i]; c.y += y[i];
    if (c.mass === 1) { c.point = i; return; }
    if (c.half < .25 || depth === 16) { c.point = -1; return; }
    if (!c.quads) {
      const q = c.half / 2;
      c.quads = [
        cell(c.cx-q,c.cy-q,q),cell(c.cx+q,c.cy-q,q),
        cell(c.cx-q,c.cy+q,q),cell(c.cx+q,c.cy+q,q),
      ];
      if (c.point >= 0) insert(c.quads[quadrant(c,c.point)], c.point, depth+1);
      c.point = -1;
    }
    insert(c.quads[quadrant(c,i)], i, depth+1);
  }

  function repel(c, i, contains) {
    if (!c.mass || c.point === i) return;
    const dx = x[i] - c.x / c.mass, dy = y[i] - c.y / c.mass;
    const distance = dx*dx + dy*dy + 12;
    if (!c.quads || (!contains && (c.half*c.half*4) / distance < .52)) {
      const weight = 11 * (c.mass - (contains && !c.quads ? 1 : 0)) / distance;
      fx[i] += dx * weight; fy[i] += dy * weight;
      return;
    }
    const q = contains ? quadrant(c,i) : -1;
    for (let j=0; j<4; j++) repel(c.quads[j], i, j===q);
  }

  // Bounded iterations, O(n log n + edges) each. Large files/communities remain
  // separated, but compiled edges rather than seed geometry determine the layout.
  const steps = count > 11000 ? 28 : 44;
  for (let tick = 0; tick < steps; tick++) {
    let bound = 1;
    for (let i=0; i<count; i++) bound = Math.max(bound, Math.abs(x[i]), Math.abs(y[i]));
    const tree = cell(0,0,bound + 1);
    fx.fill(0); fy.fill(0);
    for (let i=0; i<count; i++) insert(tree,i);
    for (let i=0; i<count; i++) repel(tree,i,true);
    for (let j=0; j<links.length; j+=2) {
      const i=links[j], k=links[j+1];
      if (i===k) continue;
      const dx=x[k]-x[i], dy=y[k]-y[i], d=hypot(dx,dy) || 1;
      const rest=areas[i]===areas[k] ? 13 : 52;
      const w=(d-rest) * .17 / (d * Math.sqrt(Math.max(1,Math.min(degree[i],degree[k]))));
      fx[i]+=dx*w; fy[i]+=dy*w; fx[k]-=dx*w; fy[k]-=dy*w;
    }
    const cooling = 1 - tick / steps * .85;
    for (let i=0; i<count; i++) {
      const [cx,cy] = centers[areas[i]];
      const damp = 1 + Math.sqrt(degree[i]) * .075;
      const dx=(fx[i]+(cx-x[i])*.105-x[i]*.008)/damp;
      const dy=(fy[i]+(cy-y[i])*.105-y[i]*.008)/damp;
      const cap = Math.min(1, (23 * cooling) / (hypot(dx,dy) || 1));
      x[i]+=dx*cap; y[i]+=dy*cap;
    }
  }
  const pos = new Float32Array(count*2);
  let minX=Infinity,minY=Infinity,maxX=-Infinity,maxY=-Infinity;
  for (let i=0; i<count; i++) {
    pos[i*2]=x[i]; pos[i*2+1]=y[i];
    minX=Math.min(minX,x[i]); minY=Math.min(minY,y[i]); maxX=Math.max(maxX,x[i]); maxY=Math.max(maxY,y[i]);
  }
  return {pos, bounds:[minX,minY,maxX,maxY]};
}

self.onmessage = ({data}) => {
  const {pos,bounds}=forceLayout(data.areas,data.edges,data.salt);
  self.postMessage({pos,bounds},[pos.buffer]);
};
