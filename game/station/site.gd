extends RefCounted
## Local coordinates in the station plan. Movement is sampled every 50 ms.
const STEP = 50000
const SECOND = 1000000
const FINISH = 20 * SECOND
const EXIT_X = 672
const START = Vector2i(120,230)
const DOOR_LEFT = 348
const DOOR_RIGHT = 372

static func initial() -> Dictionary:
	return {
		"team":{"x":START.x, "y":START.y, "seat":"", "limits":{}, "blocked":false},
		"door":{"x":360, "top":130, "bottom":270, "open":true, "jam":false},
		"manual":{"x":360,"top":306,"bottom":362,"open":true, "jam":false},
		"truck":{"x":600,"y":162,"power":true},
		"seat":{"x":600,"y":162,"occupant":"driver"},
		"driver":{"x":600,"y":162,"seat":"seat","limits":{}},
		"rack":{"unit":"radio","vehicle":"truck"},
		"radio":{"mount":"rack","holder":"","send":true,"receive":true},
		"round":{"x":40,"y":162,"state":"waiting"},
	}

static func note(text: String, extra: Dictionary = {}) -> Dictionary:
	return extra.merged({"text":text})
