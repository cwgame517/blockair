const hero = { type: 'plane', body: 'red', wing: 'yellow', trim: 'red', nose: 'yellow' };
const clouds = (list) => list.map(([x, y, z, s]) => ({ type: 'cloud', pos: [x, y, z], size: s }));
module.exports = {
  // 1. 옆에서: 미사일 두 발이 적을 격추
  missile: {
    seed: 3, fov: 33,
    camera: { pos: [46, 11, 108], look: [48, 8, 0] },
    shadowAt: [40, -40, -60],
    objects: [
      { type: 'island', R: 34, depth: 22, pos: [60, -75, -150], trees: 14, craters: [[6, 4, 5]] },
      { type: 'island', R: 12, depth: 9, pos: [190, -20, -260], trees: 4 },
      { type: 'island', R: 9, depth: 7, pos: [-70, -25, -230], trees: 3 },
      ...clouds([[-20, -40, -80, 14], [130, -35, -120, 12], [200, 40, -320, 20], [10, 35, -260, 16]]),
      { ...hero, pos: [14, 0, 24], yaw: -80, pitch: 6, roll: -14, scale: 1.4 },
      { type: 'missile', path: [[26, -1, 20], [44, 3, 12], [64, 10, 0], [86, 16, -16]], head: 0.97 },
      { type: 'missile', path: [[26, -1, 28], [46, 1, 22], [66, 7, 8], [90, 16, -12]], head: 0.62, puffs: 45 },
      { type: 'explosion', pos: [88, 16, -18], size: 9, debris: ['purple', 'white', 'dark'] },
      { type: 'plane', body: 'blue', wing: 'white', trim: 'navy', pos: [110, 34, -80], yaw: 130, roll: 35 },
      { type: 'plane', body: 'purple', wing: 'white', trim: 'purple', pos: [92, 18, -22], yaw: 100, roll: 60, pitch: -20 },
      { type: 'speed', pos: [0, 0, 10], dir: [1, 0.05, 0], spread: 40, n: 12 },
    ],
  },
  // 2. 꼬리 잡기: 내 비행기 어깨 너머로 기관포가 적을 맞힘
  chase: {
    seed: 5, fov: 46,
    camera: { pos: [-22, 14, 42], look: [8, 6, -60] },
    shadowAt: [0, -50, -120],
    objects: [
      { type: 'island', R: 40, depth: 26, pos: [-20, -90, -230], trees: 18, hills: 5 },
      { type: 'island', R: 14, depth: 10, pos: [120, -30, -330], trees: 5 },
      ...clouds([[60, -40, -90, 15], [-90, -20, -150, 14], [30, 30, -400, 22]]),
      { ...hero, pos: [0, 0, 0], yaw: -4, pitch: 4, roll: 22, pods: true },
      { type: 'tracers', from: [-4, -1, -12], to: [14, 11, -64], n: 12, muzzles: [] },
      { type: 'tracers', from: [4, -1, -12], to: [16, 11, -64], n: 12, muzzles: [] },
      { type: 'plane', body: 'green', wing: 'white', trim: 'green', nose: 'white', pos: [16, 12, -70], yaw: 30, roll: -40, pitch: 10, scale: 1.6 },
      { type: 'explosion', pos: [18, 13, -66], size: 3.2, pieces: 10, ring: false, debris: ['green', 'white'] },
      { type: 'explosion', pos: [12, 12, -72], size: 2.2, pieces: 6, ring: false, debris: ['green', 'white'] },
      { type: 'speed', pos: [0, 0, 0], dir: [0, 0, 1], spread: 50, n: 14 },
    ],
  },
  // 3. 보스전: 섬 수호자와 비행기 여럿
  boss: {
    seed: 11, fov: 44, bloom: 0.45,
    sky: { top: 0x2a4fb0, mid: 0xf09a5a, bottom: 0xffd6a0, fog: 0xf0b890, sun: 0xffd090 },
    sun: [-0.7, 0.18, -0.7],
    camera: { pos: [-30, 8, 40], look: [20, 22, -60] },
    shadowAt: [20, 0, -60],
    objects: [
      { type: 'island', R: 36, depth: 24, pos: [30, -50, -90], trees: 10, hills: 6, craters: [[-8, 6, 5], [10, -4, 4]] },
      ...clouds([[-80, -30, -60, 14], [120, 10, -200, 18], [-40, 60, -300, 20]]),
      { type: 'boss', pos: [30, 28, -80], yaw: 160, scale: 2.2 },
      { ...hero, pos: [-8, 4, 6], yaw: -40, pitch: 10, roll: -25 },
      { type: 'laser', from: [-2, 4, -4], to: [24, 27, -66], color: 0x30f0ff },
      { type: 'plane', body: 'blue', wing: 'white', trim: 'navy', pos: [70, 40, -40], yaw: 220, roll: 30 },
      { type: 'missile', path: [[66, 38, -46], [55, 36, -60], [42, 32, -72]], head: 0.98, puffs: 30 },
      { type: 'plane', body: 'purple', wing: 'white', trim: 'purple', pos: [-5, 50, -110], yaw: 70, roll: -35 },
      { type: 'tracers', from: [2, 48, -104], to: [22, 36, -86], n: 8 },
      { type: 'explosion', pos: [42, 33, -72], size: 6, debris: ['stone', 'stone2', 'grass'] },
      { type: 'explosion', pos: [21, 23, -70], size: 4, pieces: 10, ring: false, debris: ['stone', 'grass'] },
    ],
  },
  // 4. 드론 사냥: 레이저로 드론 격추, 섬 위
  drones: {
    seed: 17, fov: 42,
    camera: { pos: [-26, 9, 56], look: [-27, 1, 0] },
    shadowAt: [-30, -30, -40],
    objects: [
      { type: 'island', R: 38, depth: 22, pos: [-30, -40, -60], trees: 22, hills: 4 },
      ...clouds([[-110, -10, -150, 16], [60, 20, -260, 20], [40, -50, -40, 12]]),
      { ...hero, pos: [0, 2, 4], yaw: 90, pitch: -3, roll: 14 },
      { type: 'laser', from: [-8, 1.6, 4], to: [-52, -1, -2], color: 0xff40d0 },
      { type: 'drone', pos: [-54, -1, -3], yaw: -90, roll: 25, scale: 1.5 },
      { type: 'explosion', pos: [-54, -1, -3], size: 5.5, pieces: 16, debris: ['dark', 'steel', 'black'] },
      { type: 'drone', pos: [-40, 14, -30], yaw: -60, scale: 1.5 },
      { type: 'drone', pos: [-75, 12, -40], yaw: -40, scale: 1.5 },
      { type: 'drone', pos: [-10, 18, -55], yaw: -80, scale: 1.5 },
      { type: 'blocks', pos: [-54, -4, -2], spread: 18, n: 10, colors: ['gold', 'copper', 'iron'], scale: 0.9 },
    ],
  },
  // 5. 편대: 정면으로 다가오는 3대, 뒤에 폭발
  squad: {
    seed: 23, fov: 38,
    camera: { pos: [10, 20, 66], look: [0, 8, 0] },
    shadowAt: [0, -40, -60],
    objects: [
      { type: 'island', R: 30, depth: 20, pos: [-110, -70, -180], trees: 10 },
      { type: 'island', R: 16, depth: 12, pos: [90, -30, -220], trees: 6 },
      ...clouds([[-70, -20, -100, 14], [70, 20, -170, 16], [0, -45, -60, 12]]),
      { ...hero, pos: [0, 4, 14], yaw: 205, pitch: -6, roll: -14 },
      { type: 'plane', body: 'blue', wing: 'white', trim: 'navy', pos: [-24, 9, -6], yaw: 200, pitch: -4, roll: -18 },
      { type: 'plane', body: 'purple', wing: 'white', trim: 'purple', pos: [24, 10, -8], yaw: 210, pitch: -4, roll: -8 },
      { type: 'explosion', pos: [-34, 18, -90], size: 10, debris: ['dark', 'red', 'steel'] },
      { type: 'explosion', pos: [44, 14, -120], size: 7, debris: ['dark', 'steel'] },
      { type: 'speed', pos: [0, 8, 30], dir: [0, 0, 1], spread: 60, n: 16 },
    ],
  },
  // 6. 채굴+전투: 폭탄으로 섬을 부수는데 드론이 덤빔
  mining: {
    seed: 31, fov: 44,
    camera: { pos: [30, 12, 44], look: [-4, -6, -20] },
    shadowAt: [-6, -20, -40],
    objects: [
      { type: 'island', R: 36, depth: 24, pos: [-6, -26, -40], trees: 14, hills: 3, craters: [[-6, -2, 6], [8, 10, 4]] },
      ...clouds([[-90, -30, -150, 16], [100, 10, -220, 20]]),
      { ...hero, pos: [6, 6, 10], yaw: 135, pitch: -8, roll: 14 },
      { type: 'bomb', pos: [-6, 4, 4], dots: [[2, 9, 12], [-1, 9, 9], [-4, 7, 6]] },
      { type: 'explosion', pos: [-12, -22, -42], size: 7, debris: ['grass', 'dirt', 'stone', 'gold'] },
      { type: 'blocks', pos: [-12, -14, -42], spread: 26, n: 18, colors: ['gold', 'copper', 'iron', 'dirt', 'grass'] },
      { type: 'drone', pos: [30, 10, -60], yaw: -140, roll: 10 },
      { type: 'tracers', from: [28, 10, -56], to: [10, 7, -2], n: 8, color: 0xff5040, muzzles: [[28, 10, -57]] },
    ],
  },
};
