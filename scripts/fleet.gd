class_name Fleet

enum { PRAM, DINGHY, KETCH, SCHOONER }

# length and beam in m; depth scales the hull's height; mass in kg; board is the centerboard's z.
# masts are (z, height). Every mast has a halyard and every sail its own sheet, so a boat that carries
# more people also takes more of them to sail. Every mast also has a hook, with a lantern on it at the start.
# A sail with a tack is a headsail set ahead of its mast; the others swing on a boom at height low.
# foot is the length of a sail's lower edge, area is in m2, gear is what lies aboard at the start.
const KINDS := [
	{
		name = "pram", length = 2.4, beam = 1.0, depth = 0.7, mass = 35.0, board = -0.22,
		masts = [Vector2(-0.45, 3.2)],
		sails = [{name = "main", mast = 0, area = 2.6, foot = 1.4, low = 0.6}],
		gear = [Items.BUCKET],
	},
	{
		name = "dinghy", length = 3.8, beam = 1.5, depth = 1.0, mass = 110.0, board = -0.35,
		masts = [Vector2(-0.7, 5.0)],
		sails = [
			{name = "main", mast = 0, area = 6.0, foot = 2.2, low = 0.75},
			{name = "jib", mast = 0, area = 2.0, foot = 1.5, low = 0.25, tack = -1.85, high = 4.4},
		],
		gear = [Items.BUCKET, Items.ROD],
	},
	{
		name = "ketch", length = 6.5, beam = 2.3, depth = 1.5, mass = 600.0, board = -0.2,
		masts = [Vector2(-1.0, 8.0), Vector2(2.0, 5.6)],
		sails = [
			{name = "main", mast = 0, area = 12.0, foot = 2.7, low = 1.15},
			{name = "mizzen", mast = 1, area = 4.5, foot = 1.7, low = 1.1},
			{name = "jib", mast = 0, area = 5.5, foot = 1.9, low = 0.35, tack = -3.15, high = 7.0},
		],
		gear = [Items.BUCKET, Items.BUCKET, Items.ROD],
	},
	{
		name = "schooner", length = 10.0, beam = 3.2, depth = 2.2, mass = 2500.0, board = -0.5,
		masts = [Vector2(-2.6, 10.0), Vector2(0.2, 12.0), Vector2(3.3, 8.0)],
		sails = [
			{name = "fore", mast = 0, area = 12.0, foot = 2.4, low = 1.3},
			{name = "main", mast = 1, area = 17.0, foot = 2.7, low = 1.35},
			{name = "mizzen", mast = 2, area = 8.0, foot = 2.1, low = 1.3},
			{name = "jib", mast = 0, area = 7.5, foot = 2.0, low = 0.5, tack = -4.9, high = 9.2},
			{name = "staysail", mast = 0, area = 5.0, foot = 1.3, low = 0.5, tack = -3.95, high = 7.0},
		],
		gear = [Items.BUCKET, Items.BUCKET, Items.BUCKET, Items.ROD, Items.ROD],
	},
]

# [kind, side of the dock, metres out from the shoreline], smallest boats nearest the beach.
# The room between them lets a boat with the wind astern turn out before she runs into the next.
const BERTHS := [
	[PRAM, -1.0, 13.2], [DINGHY, -1.0, 21.5], [SCHOONER, -1.0, 35.5],
	[PRAM, 1.0, 13.2], [DINGHY, 1.0, 21.5], [KETCH, 1.0, 34.0],
]
const DOCK_GEAR := [Items.ROD, Items.ROD, Items.BUCKET, Items.BUCKET]
