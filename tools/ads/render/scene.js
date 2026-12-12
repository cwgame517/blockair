// Block Wings 전투 장면 렌더러 (three.js). window.SCENE 설정을 받아 그린다.
import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';

const S = window.SCENE;
const W = S.w || 1920, H = S.h || 1080;
let seed = S.seed || 7;
const rnd = () => { seed = (seed * 16807) % 2147483647; return (seed - 1) / 2147483646; };

const COL = {
  red: 0xe8332b, yellow: 0xffc928, glass: 0x7fdcff, white: 0xf4f7fb, dark: 0x3a4050,
  blue: 0x2f86f0, navy: 0x2a3fae, green: 0x3fc24c, lime: 0xa6e23a, purple: 0x8f5cf0,
  orange: 0xff8a1e, grass: 0x5ccf3e, dirt: 0x9a6338, stone: 0x8e96a6, stone2: 0x767e8e,
  gold: 0xffd23a, copper: 0xe0773a, iron: 0xd8dde6, teal: 0x2fd8c6, black: 0x1c1f27,
  pink: 0xff7fb8, leaf: 0x2e9e3a, trunk: 0x7a4a26, steel: 0x5a6274, magma: 0xff5a1a,
};

const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(1);
renderer.setSize(W, H);
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = S.exposure || 0.95;
document.body.appendChild(renderer.domElement);

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(S.fov || 45, W / H, 0.5, 4000);
camera.position.fromArray(S.camera.pos);
camera.lookAt(new THREE.Vector3().fromArray(S.camera.look));
if (S.camera.roll) camera.rotateZ(THREE.MathUtils.degToRad(S.camera.roll));

// ── 하늘 ──
const sky = S.sky || {};
const skyTop = new THREE.Color(sky.top || 0x1a6fe0), skyMid = new THREE.Color(sky.mid || 0x56b8f7), skyBot = new THREE.Color(sky.bottom || 0xd2f3ff);
const sunDir = new THREE.Vector3().fromArray(S.sun || [0.6, 0.55, -0.6]).normalize();
scene.add(new THREE.Mesh(new THREE.SphereGeometry(3000, 32, 16), new THREE.ShaderMaterial({
  side: THREE.BackSide, depthWrite: false, fog: false,
  uniforms: { top: { value: skyTop }, mid: { value: skyMid }, bot: { value: skyBot }, sun: { value: sunDir }, sunCol: { value: new THREE.Color(sky.sun || 0xfff2c0) } },
  vertexShader: `varying vec3 vd; void main(){ vd = normalize(position); gl_Position = projectionMatrix*modelViewMatrix*vec4(position,1.0);} `,
  fragmentShader: `uniform vec3 top,mid,bot,sun,sunCol; varying vec3 vd;
    float hash(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7)))*43758.5453); }
    float noise(vec2 p){ vec2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f); return mix(mix(hash(i),hash(i+vec2(1,0)),f.x), mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x), f.y); }
    float fbm(vec2 p){ float v=0.0, a=0.5; for(int i=0;i<6;i++){ v+=a*noise(p); p=p*2.03+vec2(1.7,9.2); a*=0.5; } return v; }
    void main(){ float h = vd.y; vec3 c = h>0.0 ? mix(mid, top, smoothstep(0.0,0.6,h)) : mix(mid, bot, smoothstep(0.0,0.35,-h));
      float s = max(dot(vd, sun),0.0); c += sunCol*(pow(s,600.0)*2.5 + pow(s,12.0)*0.35);
      if (h > 0.02) { vec2 uv = vd.xz / (h + 0.12) * 1.6; float cl = fbm(uv*1.3 + vec2(3.0,7.0)); cl = smoothstep(0.52, 0.85, cl) * smoothstep(0.02, 0.18, h); c = mix(c, vec3(1.0), cl*0.85); }
      gl_FragColor = vec4(c,1.0);} `,
})));
scene.fog = new THREE.Fog(new THREE.Color(sky.fog || 0xa9dcfa), S.fogNear || 380, S.fogFar || 1700);

scene.add(new THREE.HemisphereLight(0xcfeaff, 0x6a7a55, 1.25));
const sunL = new THREE.DirectionalLight(0xfff1d6, 2.6);
sunL.position.copy(sunDir).multiplyScalar(400);
sunL.castShadow = true;
sunL.shadow.mapSize.set(4096, 4096);
const sc = S.shadowBox || 160;
Object.assign(sunL.shadow.camera, { left: -sc, right: sc, top: sc, bottom: -sc, near: 10, far: 1200 });
sunL.shadow.bias = -0.0004;
const shadowTarget = new THREE.Object3D(); shadowTarget.position.fromArray(S.shadowAt || S.camera.look);
scene.add(shadowTarget); sunL.target = shadowTarget;
sunL.position.add(shadowTarget.position);
scene.add(sunL);

