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
    void main(){ float h = vd.y; vec3 c = h>0.0 ? mix(mid, top, smoothstep(0.0,0.6,h)) : mix(mid, bot, smoothstep(0.0,0.35,-h));
      float s = max(dot(vd, sun),0.0); c += sunCol*(pow(s,600.0)*2.5 + pow(s,12.0)*0.35);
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

// ── 블록 묶음 (레고풍) ──
const boxGeo = new RoundedBoxGeometry(1, 1, 1, 2, 0.08);
const studGeo = new THREE.CylinderGeometry(0.28, 0.28, 0.18, 14);
studGeo.translate(0, 0.59, 0);
const glassMat = new THREE.MeshStandardMaterial({ color: COL.glass, roughness: 0.1, metalness: 0.2, transparent: true, opacity: 0.85, emissive: 0x1a5f88, emissiveIntensity: 0.25 });

function voxelGroup(vox, opt = {}) {
  // vox: Map key "x,y,z" -> color name  (y up)
  const g = new THREE.Group();
  const keys = [...vox.keys()];
  const solid = keys.filter(k => vox.get(k) !== 'glass');
  const glass = keys.filter(k => vox.get(k) === 'glass');
  const mat = new THREE.MeshStandardMaterial({ roughness: 0.42, metalness: 0.04, emissive: opt.emissive || 0x000000 });
  const im = new THREE.InstancedMesh(boxGeo, mat, Math.max(solid.length, 1));
  const studKeys = opt.studs === false ? [] : solid.filter(k => { const [x, y, z] = k.split(',').map(Number); return !vox.has(`${x},${y + 1},${z}`); });
  const sm = new THREE.InstancedMesh(studGeo, mat, Math.max(studKeys.length, 1));
  const m4 = new THREE.Matrix4(), c = new THREE.Color();
  solid.forEach((k, i) => {
    const [x, y, z] = k.split(',').map(Number);
    m4.makeTranslation(x, y, z); im.setMatrixAt(i, m4);
    c.setHex(COL[vox.get(k)] ?? 0xff00ff); im.setColorAt(i, c);
  });
  studKeys.forEach((k, i) => {
    const [x, y, z] = k.split(',').map(Number);
    m4.makeTranslation(x, y, z); sm.setMatrixAt(i, m4);
    c.setHex(COL[vox.get(k)] ?? 0xff00ff); sm.setColorAt(i, c);
  });
  if (!solid.length) im.count = 0;
  if (!studKeys.length) sm.count = 0;
  for (const m of [im, sm]) { m.castShadow = opt.shadow !== false; m.receiveShadow = true; g.add(m); }
  glass.forEach(k => { const [x, y, z] = k.split(',').map(Number); const b = new THREE.Mesh(boxGeo, glassMat); b.position.set(x, y, z); g.add(b); });
  return g;
}

// ── 비행기 (기수 -z, 날개 x, 위 y) ──
function planeVox(p) {
  const body = p.body || 'red', wing = p.wing || 'yellow', trim = p.trim || body, nose = p.nose || wing;
  const v = new Map(); const put = (x, y, z, m) => v.set(`${x},${y},${z}`, m);
  // 앞 = -z. 원래 y(0..9 뒤→앞)를 z = -y 로
  for (let f = 0; f < 10; f++) for (let x = -1; x <= 1; x++) for (let h = 0; h < 2; h++) put(x, h, -f, body);
  for (let x = -1; x <= 1; x++) for (let h = 0; h < 2; h++) put(x, h, -10, nose);
  put(0, 0, -11, 'dark'); put(0, 1, -11, 'dark');
  for (const f of [5, 6, 7]) put(0, 2, -f, 'glass');
  put(-1, 2, -7, body); put(1, 2, -7, body); put(-1, 2, -4, body); put(1, 2, -4, body); put(0, 2, -4, body);
  const span = p.span || 8;
  for (let x = -span; x <= span; x++) { if (Math.abs(x) < 2) continue; for (let f = 4; f < 8; f++) put(x, 0, -f, Math.abs(x) >= span ? trim : (Math.abs(x) === 5 ? trim : wing)); }
  if (p.pods) for (const x of [-4, 4]) for (let f = 5; f < 9; f++) put(x, -1, -f, 'dark');
  for (let x = -4; x <= 4; x++) { if (Math.abs(x) < 2) continue; for (let f = 0; f < 2; f++) put(x, 1, -f, Math.abs(x) < 4 ? wing : trim); }
  for (let h = 2; h < 5; h++) for (let f = 0; f < (h < 4 ? 3 : 2); f++) put(0, h, -f, h < 4 ? trim : wing);
  return v;
}

function propeller(spin = 0) {
  const g = new THREE.Group();
  const disc = new THREE.Mesh(new THREE.CircleGeometry(3.6, 40), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.13, side: THREE.DoubleSide, depthWrite: false }));
  g.add(disc);
  const ring = new THREE.Mesh(new THREE.RingGeometry(3.45, 3.6, 48), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.22, side: THREE.DoubleSide, depthWrite: false }));
  g.add(ring);
  const blade = new THREE.Mesh(new RoundedBoxGeometry(0.6, 7, 0.2, 2, 0.1), new THREE.MeshStandardMaterial({ color: 0x2b2f3a, transparent: true, opacity: 0.55 }));
  blade.rotation.z = spin; g.add(blade);
  const hub = new THREE.Mesh(new THREE.SphereGeometry(0.7, 16, 12), new THREE.MeshStandardMaterial({ color: COL.yellow, roughness: 0.3 }));
  g.add(hub);
  return g;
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

