class_name GameRandom
## Random number generators for the game. Normally each one is seeded at
## random; set `seed` to a fixed value (tests, sample-tank building) and
## every generator made after that is seeded from it, so runs repeat exactly.

static var seed := -1
static var _count := 0


static func make() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	if seed >= 0:
		_count += 1
		rng.seed = hash(seed * 1000003 + _count)
	else:
		rng.randomize()
	return rng