// ── 블록 묶음 (로블록스 파트풍: 매끈한 큐브 + 재질 무늬) ──
const boxGeo = new THREE.BoxGeometry(1, 1, 1);
function canvasTex(draw, n = 128) {
  const c = document.createElement('canvas'); c.width = c.height = n; const x = c.getContext('2d');
  draw(x, n); const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace;
  t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 8; return t;
}
let tseed = 99; const trnd = () => { tseed = (tseed * 16807) % 2147483647; return (tseed - 1) / 2147483646; };
function speckle(x, n, base, amt, k = 1400, sz = 2) {
  x.fillStyle = base; x.fillRect(0, 0, n, n);
  for (let i = 0; i < k; i++) { const v = (trnd() - 0.5) * amt; x.fillStyle = v > 0 ? `rgba(255,255,255,${v})` : `rgba(0,0,0,${-v})`; x.fillRect(trnd() * n, trnd() * n, sz, sz); }
}
const TEX = {
  smooth: null,
  grass: canvasTex((x, n) => { speckle(x, n, '#d8d8d8', 0.35, 2600, 2); for (let i = 0; i < 300; i++) { x.strokeStyle = `rgba(255,255,255,${trnd() * 0.25})`; x.beginPath(); const a = trnd() * n, b = trnd() * n; x.moveTo(a, b); x.lineTo(a + (trnd() - 0.5) * 6, b - 5); x.stroke(); } }),
  ground: canvasTex((x, n) => speckle(x, n, '#cfcfcf', 0.4, 2000, 3)),
  slate: canvasTex((x, n) => { speckle(x, n, '#d0d0d0', 0.25, 900, 3); for (let i = 0; i < 9; i++) { x.strokeStyle = 'rgba(0,0,0,0.18)'; x.lineWidth = 1.5; x.beginPath(); x.moveTo(0, trnd() * n); x.lineTo(n, trnd() * n); x.stroke(); } }),
  concrete: canvasTex((x, n) => speckle(x, n, '#d4d4d4', 0.22, 2400, 1.5)),
  wood: canvasTex((x, n) => { x.fillStyle = '#d6d6d6'; x.fillRect(0, 0, n, n); for (let r = 0; r < 4; r++) { x.fillStyle = `rgba(0,0,0,${0.05 + trnd() * 0.08})`; x.fillRect(0, r * n / 4, n, n / 4); x.fillStyle = 'rgba(0,0,0,0.3)'; x.fillRect(0, r * n / 4, n, 2); } for (let i = 0; i < 60; i++) { x.strokeStyle = 'rgba(0,0,0,0.08)'; x.beginPath(); const y = trnd() * n; x.moveTo(0, y); x.bezierCurveTo(n / 3, y + 3, n * 2 / 3, y - 3, n, y); x.stroke(); } }),
  diamond: canvasTex((x, n) => { speckle(x, n, '#d0d0d0', 0.12, 600, 2); for (let i = 0; i < 8; i++) for (let j = 0; j < 8; j++) { const cx = i * 16 + (j % 2) * 8 + 4, cy = j * 16 + 4; x.fillStyle = 'rgba(255,255,255,0.45)'; x.fillRect(cx, cy, 7, 2.5); x.fillStyle = 'rgba(0,0,0,0.25)'; x.fillRect(cx, cy + 2.5, 7, 1.5); } }),
  metal: canvasTex((x, n) => { x.fillStyle = '#d2d2d2'; x.fillRect(0, 0, n, n); for (let i = 0; i < 260; i++) { x.strokeStyle = `rgba(${trnd() > 0.5 ? 255 : 0},${trnd() > 0.5 ? 255 : 0},${trnd() > 0.5 ? 255 : 0},0.0)`; } for (let i = 0; i < 400; i++) { x.fillStyle = `rgba(0,0,0,${trnd() * 0.06})`; x.fillRect(0, trnd() * n, n, 1); } }),
};
const MATS = {}; // 재질+색 → 재질 (색은 인스턴스 색)
function matFor(kind) {
  if (MATS[kind]) return MATS[kind];
  const map = TEX[kind] || null;
  const m = new THREE.MeshStandardMaterial({ map, roughness: kind === 'metal' ? 0.45 : (kind === 'smooth' ? 0.55 : 0.85), metalness: kind === 'metal' || kind === 'diamond' ? 0.35 : 0.0 });
  return (MATS[kind] = m);
}
const glassMat = new THREE.MeshStandardMaterial({ color: 0xa3d8f0, roughness: 0.05, metalness: 0.1, transparent: true, opacity: 0.55 });
// 색 이름 → [hex, 재질]
const LOOK = {
  grass: [0x6ab04c, 'grass'], dirt: [0x7a583c, 'ground'], sand: [0xdecf96, 'ground'], stone: [0x808086, 'slate'], stone2: [0x565c70, 'slate'],
  gold: [0xf0c83c, 'metal'], copper: [0xc4703c, 'metal'], iron: [0xb0a69c, 'metal'], leaf: [0x3c8c3c, 'grass'], trunk: [0x6e4b2d, 'wood'],
  steel: [0x6e7280, 'metal'], dark: [0x46484e, 'metal'], black: [0x1e1e22, 'metal'], magma: [0xff5a1a, 'neon'],
};
function look(name) { if (LOOK[name]) return LOOK[name]; if (typeof name === 'number') return [name, 'smooth']; return [COL[name] ?? 0xff00ff, 'smooth']; }

