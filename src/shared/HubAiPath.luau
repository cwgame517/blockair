--!strict
-- AI 비행사의 길 (hublife1). 점 몇 개를 지나는 닫힌 곡선(Catmull-Rom)을 일정한 빠르기로 돈다.
-- 서버와 화면이 같은 점·같은 출발 시각으로 같은 자리를 계산한다 (서버는 사냥 판정, 화면은 그리기).
local HubAiPath = {}

export type Path = {
	points: { Vector3 },
	samples: { Vector3 },
	dist: { number }, -- samples[i] 까지 누적 거리
	length: number,
}

local STEPS = 20 -- 점 사이 한 구간을 몇 조각으로 나눌지

-- 구심(centripetal) Catmull-Rom: 점 간격이 고르지 않아도 꺾임·튀어 나감(위아래 출렁임)이 없다 (hublife1-2)
local function catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local function knot(a: Vector3, b: Vector3): number
		return math.max(math.sqrt((b - a).Magnitude), 1e-3)
	end
	local t0 = 0
	local t1 = t0 + knot(p0, p1)
	local t2 = t1 + knot(p1, p2)
	local t3 = t2 + knot(p2, p3)
	local u = t1 + (t2 - t1) * t
	local a1 = p0 * ((t1 - u) / (t1 - t0)) + p1 * ((u - t0) / (t1 - t0))
	local a2 = p1 * ((t2 - u) / (t2 - t1)) + p2 * ((u - t1) / (t2 - t1))
	local a3 = p2 * ((t3 - u) / (t3 - t2)) + p3 * ((u - t2) / (t3 - t2))
	local b1 = a1 * ((t2 - u) / (t2 - t0)) + a2 * ((u - t0) / (t2 - t0))
	local b2 = a2 * ((t3 - u) / (t3 - t1)) + a3 * ((u - t1) / (t3 - t1))
	return b1 * ((t2 - u) / (t2 - t1)) + b2 * ((u - t1) / (t2 - t1))
end

function HubAiPath.new(points: { Vector3 }): Path
	local n = #points
	local samples: { Vector3 } = {}
	for i = 1, n do
		local p0 = points[((i - 2) % n) + 1]
		local p1 = points[i]
		local p2 = points[(i % n) + 1]
		local p3 = points[((i + 1) % n) + 1]
		for s = 0, STEPS - 1 do
			table.insert(samples, catmull(p0, p1, p2, p3, s / STEPS))
		end
	end
	table.insert(samples, samples[1]) -- 닫기
	local dist = { 0 }
	for i = 2, #samples do
		dist[i] = dist[i - 1] + (samples[i] - samples[i - 1]).Magnitude
	end
	return { points = points, samples = samples, dist = dist, length = math.max(dist[#dist], 1) }
end

-- 길 위 거리 d 의 자리
function HubAiPath.at(path: Path, d: number): Vector3
	d = d % path.length
	local dist = path.dist
	local lo, hi = 1, #dist
	while hi - lo > 1 do
		local mid = (lo + hi) // 2
		if dist[mid] <= d then
			lo = mid
		else
			hi = mid
		end
	end
	local seg = dist[hi] - dist[lo]
	local a = if seg > 0 then (d - dist[lo]) / seg else 0
	return path.samples[lo]:Lerp(path.samples[hi], a)
end

-- 거리 d 의 자리와 방향 (기수는 앞, 도는 쪽으로 날개를 기울임)
function HubAiPath.cframe(path: Path, d: number): CFrame
	local pos = HubAiPath.at(path, d)
	local ahead = HubAiPath.at(path, d + 8)
	local fwd = ahead - pos
	if fwd.Magnitude < 1e-3 then
		fwd = Vector3.new(0, 0, -1)
	end
	fwd = fwd.Unit
	-- 조금 앞의 방향과 비교해 얼마나 도는지 → 날개 기울기
	local f1 = HubAiPath.at(path, d + 30) - HubAiPath.at(path, d + 22)
	local a = Vector3.new(fwd.X, 0, fwd.Z)
	local b = Vector3.new(f1.X, 0, f1.Z)
	local roll = 0
	if a.Magnitude > 1e-3 and b.Magnitude > 1e-3 then
		local turn = a.Unit:Cross(b.Unit).Y -- 왼쪽으로 돌면 +
		roll = math.clamp(turn * 3, -1, 1) * math.rad(40)
	end
	return CFrame.lookAt(pos, pos + fwd) * CFrame.Angles(0, 0, roll)
end

-- 출발 시각·빠르기로 지금 자리 (now 는 workspace:GetServerTimeNow())
function HubAiPath.cframeAt(path: Path, start: number, speed: number, now: number): CFrame
	return HubAiPath.cframe(path, math.max(0, now - start) * speed)
end

-- 속성으로 주고받기: "x,y,z;x,y,z;..." (소수 첫째 자리)
function HubAiPath.encode(points: { Vector3 }): string
	local parts = {}
	for _, p in points do
		table.insert(parts, string.format("%.1f,%.1f,%.1f", p.X, p.Y, p.Z))
	end
	return table.concat(parts, ";")
end

function HubAiPath.decode(s: string): { Vector3 }
	local out = {}
	for x, y, z in string.gmatch(s, "([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)") do
		table.insert(out, Vector3.new(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0))
	end
	return out
end

return HubAiPath
