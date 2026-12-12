const hero = { type: 'plane', frame: 'large', body: 'red', wing: 'yellow', nose: 'white', tailColor: 'yellow', weapon: 'missile', scale: 1.15 };
const clouds = (list) => list.map(([x, y, z, s]) => ({ type: 'cloud', pos: [x, y, z], size: s }));
module.exports = {
  // 로딩 1: 오른쪽 아래 내 비행기, 기관포로 초록 적 격추, 파란 적이 도망
  LB1: {
    seed: 5, fov: 46,
    camera: { pos: [-4, 14, 58], look: [-12, 8, -60] },
    shadowAt: [0, -50, -120],
    objects: [
      { type: 'island', R: 40, depth: 26, pos: [-60, -90, -230], trees: 18, hills: 5 },
      { type: 'island', R: 14, depth: 10, pos: [90, -40, -330], trees: 5 },
      ...clouds([[70, -30, -60, 15], [-110, -20, -150, 14], [30, 34, -400, 22], [40, -10, 10, 10]]),
      { ...hero, pos: [10, 0, 6], yaw: 8, pitch: 6, roll: -22, pods: true },
      { type: 'tracers', from: [6, 0, -6], to: [-2, 13, -64], n: 12, muzzles: [] },
      { type: 'tracers', from: [14, 0, -6], to: [0, 13, -64], n: 12, muzzles: [] },
      { type: 'plane', frame: 'medium', body: 'green', wing: 'white', trim: 'green', nose: 'white', pos: [-2, 14, -70], yaw: -30, roll: 40, pitch: 10, scale: 1.6 },
      { type: 'explosion', pos: [0, 15, -66], size: 3.4, pieces: 10, ring: false, debris: ['green', 'white'] },
      { type: 'explosion', pos: [-5, 13, -73], size: 2.2, pieces: 6, ring: false, debris: ['green', 'white'] },
      { type: 'plane', frame: 'medium', body: 'blue', wing: 'white', trim: 'navy', pos: [30, 30, -140], yaw: -60, roll: 45, pitch: 6, scale: 1.3 },
    ],
  },
  // 로딩 2: 옆에서 본 내 비행기(오른쪽 큼)가 미사일로 앞의 적 격추
  LB2: {
    seed: 3, fov: 40,
    camera: { pos: [24, 10, 104], look: [12, 14, 0] },
    shadowAt: [40, -40, -60],
    objects: [
      { type: 'island', R: 34, depth: 22, pos: [-20, -75, -150], trees: 14 },
      { type: 'island', R: 10, depth: 8, pos: [120, -20, -260], trees: 4 },
      ...clouds([[-60, -40, -80, 14], [80, -35, -120, 12], [-100, 40, -320, 20], [60, 35, -260, 16]]),
      { ...hero, pos: [40, 2, 30], yaw: 100, pitch: 10, roll: 16, scale: 1.45 },
      { type: 'missile', path: [[28, 3, 28], [20, 10, 18], [14, 17, 4], [18, 26, -8]], head: 0.97 },
      { type: 'missile', path: [[28, 1, 34], [20, 6, 26], [14, 13, 12], [17, 24, -4]], head: 0.6, puffs: 45 },
      { type: 'explosion', pos: [18, 27, -10], size: 7, debris: ['purple', 'white', 'dark'] },
      { type: 'plane', frame: 'medium', body: 'purple', wing: 'white', trim: 'purple', pos: [12, 22, -12], yaw: -100, roll: -70, pitch: -30 },
      { type: 'plane', frame: 'medium', body: 'blue', wing: 'white', trim: 'navy', pos: [30, 44, -90], yaw: -130, roll: -35 },
    ],
  },
  // 로딩 3: 정면에서 다가오는 내 비행기(오른쪽), 뒤에서 적이 폭발
  LB3: {
    seed: 23, fov: 38,
    camera: { pos: [-10, 18, 72], look: [-6, 12, 0] },
    shadowAt: [0, -40, -60],
    objects: [
      { type: 'island', R: 30, depth: 20, pos: [-110, -70, -180], trees: 10 },
      { type: 'island', R: 16, depth: 12, pos: [90, -30, -220], trees: 6 },
      ...clouds([[-70, -20, -100, 14], [70, 20, -170, 16], [0, -45, -60, 12]]),
      { ...hero, pos: [8, 4, 22], yaw: 200, pitch: -6, roll: 18, scale: 1.3 },
      { type: 'tracers', from: [4, 24, -40], to: [8, 8, 16], n: 8, color: 0xff5040, muzzles: [] },
      { type: 'plane', frame: 'medium', body: 'green', wing: 'white', trim: 'green', nose: 'white', pos: [2, 26, -48], yaw: 20, roll: 30, pitch: -10 },
      { type: 'plane', frame: 'medium', body: 'purple', wing: 'white', trim: 'purple', pos: [20, 16, -70], yaw: 10, roll: -50, pitch: 12 },
      { type: 'explosion', pos: [20, 16, -70], size: 6, debris: ['purple', 'white', 'dark'] },
      { type: 'missile', path: [[10, 4, 14], [14, 8, -20], [18, 13, -50], [20, 16, -66]], head: 0.97 },
    ],
  },
};
// icons: square, hero big
const sq = (s) => ({ ...s, w: 1024, h: 1024 });
module.exports.IB1 = sq({ ...module.exports.LB1, fov: 52, camera: { pos: [6, 12, 50], look: [2, 8, -60] } });
module.exports.IB2 = sq({ ...module.exports.LB2, fov: 50, camera: { pos: [40, 4, 80], look: [12, 18, 0] } });
module.exports.IB2 = sq({ ...module.exports.LB3, fov: 46, camera: { pos: [-2, 16, 60], look: [4, 15, 0] } });