function voxelGroup(vox, opt = {}) {
  // vox: Map "x,y,z" -> 색 이름 또는 [hex, 재질]
  const g = new THREE.Group();
  const groups = {};
  for (const [k, v] of vox) {
    const [hex, kind] = Array.isArray(v) ? v : (v === 'glass' ? [0, 'glass'] : look(v));
    const kk = opt.material && kind === 'smooth' ? opt.material : kind;
    (groups[kk] ||= []).push([k, hex]);
  }
  const m4 = new THREE.Matrix4(), c = new THREE.Color();
  for (const [kind, list] of Object.entries(groups)) {
    let mat;
    if (kind === 'glass') mat = glassMat;
    else if (kind === 'neon') mat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    else mat = matFor(kind);
    const im = new THREE.InstancedMesh(boxGeo, mat, list.length);
    list.forEach(([k, hex], i) => {
      const [x, y, z] = k.split(',').map(Number);
      m4.makeTranslation(x, y, z); im.setMatrixAt(i, m4);
      c.setHex(hex); if (kind === 'neon') c.multiplyScalar(1.6); im.setColorAt(i, c);
    });
    im.castShadow = opt.shadow !== false && kind !== 'glass'; im.receiveShadow = true; g.add(im);
  }
  return g;
}

// ── 비행기 (게임의 기본틀 모양: FrameShapes 를 옮김. 기수 -z, 날개 x, 위 y) ──
function frameCells(P, kinds) {
  const cells = new Map(); const add = (x, y, z, part) => { const k = `${x},${y},${z}`; if (!cells.has(k)) cells.set(k, part); };
  for (let y = 0; y >= -(P.bh - 1); y--) for (let z = P.front; z <= P.back; z++) { const cut = -y; if (z >= P.front + cut && z <= P.back - cut) for (let x = 0; x <= P.bw; x++) add(x, y, z, 'body'); }
  for (let z = P.front + 3; z <= P.back - 2; z++) add(0, 1, z, 'body');
  const nk = kinds.nose || 'A';
  if (nk === 'A') { for (let i = 1; i <= P.nose; i++) { const w = Math.max(0, P.bw - Math.floor(i * (P.bw + 1) / (P.nose + 1))); const h = Math.max(1, P.bh - Math.floor(i * P.bh / (P.nose + 1))); for (let y = 0; y >= -(h - 1); y--) for (let x = 0; x <= w; x++) add(x, y, P.front - i, 'nose'); } }
  else if (nk === 'B') { const ln = P.nose + 3; for (let i = 1; i <= ln; i++) { const w = Math.max(0, P.bw - 1 - Math.floor(i * P.bw / ln)); const h = Math.max(1, P.bh - 1 - Math.floor(i * P.bh / ln)); for (let y = 0; y >= -(h - 1); y--) for (let x = 0; x <= w; x++) add(x, y, P.front - i, 'nose'); } }
  else { const ln = Math.max(2, P.nose - 2); for (let i = 1; i <= ln; i++) { const w = P.bw + 1 - Math.floor((i - 1) / 2); for (let y = 0; y >= -Math.max(0, P.bh - 2); y--) for (let x = 0; x <= w; x++) add(x, y, P.front - i, 'nose'); } }
  for (let i = 1; i <= P.span; i++) {
    const x = P.bw + i; const t = (i - 1) / Math.max(P.span - 1, 1);
    let z1, z2;
    if (kinds.wing === 'A') { z1 = P.wingZ; z2 = z1 + P.chord - 1 - Math.floor(t * 2); }
    else if (kinds.wing === 'C') { z2 = P.back - 1; const len = Math.max(1, Math.floor((P.chord + 3) * (1 - t) + 0.5)); z1 = z2 - len + 1; }
    else { const sh = Math.floor(t * (P.chord - 1) + 0.5); z1 = P.wingZ + sh; z2 = z1 + P.chord - 2; }
    z1 = Math.max(z1, P.front); z2 = Math.min(z2, P.back);
    const th = t < 0.4 ? P.wingT : 1;
    for (let y = 0; y >= -(th - 1); y--) for (let z = z1; z <= z2; z++) add(x, y, z, 'wing');
  }
  const z1 = P.back + 1, z2 = P.back + P.tail;
  for (let z = z1; z <= z2; z++) { const i = z - z1; const w = Math.max(0, P.bw - 1 - Math.floor(i * P.bw / P.tail)); for (let x = 0; x <= w; x++) add(x, 0, z, 'tail'); }
  const k = kinds.tail; const finX = k === 'B' ? Math.max(1, P.bw) : 0; const finZ1 = z2 - Math.max(1, Math.floor(P.tail / 2)); const finH = k === 'B' ? Math.max(1, P.fin - 2) : P.fin;
  for (let y = 1; y <= finH; y++) for (let z = finZ1 + Math.floor((y - 1) / 2); z <= z2; z++) add(finX, y, z, 'tail');
  const stabY = k === 'C' ? P.fin + 1 : 0; const stabZ1 = z2 - Math.max(1, Math.floor(P.tail / 3));
  for (let x = 1; x <= P.stab; x++) { const xx = k === 'C' ? x - 1 : P.bw - 1 + x; for (let z = stabZ1 + Math.floor(x / 3); z <= z2; z++) add(xx, stabY, z, 'tail'); }
  const full = new Map(); for (const [kk, v] of cells) { const [x, y, z] = kk.split(',').map(Number); full.set(`${x},${y},${z}`, v); full.set(`${-x},${y},${z}`, v); }
  return full;
}
const FRAMES = { // Config/FrameShapes 값 그대로
  small: { bw: 1, bh: 2, front: -3, back: 3, nose: 3, span: 6, chord: 3, wingZ: -1, wingT: 1, tail: 3, fin: 3, stab: 3, weapons: 2 },
  medium: { bw: 1, bh: 2, front: -4, back: 4, nose: 3, span: 9, chord: 4, wingZ: -1, wingT: 1, tail: 4, fin: 3, stab: 3, weapons: 2 },
  large: { bw: 2, bh: 2, front: -6, back: 6, nose: 3, span: 9, chord: 5, wingZ: -2, wingT: 2, tail: 5, fin: 3, stab: 3, weapons: 3 },
  xlarge: { bw: 2, bh: 3, front: -8, back: 8, nose: 4, span: 11, chord: 6, wingZ: -3, wingT: 2, tail: 6, fin: 5, stab: 5, weapons: 4 },
};
function avatar() {
  const g = new THREE.Group(); const sm = (c) => new THREE.MeshStandardMaterial({ color: c, roughness: 0.6 });
  const torso = new THREE.Mesh(new THREE.BoxGeometry(1.6, 1.6, 0.8), sm(0x1b1b22)); torso.position.y = 0.8; g.add(torso);
  const head = new THREE.Mesh(new THREE.CylinderGeometry(0.5, 0.5, 0.9, 20), sm(0xf5cd9b)); head.position.y = 2.1; g.add(head);
  const hair = new THREE.Mesh(new THREE.SphereGeometry(0.62, 16, 10, 0, Math.PI * 2, 0, Math.PI / 2), sm(0x7a4a1c)); hair.position.y = 2.35; g.add(hair);
  for (const s of [-1, 1]) { const arm = new THREE.Mesh(new THREE.BoxGeometry(0.75, 1.5, 0.75), sm(0x1b1b22)); arm.position.set(s * 1.2, 0.85, 0); g.add(arm); }
  g.scale.setScalar(0.55); return g;
}
function makePlane(o) {
  const P = FRAMES[o.frame || 'medium'];
  const cells = frameCells(P, { nose: o.noseKind || 'A', wing: o.wingKind || 'A', tail: o.tailKind || 'A' });
  const colors = { body: o.body || 'red', nose: o.nose || 'white', wing: o.wing || 'yellow', tail: o.tailColor || o.wing || 'yellow' };
  const vox = new Map();
  for (const [k, part] of cells) {
    let c = colors[part];
    if (o.stripe && part === 'wing') { const x = Math.abs(+k.split(',')[0]); if (x % 4 === 0) c = o.stripe; }
    vox.set(k, c);
  }
  const g = new THREE.Group();
  g.add(voxelGroup(vox, { material: o.material || 'smooth' }));
  // 조종석 = 아바타
  const av = avatar(); av.position.set(0, 0.9, P.front + 1); g.add(av);
  // 부스터 (꼬리 쪽 원통 + 빛나는 분사구)
  const bz = P.back - P.bh + 1, by = -P.bh;
  const boost = new THREE.Mesh(new THREE.CylinderGeometry(0.45, 0.45, 1.4, 20), matFor('metal').clone()); boost.material.color.setHex(0x464a54);
  boost.rotation.x = Math.PI / 2; boost.position.set(0, by, bz); g.add(boost);
  const flame = new THREE.Mesh(new THREE.CylinderGeometry(0.36, 0.36, 0.2, 20), new THREE.MeshBasicMaterial({ color: 0xffb040 })); flame.rotation.x = Math.PI / 2; flame.position.set(0, by, bz + 0.75); g.add(flame);
  addGlow(g, [0, by, bz + 1.0], 3.5, 0xff9630, 0.9);
  // 무기 (날개 위 짧은 막대)
  const gunCol = { cannon: 0x323438, missile: 0x963c32, laser: 0x3c78c8 }[o.weapon || 'missile'];
  for (let i = 1; i <= P.weapons; i++) { const wx = P.bw + 2 + Math.floor((i - 1) / 2) * 2, wy = -P.wingT, wz = P.wingZ + 1 + ((i - 1) % 2) * 2;
    for (const s of [-1, 1]) { const gun = new THREE.Mesh(new THREE.BoxGeometry(0.4, 0.4, 1.4), new THREE.MeshStandardMaterial({ color: gunCol, metalness: 0.4, roughness: 0.4 })); gun.position.set(s * wx, wy + 0.2, wz); g.add(gun); } }
  if (o.hit) { // 피격 구슬 (ForceField)
    const r = Math.max(P.span + P.bw, P.back - P.front) * 0.75;
    const sph = new THREE.Mesh(new THREE.SphereGeometry(r, 32, 20), new THREE.ShaderMaterial({ transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, uniforms: { col: { value: new THREE.Color(0xff7878) } },
      vertexShader: 'varying vec3 n; varying vec3 v; varying vec3 p; void main(){ n = normalize(normalMatrix*normal); vec4 mv = modelViewMatrix*vec4(position,1.0); v = normalize(-mv.xyz); p = position; gl_Position = projectionMatrix*mv; }',
      fragmentShader: 'uniform vec3 col; varying vec3 n; varying vec3 v; varying vec3 p; void main(){ float f = pow(1.0-abs(dot(n,v)),2.0); float s = 0.5+0.5*sin(p.x*3.0+p.y*2.0)*sin(p.z*3.0-p.y*2.5); gl_FragColor = vec4(col*(f*0.9+0.08+s*0.12), 1.0); }' }));
    g.add(sph);
  }
  return addModel(g, o);
}
function addModel(group, o) {
  group.position.fromArray(o.pos);
  const d = THREE.MathUtils.degToRad;
  group.rotation.order = 'YXZ';
  group.rotation.set(d(o.pitch || 0), d(o.yaw || 0), d(o.roll || 0));
  group.scale.setScalar(o.scale || 1);
  scene.add(group);
  return group;
}