function makePlane(o) {
  const g = new THREE.Group();
  const v = voxelGroup(planeVox(o), o);
  v.position.set(0, -0.5, 5); // 가운데쯤
  g.add(v);
  const pr = propeller(o.spin ?? rnd() * 3); pr.position.set(0, 0.5, -6.6); g.add(pr);
  if (o.smoke) addTrailBehind(g, o);
  return addModel(g, o);
}

function makeDrone(o) {
  const v = new Map(); const put = (x, y, z, m) => v.set(`${x},${y},${z}`, m);
  for (let x = -2; x <= 2; x++) for (let z = -2; z <= 2; z++) for (let y = 0; y < 2; y++) if (Math.abs(x) + Math.abs(z) < 4) put(x, y, z, y ? 'steel' : 'dark');
  put(0, 2, 0, 'steel'); put(0, 1, -3, 'black');
  for (const [x, z] of [[-3, -3], [3, -3], [-3, 3], [3, 3]]) { put(x, 1, z, 'dark'); put(Math.sign(x) * 2 === x ? x : x - Math.sign(x), 1, z - Math.sign(z), 'dark'); }
  const g = new THREE.Group();
  g.add(voxelGroup(v, o));
  const eye = new THREE.Mesh(new THREE.SphereGeometry(0.55, 16, 12), new THREE.MeshBasicMaterial({ color: 0xff2a2a }));
  eye.position.set(0, 0.6, -3.5); g.add(eye);
  addGlow(g, [0, 0.6, -3.6], 4, 0xff3030, 0.9);
  for (const [x, z] of [[-3, -3], [3, -3], [-3, 3], [3, 3]]) {
    const r = new THREE.Mesh(new THREE.CircleGeometry(1.8, 24), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.3, side: THREE.DoubleSide, depthWrite: false }));
    r.rotation.x = -Math.PI / 2; r.position.set(x, 1.7, z); g.add(r);
  }
  return addModel(g, o);
}

