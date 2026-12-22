class_name Fish

# name, mass range (kg), roll weight, pull (N), stamina (s)
const KINDS := [
	{name = "sardine", min = 0.05, max = 0.2, weight = 40, pull = 5.0, stamina = 2.0},
	{name = "mackerel", min = 0.4, max = 2.0, weight = 30, pull = 25.0, stamina = 5.0},
	{name = "cod", min = 3.0, max = 15.0, weight = 18, pull = 80.0, stamina = 10.0},
	{name = "tuna", min = 40.0, max = 180.0, weight = 9, pull = 450.0, stamina = 25.0},
	{name = "oarfish", min = 200.0, max = 450.0, weight = 3, pull = 900.0, stamina = 40.0},
]


static func roll() -> int:
	var total := 0
	for k in KINDS:
		total += k.weight
	var pick := randi_range(1, total)
	for i in KINDS.size():
		pick -= KINDS[i].weight
		if pick <= 0:
			return i
	return 0


static func length(mass: float) -> float:
	return 0.45 * pow(mass, 1.0 / 3.0)