function ball(r, color, kind = 'metal') {
  const m = kind === 'neon' ? new THREE.MeshBasicMaterial({ color: new THREE.Color(color).multiplyScalar(1.5) }) : matFor(kind).clone();
  if (kind !== 'neon') m.color = new THREE.Color(color);
  const s = new THREE.Mesh(new THREE.SphereGeometry(r, 28, 18), m); s.castShadow = kind !== 'neon'; return s;
}
function part(size, color, kind = 'metal') { const m = matFor(kind).clone(); m.color = new THREE.Color(color); const b = new THREE.Mesh(new THREE.BoxGeometry(...size), m); b.castShadow = true; return b; }
function makeDrone(o) { // 순찰 드론 (MobService patrolDrone)
  const r = o.r || 3; const g = new THREE.Group();
  g.add(ball(r * 0.55, 0xc84646));
  const eye = ball(r * 0.225, 0xff3c28, 'neon'); eye.position.set(0, 0, -r * 0.45); g.add(eye); addGlow(g, [0, 0, -r * 0.5], r * 1.2, 0xff3c28, 0.7);
  for (let i = 0; i < 4; i++) {
    const a = i * Math.PI / 2 + Math.PI / 4; const off = new THREE.Vector3(Math.cos(a), 0, Math.sin(a)).multiplyScalar(r * 0.9);
    const arm = part([r * 0.9, 0.4, 0.4], 0x3c3c42); arm.position.copy(off.clone().multiplyScalar(0.5)); arm.rotation.y = -a; g.add(arm);
    const rot = new THREE.Mesh(new THREE.CylinderGeometry(r * 0.4, r * 0.4, 0.3, 24), new THREE.MeshStandardMaterial({ color: 0x1e1e22, roughness: 0.5 })); rot.position.copy(off).add(new THREE.Vector3(0, 0.5, 0)); g.add(rot);
  }
  const gun = part([0.5, 0.5, r], 0x28282c); gun.position.set(0, -r * 0.4, -r * 0.5); g.add(gun);
  return addModel(g, o);
}
function makeBoss(o) { // 섬 수호자 (MobService guardian)
  const r = o.r || 10; const g = new THREE.Group();
  g.add(part([r * 1.1, r * 0.7, r * 1.6], 0xe6aa3c));
  for (const s of [-1, 1]) { const w = part([r * 1.6, r * 0.15, r * 0.7], 0x785a32); w.position.set(s * r * 1.2, 0, r * 0.1); g.add(w); }
  const core = ball(r * 0.225, 0xff5028, 'neon'); core.position.set(0, r * 0.3, -r * 0.5); g.add(core); addGlow(g, [0, r * 0.3, -r * 0.6], r * 1.6, 0xff6030, 0.8);
  const crown = part([r * 0.6, r * 0.4, r * 0.6], 0xffd250); crown.material.metalness = 0.8; crown.material.roughness = 0.25; crown.position.set(0, r * 0.5, r * 0.2); g.add(crown);
  return addModel(g, o);
}