function makeBoss(o) {
  // 섬 수호자: 떠 있는 돌 요새 + 빛나는 핵 + 포탑 팔
  const v = new Map(); const put = (x, y, z, m) => v.set(`${x},${y},${z}`, m);
  for (let x = -6; x <= 6; x++) for (let y = -5; y <= 6; y++) for (let z = -6; z <= 6; z++) {
    const r = Math.hypot(x, y * 1.1, z);
    if (r < 6.6 && r > 4.2) put(x, y, z, (x + y + z) % 4 === 0 ? 'stone2' : (y > 4 ? 'grass' : 'stone'));
  }
  for (let x = -2; x <= 2; x++) for (let y = -2; y <= 2; y++) v.delete(`${x},${y},-6`), v.delete(`${x},${y},-5`);
  for (const s of [-1, 1]) for (let i = 7; i <= 11; i++) { put(s * i, 0, 0, 'dark'); put(s * i, 1, 0, 'steel'); if (i > 9) { put(s * i, 0, -1, 'dark'); put(s * i, 0, -2, 'magma'); } }
  for (let y = 7; y <= 9; y++) put(0, y, 0, 'gold'); put(-1, 8, 0, 'gold'); put(1, 8, 0, 'gold');
  const g = new THREE.Group();
  g.add(voxelGroup(v, o));
  const core = new THREE.Mesh(new THREE.SphereGeometry(3.2, 32, 24), new THREE.MeshBasicMaterial({ color: 0xffa040 }));
  core.position.set(0, 0, -3.5); g.add(core);
  addGlow(g, [0, 0, -4], 22, 0xff8a20, 1.0);
  for (const s of [-1, 1]) addGlow(g, [s * 11, 0, -2.8], 5, 0xff5020, 0.9);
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
      let m = y === h ? top : (y >= h - 2 ? sub : ((x + y + z) % 3 ? 'stone' : 'stone2'));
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
function makeIsland(o) { return addModel(voxelGroup(islandVox(o), { studs: o.studs !== false }), o); }

// ── 구름 ──
const cloudMat = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 1, emissive: 0xd6e8f8, emissiveIntensity: 0.5 });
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

function makeMissile(o) {
  // 경로: points (곡선), 미사일은 끝(t=head)에, 연기는 처음→머리
  const curve = new THREE.CatmullRomCurve3(o.path.map(p => new THREE.Vector3().fromArray(p)));
  const head = o.head ?? 1;
  const n = o.puffs || 70;
  for (let i = 0; i < n; i++) {
    const t = (i / n) * head; const p = curve.getPointAt(t);
    p.add(new THREE.Vector3(rnd() - 0.5, rnd() - 0.5, rnd() - 0.5).multiplyScalar(0.4 + (head - t) * 1.5));
    const age = (head - t) / head;
    puff(p, (o.trail || 2.0) * (0.55 + age * 1.3), 0xffffff, 0.6 * Math.pow(1 - age, 1.3) + 0.04);
  }
  const pos = curve.getPointAt(head), tan = curve.getTangentAt(head);
  const g = new THREE.Group();
  const bodyM = new THREE.MeshStandardMaterial({ color: 0xf2f4f8, roughness: 0.3 });
  const b = new THREE.Mesh(new THREE.CylinderGeometry(0.45, 0.45, 3.2, 14), bodyM); b.rotation.x = Math.PI / 2; g.add(b);
  const tip = new THREE.Mesh(new THREE.ConeGeometry(0.45, 1.1, 14), new THREE.MeshStandardMaterial({ color: COL.red })); tip.rotation.x = -Math.PI / 2; tip.position.z = -2.15; g.add(tip);
  for (let i = 0; i < 4; i++) { const f = new THREE.Mesh(new THREE.BoxGeometry(0.08, 1.0, 0.8), new THREE.MeshStandardMaterial({ color: COL.red })); f.position.z = 1.3; f.rotation.z = i * Math.PI / 2; f.translateY(0.6); g.add(f); }
  addGlow(g, [0, 0, 1.9], 4.5, 0xffa030, 1); addGlow(g, [0, 0, 1.8], 2, 0xffffff, 1);
  g.position.copy(pos); g.lookAt(pos.clone().sub(tan)); g.scale.setScalar(o.scale || 1);
  scene.add(g);
}

