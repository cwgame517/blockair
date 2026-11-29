--!strict
-- 몸통 블록이 아닌 맵 블록: 캐면 바로 효과. 원본: 성장 수치표 '코인 수입' 시트 (임시값)
-- id는 Blocks 와 겹치지 않게 200번대부터 쓴다 (섬 칸은 1바이트).
-- minePower: 이 블록을 한 방에 깨려면 필요한 채굴력 (몸통 블록은 Blocks 의 minePower)
return {
	-- 연료 블록(석탄·석유·우라늄, id 201~203)은 7단계에서 없앰 → 하늘의 연료 결정 (Config/Fuel)
	fuel = {} :: { { id: number, key: string, name: string, fuel: number, minePower: number } },
	treasure = {
		{ id = 211, key = "goldOre", name = "금광석", coins = 100, minePower = 2 },
		{ id = 212, key = "gem", name = "보석", coins = 400, minePower = 4 },
		{ id = 213, key = "bigGem", name = "큰 보석", coins = 1500, minePower = 7 },
	},
}