// ── 섬 ──
function islandVox(o) {
  const R = o.R || 20, depth = o.depth || 14; const v = new Map();
  const ore = o.ores || ['gold', 'copper', 'iron'];
  const top = o.top || 'grass', sub = o.sub || 'dirt';
  for (let x = -R - 1; x <= R + 1; x++) for (let z = -R - 1; z <= R + 1; z++) {
    const d = Math.hypot(x, z * 1.05) + (rnd() - 0.5) * 1.6;
    if (d > R) continue;
    let h = 0;
    if (o.hills) h = Math.round(Math.max(0, (1 - d / R) * o.hills + Math.sin(x * 0.35) * 1.2 + Math.cos(z * 0.3) * 1.2));
    const dep = Math.floor((1 - d / R) * depth + rnd() * 2) + 2;
    for (let y = -dep; y <= h; y++) {
      let m = y === h ? (d > R - 1.6 && !o.hills ? 'sand' : top) : (y >= h - 2 ? sub : (y > -6 ? 'stone' : 'stone2'));
      if (y < h - 2 && rnd() < 0.05) m = ore[Math.floor(rnd() * ore.length)];
      v.set(`${x},${y},${z}`, m);
    }
  }
  if (o.craters) for (const [cx, cz, cr] of o.craters) for (const k of [...v.keys()]) {
    const [x, y, z] = k.split(',').map(Number); const dd = Math.hypot(x - cx, z - cz);
    if (dd < cr && y >= 1 - Math.floor((cr - dd) * 1.2) - 1) v.delete(k);
  }
  if (o.trees) for (let i = 0; i < o.trees; i++) {
    const a = rnd() * Math.PI * 2, r = rnd() * R * 0.75; const tx = Math.round(Math.cos(a) * r), tz = Math.round(Math.sin(a) * r);
    let ty = -99; for (let y = 12; y > -5; y--) if (v.has(`${tx},${y},${tz}`)) { ty = y; break; }
    if (ty === -99) continue;
    const th = 3 + Math.floor(rnd() * 2);
    for (let y = 1; y <= th; y++) v.set(`${tx},${ty + y},${tz}`, 'trunk');
    for (let x = -2; x <= 2; x++) for (let z = -2; z <= 2; z++) for (let y = 0; y < 3; y++) if (Math.abs(x) + Math.abs(z) + y < 4) v.set(`${tx + x},${ty + th + y},${tz + z}`, o.leaf || 'leaf');
  }
  return v;
}
function makeIsland(o) { const g = voxelGroup(islandVox(o)); g.scale.setScalar(o.block || 1); const w = new THREE.Group(); w.add(g); return addModel(w, o); }