function makeExplosion(o) {
  const c = new THREE.Vector3().fromArray(o.pos); const R = o.size || 8;
  // 어두운 연기 (뒤)
  for (let i = 0; i < 22; i++) puff(c.clone().add(new THREE.Vector3(rnd() - 0.5, rnd() - 0.1, rnd() - 0.5).multiplyScalar(R * 1.9)), R * (0.9 + rnd() * 0.9), 0x4a4644, 0.6);
  // 불덩이
  const fm = (col) => new THREE.MeshStandardMaterial({ color: col, emissive: col, emissiveIntensity: 0.75, roughness: 1, fog: false });
  for (let i = 0; i < 34; i++) {
    const s = new THREE.Mesh(new THREE.SphereGeometry(R * (0.18 + rnd() * 0.3), 18, 12), fm([0xff5a0a, 0xff8a12, 0xffc02a, 0xe8380a][i % 4]));
    s.position.copy(c).add(new THREE.Vector3(rnd() - 0.5, rnd() - 0.5, rnd() - 0.5).multiplyScalar(R * 1.1)); scene.add(s);
  }
  const core = new THREE.Mesh(new THREE.SphereGeometry(R * 0.45, 24, 16), fm(0xfff6d0)); core.position.copy(c); scene.add(core);
  addGlow(scene, c.toArray(), R * 4.5, 0xff8a20, 0.7); addGlow(scene, c.toArray(), R * 1.6, 0xffffff, 0.8);
  // 충격파 고리
  if (o.ring) {
    const ring = new THREE.Mesh(new THREE.RingGeometry(R * 1.9, R * 2.05, 64), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.3, side: THREE.DoubleSide, blending: THREE.AdditiveBlending, depthWrite: false }));
    ring.position.copy(c); ring.lookAt(camera.position); ring.rotateX(0.5); scene.add(ring);
  }
  // 날아가는 블록 파편
  const cols = o.debris || ['red', 'yellow', 'dark', 'purple'];
  for (let i = 0; i < (o.pieces ?? 26); i++) {
    const dir = new THREE.Vector3(rnd() - 0.5, rnd() - 0.35, rnd() - 0.5).normalize();
    const p = c.clone().add(dir.multiplyScalar(R * (1.0 + rnd() * 1.8)));
    const m = new THREE.Mesh(boxGeo, new THREE.MeshStandardMaterial({ color: COL[cols[i % cols.length]], roughness: 0.4 }));
    m.position.copy(p); m.rotation.set(rnd() * 6, rnd() * 6, rnd() * 6); m.scale.setScalar(0.7 + rnd() * 0.8); m.castShadow = true; scene.add(m);
    // 작은 연기 꼬리
    for (let j = 1; j < 4; j++) puff(p.clone().sub(dir.clone().multiplyScalar(j * 0.9)), 1.2 + j * 0.3, 0x6a6460, 0.35 / j);
  }
}

function makeTracers(o) {
  const a = new THREE.Vector3().fromArray(o.from), b = new THREE.Vector3().fromArray(o.to);
  const dir = b.clone().sub(a); const len = dir.length(); dir.normalize();
  const col = o.color || 0xffd040; const n = o.n || 10;
  for (let i = 0; i < n; i++) {
    const t = (i + rnd() * 0.5) / n; const p = a.clone().add(dir.clone().multiplyScalar(len * t));
    const m = new THREE.Mesh(new THREE.CylinderGeometry(0.16, 0.16, o.dash || 3, 6), new THREE.MeshBasicMaterial({ color: col }));
    m.position.copy(p); m.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir); scene.add(m);
    addGlow(scene, p.toArray(), 2.4, col, 0.55);
  }
  for (const s of o.muzzles || [o.from]) { addGlow(scene, s, 6, 0xffc040, 1); addGlow(scene, s, 2.5, 0xffffff, 1); }
}

function makeLaser(o) {
  const a = new THREE.Vector3().fromArray(o.from), b = new THREE.Vector3().fromArray(o.to);
  const dir = b.clone().sub(a); const len = dir.length();
  const mid = a.clone().add(b).multiplyScalar(0.5); const q = new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir.clone().normalize());
  const col = o.color || 0x30f0ff;
  for (const [r, c, op] of [[0.22, 0xffffff, 1], [0.6, col, 0.8], [1.4, col, 0.25]]) {
    const m = new THREE.Mesh(new THREE.CylinderGeometry(r, r, len, 12, 1, true), new THREE.MeshBasicMaterial({ color: c, transparent: true, opacity: op, blending: THREE.AdditiveBlending, depthWrite: false }));
    m.position.copy(mid); m.quaternion.copy(q); scene.add(m);
  }
  addGlow(scene, o.from, 7, col, 1); addGlow(scene, o.to, 10, col, 1); addGlow(scene, o.to, 4, 0xffffff, 1);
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
