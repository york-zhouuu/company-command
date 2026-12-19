extends RefCounted
## E1. Distances and durations are scenario units. Each health step is a hit.
const SECOND = 1000000
const STEP = 100000
const END = 30 * SECOND
const LINE = 55.0
const RANGE = 124.0
const POST_RANGE = 158.0
const NAME = ["北桥", "南桥"]
const Y = [56.0, 170.0]
const WALLS = [[Vector2(0,113),Vector2(460,113)]]
const POST = ["林川", "方原", "江澈", "许晴"]
const RESERVE = ["贺宁","陈越"]
const BLUE = POST + RESERVE
const STATS = ["p","hp","lane","ready","target","moving"]

# Pregame exercise variables. The two plan runs differ only in Chen's
# prior choice. The same delay applies to any new order judgment.
const MODES = ["常规接令","预先决定","到时复查","新增限制"]
static func exercise(mode: int) -> Dictionary:
	if mode==0: return {}
	var rule={"order_delay":2*SECOND,"plan":"reconsider" if mode==2 else "prepare"}
	return {"mode":mode,"rules":{RESERVE.back():rule},
		"plan":{"lane":0,"version":1,"text":"收到北桥预案启动信号后出发"}}

static func position(id: String, lane: int) -> Vector2:
	var i := RESERVE.find(id)
	return Vector2(102-i*4,Y[lane]+(-1 if i==0 else 1)*28)

static func unit(lane: int, x: float, y: float) -> Dictionary:
	return {"p":Vector2(x,y),"hp":2,"lane":lane,"ready":0,"target":"","moving":false}

static func setup(main: int, names: Dictionary = {}) -> Dictionary:
	var start := {}
	for lane in 2:
		var y: float = Y[lane]
		start[POST[lane*2]] = unit(lane,100,y-10)
		start[POST[lane*2+1]] = unit(lane,98,y+11)
		var slots := [[325,-10],[340,11],[360,-28],[376,28],[418,0]]
		for i in (slots.size() if main==lane else 2):
			var id := "敌"+("北" if lane==0 else "南")+str(i+1)
			start[names.get(id,id)] = unit(lane,slots[i][0],y+slots[i][1])
	start[RESERVE[0]] = unit(-1,34,96)
	start[RESERVE[1]] = unit(-1,34,130)
	return start

static func rows(world, ids: Array, at: int = -1) -> Dictionary:
	var result := {}
	for id in ids:
		result[id] = world.read(id,STATS,at)
	return result

static func verdict(rows_now: Dictionary) -> Dictionary:
	var down := [0,0]
	var hurt := [0,0]
	var crossed := [false,false]
	for id in rows_now:
		var u: Dictionary = rows_now[id]
		var side := 0 if id in BLUE else 1
		if u.hp==0:
			down[side] += 1
		elif u.hp==1:
			hurt[side] += 1
		if side==1 and u.p.x<=LINE:
			crossed[u.lane] = true
	return {"down":down,"hurt":hurt,"crossed":crossed,"held":not true in crossed}