// ── 구름 ──
const cloudMat = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.6, emissive: 0xe4edf6, emissiveIntensity: 0.35 });
function makeCloud(o) {
  const g = new THREE.Group(); const n = o.n || 9; const k = o.size || 10;
  for (let i = 0; i < n; i++) {
    const s = new THREE.Mesh(new THREE.SphereGeometry(k * (0.5 + rnd() * 0.6), 20, 14), cloudMat);
    s.position.set((rnd() - 0.5) * k * 3.2, (rnd() - 0.3) * k * 0.6, (rnd() - 0.5) * k * 1.6);
    s.scale.y = 0.7; g.add(s);
  }
  g.position.fromArray(o.pos); scene.add(g); return g;
}

// ── 빛·연기 ──
function radialTex(stops) {
  const c = document.createElement('canvas'); c.width = c.height = 128; const x = c.getContext('2d');
  const gr = x.createRadialGradient(64, 64, 0, 64, 64, 64);
  stops.forEach(([o, col]) => gr.addColorStop(o, col)); x.fillStyle = gr; x.fillRect(0, 0, 128, 128);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; return t;
}
const glowTex = radialTex([[0, 'rgba(255,255,255,1)'], [0.25, 'rgba(255,255,255,0.6)'], [1, 'rgba(255,255,255,0)']]);
const smokeTex = radialTex([[0, 'rgba(255,255,255,0.95)'], [0.5, 'rgba(255,255,255,0.55)'], [1, 'rgba(255,255,255,0)']]);
function addGlow(parent, pos, size, color, op = 1) {
  const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex, color, transparent: true, opacity: op, blending: THREE.AdditiveBlending, depthWrite: false }));
  sp.position.fromArray(pos); sp.scale.setScalar(size); parent.add(sp); return sp;
}
function puff(pos, size, color, op) {
  const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: smokeTex, color, transparent: true, opacity: op, depthWrite: false, fog: true }));
  sp.position.copy(pos); sp.scale.setScalar(size); scene.add(sp); return sp;
}

