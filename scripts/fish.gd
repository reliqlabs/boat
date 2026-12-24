class_name Fish

# A species is a number below COUNT. Species % KINDS.size() is how big it gets; its names have no say in that.
const VARIETIES := 20
const COUNT := 5 * VARIETIES

# mass range (kg), roll weight, pull (N), stamina (s); about a sardine, mackerel, cod, tuna and oarfish
const KINDS := [
	{min = 0.05, max = 0.2, weight = 40, pull = 5.0, stamina = 2.0},
	{min = 0.4, max = 2.0, weight = 30, pull = 25.0, stamina = 5.0},
	{min = 3.0, max = 15.0, weight = 18, pull = 80.0, stamina = 10.0},
	{min = 40.0, max = 180.0, weight = 9, pull = 450.0, stamina = 25.0},
	{min = 200.0, max = 450.0, weight = 3, pull = 900.0, stamina = 40.0},
]

static var names := names_in(0)  # [common, scientific] of every species in this sea


# The same sea has the same fish for everyone. tools/fish_names.py makes the names.
static func names_in(sea: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([sea, "fish"])
	var all: Array = preload("res://assets/fish_names.json").data
	var picked := {}
	while picked.size() < COUNT:
		picked[rng.randi_range(0, all.size() - 1)] = true
	return picked.keys().map(func(i: int) -> Array: return all[i])


static func kind(species: int) -> Dictionary:
	return KINDS[species % KINDS.size()]


static func roll() -> int:
	var total := 0
	for k in KINDS:
		total += k.weight
	var draw := randi()
	var pick := draw % total
	for i in KINDS.size():
		pick -= KINDS[i].weight
		if pick < 0:
			return i + KINDS.size() * (draw / total % VARIETIES)
	return 0


static func length(mass: float) -> float:
	return 0.45 * pow(mass, 1.0 / 3.0)