function makeMissile(o) { // CombatController onMissile: 금속 몸통 + 주황 빛 구슬 + 짧은 빛 꼬리(0.4초)
  const curve = new THREE.CatmullRomCurve3(o.path.map(p => new THREE.Vector3().fromArray(p)));
  const head = o.head ?? 1; const col = o.color || 0xff783c;
  const pos = curve.getPointAt(head), tan = curve.getTangentAt(head);
  const tl = o.trailLen || 0.22; const n = 40;
  for (let i = 0; i < n; i++) { // 꼬리: 머리에서 멀어질수록 투명
    const t = Math.max(0, head - tl * (i / n)); const p = curve.getPointAt(t);
    addGlow(scene, p.toArray(), 1.4 * (1 - i / n) + 0.3, col, 0.8 * (1 - i / n));
  }
  const g = new THREE.Group();
  const b = new THREE.Mesh(new THREE.BoxGeometry(0.7, 0.7, 2.6), Object.assign(matFor('metal').clone(), { color: new THREE.Color(0xe6e6eb) })); g.add(b);
  const gl = ball(0.4, col, 'neon'); gl.position.z = 1.4; g.add(gl); addGlow(g, [0, 0, 1.5], 3, col, 1);
  g.position.copy(pos); g.lookAt(pos.clone().sub(tan)); g.scale.setScalar(o.scale || 1.3);
  scene.add(g);
}

const fireTex = radialTex([[0, 'rgba(255,255,230,1)'], [0.3, 'rgba(255,200,90,0.95)'], [0.6, 'rgba(255,110,30,0.7)'], [1, 'rgba(200,40,10,0)']]);
function makeExplosion(o) { // 로블록스 기본 Explosion (불꽃 덩어리 + 빛) + 폭탄은 주황 네온 구슬·흰 고리
  const c = new THREE.Vector3().fromArray(o.pos); const R = o.size || 8;
  for (let i = 0; i < 10; i++) puff(c.clone().add(new THREE.Vector3(rnd() - 0.5, rnd() * 0.6, rnd() - 0.5).multiplyScalar(R * 1.4)), R * (0.7 + rnd() * 0.6), 0x707070, 0.35);
  for (let i = 0; i < 46; i++) {
    const d = new THREE.Vector3(rnd() - 0.5, rnd() - 0.5, rnd() - 0.5).normalize().multiplyScalar(R * Math.pow(rnd(), 0.6) * 0.9);
    const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: fireTex, color: [0xffc060, 0xff9a40, 0xff6a20, 0xe04010][i % 4], transparent: true, opacity: 0.95, blending: THREE.NormalBlending, depthWrite: false, fog: false }));
    sp.position.copy(c).add(d); sp.scale.setScalar(R * (0.5 + rnd() * 0.7)); sp.material.rotation = rnd() * 6; scene.add(sp);
  }
  addGlow(scene, c.toArray(), R * 3.0, 0xff7020, 0.55); addGlow(scene, c.toArray(), R * 0.9, 0xffe0a0, 0.6);
  if (o.bomb) { // MiningController showExplosion
    const fb = ball(R * 0.55, 0xffaa3c, 'neon'); fb.material.transparent = true; fb.material.opacity = 0.55; fb.position.copy(c); scene.add(fb);
    const ring = new THREE.Mesh(new THREE.TorusGeometry(R * 1.3, 0.25, 8, 64), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.5 }));
    ring.rotation.x = Math.PI / 2; ring.position.copy(c).add(new THREE.Vector3(0, 0.5, 0)); scene.add(ring);
  }
  // 날아가는 블록 (부서진 블록·비행기 조각)
  const cols = o.debris || [];
  for (let i = 0; i < (cols.length ? (o.pieces ?? 14) : 0); i++) {
    const dir = new THREE.Vector3(rnd() - 0.5, rnd() - 0.3, rnd() - 0.5).normalize();
    const p = c.clone().add(dir.multiplyScalar(R * (0.9 + rnd() * 1.4)));
    const [hex, kind] = look(cols[i % cols.length]);
    const m = new THREE.Mesh(boxGeo, Object.assign(matFor(kind).clone(), { color: new THREE.Color(hex) }));
    m.position.copy(p); m.rotation.set(rnd() * 6, rnd() * 6, rnd() * 6); m.scale.setScalar(o.pieceSize || 1.2); m.castShadow = true; scene.add(m);
  }
}

function makeTracers(o) {
  const a = new THREE.Vector3().fromArray(o.from), b = new THREE.Vector3().fromArray(o.to);
  const dir = b.clone().sub(a); const len = dir.length(); dir.normalize();
  const col = o.color || 0xffd040; const n = o.n || 10;
  for (let i = 0; i < n; i++) {
    const t = (i + rnd() * 0.5) / n; const p = a.clone().add(dir.clone().multiplyScalar(len * t));
    const m = new THREE.Mesh(new THREE.BoxGeometry(0.35, o.dash || 3, 0.35), new THREE.MeshBasicMaterial({ color: new THREE.Color(col).multiplyScalar(1.4) }));
    m.position.copy(p); m.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir); scene.add(m);
    addGlow(scene, p.toArray(), 1.6, col, 0.35);
  }
  
}

function makeLaser(o) {
  const a = new THREE.Vector3().fromArray(o.from), b = new THREE.Vector3().fromArray(o.to);
  const dir = b.clone().sub(a); const len = dir.length();
  const mid = a.clone().add(b).multiplyScalar(0.5); const q = new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir.clone().normalize());
  const col = o.color || 0x6ec8ff;
  for (const [r, c, op] of [[0.25, new THREE.Color(col).multiplyScalar(1.6), 1], [0.6, col, 0.35]]) {
    const m = new THREE.Mesh(new THREE.CylinderGeometry(r, r, len, 12, 1, true), new THREE.MeshBasicMaterial({ color: c, transparent: true, opacity: op, blending: THREE.AdditiveBlending, depthWrite: false }));
    m.position.copy(mid); m.quaternion.copy(q); scene.add(m);
  }
  addGlow(scene, o.to, 4, col, 0.8);
}

function makeBomb(o) {
  const g = new THREE.Group();
  const b = new THREE.Mesh(new THREE.SphereGeometry(1, 16, 12), new THREE.MeshStandardMaterial({ color: 0x2f3646, roughness: 0.4 })); b.scale.set(1, 1.4, 1); g.add(b);
  const band = new THREE.Mesh(new THREE.CylinderGeometry(1.02, 1.02, 0.4, 16), new THREE.MeshStandardMaterial({ color: COL.yellow })); g.add(band);
  addGlow(g, [0, 0, 0], 5, 0xffd060, 0.6);
  g.position.fromArray(o.pos); scene.add(g);
  if (o.dots) o.dots.forEach(p => addGlow(scene, p, 1.6, 0xffffff, 0.9));
}

function addTrailBehind(g, o) { /* 연기 내뿜는 손상 */
  g.updateMatrixWorld();
}

function speedLines(o) {
  const n = o.n || 30; const dir = new THREE.Vector3().fromArray(o.dir).normalize(); const c = new THREE.Vector3().fromArray(o.pos);
  for (let i = 0; i < n; i++) {
    const p = c.clone().add(new THREE.Vector3(rnd() - 0.5, rnd() - 0.5, rnd() - 0.5).multiplyScalar(o.spread || 30));
    const len = 6 + rnd() * 14;
    const m = new THREE.Mesh(new THREE.CylinderGeometry(0.05, 0.05, len, 4), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.35 + rnd() * 0.3, depthWrite: false }));
    m.position.copy(p); m.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir); scene.add(m);
  }
}

function floatingBlocks(o) {
  for (let i = 0; i < (o.n || 12); i++) {
    const p = new THREE.Vector3().fromArray(o.pos).add(new THREE.Vector3(rnd() - 0.5, rnd() - 0.5, rnd() - 0.5).multiplyScalar(o.spread || 20));
    const m = new THREE.Mesh(boxGeo, new THREE.MeshStandardMaterial({ color: COL[o.colors[i % o.colors.length]], roughness: 0.35, emissive: COL[o.colors[i % o.colors.length]], emissiveIntensity: 0.15 }));
    m.position.copy(p); m.rotation.set(rnd() * 6, rnd() * 6, rnd() * 6); m.scale.setScalar(o.scale || 1); m.castShadow = true; scene.add(m);
  }
}

const MAKERS = { plane: makePlane, drone: makeDrone, boss: makeBoss, island: makeIsland, cloud: makeCloud, missile: makeMissile, explosion: makeExplosion, tracers: makeTracers, laser: makeLaser, bomb: makeBomb, speed: speedLines, blocks: floatingBlocks };
for (const o of S.objects) MAKERS[o.type](o);

const composer = new EffectComposer(renderer);
composer.addPass(new RenderPass(scene, camera));
composer.addPass(new UnrealBloomPass(new THREE.Vector2(W, H), S.bloom ?? 0.35, 0.5, 0.92));
composer.addPass(new OutputPass());
composer.render();
window.DONE = true;
