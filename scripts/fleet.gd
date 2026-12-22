class_name Fleet

enum { PRAM, DINGHY, SLOOP, CUTTER }

# length and beam in m; depth scales the hull's height; mass in kg; main and jib in m2;
# mast and boom are heights in m above the boat's origin; gear is what lies aboard at the start.
const KINDS := [
	{name = "pram", length = 2.4, beam = 1.0, depth = 0.7, mass = 35.0, main = 2.6, jib = 0.0, mast = 3.2, boom = 0.6, gear = [Items.BUCKET]},
	{name = "dinghy", length = 3.8, beam = 1.5, depth = 1.0, mass = 110.0, main = 6.0, jib = 2.0, mast = 5.0, boom = 0.75, gear = [Items.BUCKET, Items.ROD]},
	{name = "sloop", length = 6.5, beam = 2.3, depth = 1.5, mass = 600.0, main = 16.0, jib = 6.0, mast = 8.0, boom = 1.1, gear = [Items.BUCKET, Items.BUCKET, Items.ROD, Items.LANTERN]},
	{name = "cutter", length = 10.0, beam = 3.2, depth = 2.2, mass = 2500.0, main = 36.0, jib = 14.0, mast = 12.0, boom = 1.6, gear = [Items.BUCKET, Items.BUCKET, Items.BUCKET, Items.ROD, Items.ROD, Items.LANTERN, Items.LANTERN]},
]

# [kind, side of the dock, metres out from the shoreline], smallest boats nearest the beach
const BERTHS := [
	[PRAM, -1.0, 13.2], [DINGHY, -1.0, 18.3], [CUTTER, -1.0, 27.2],
	[PRAM, 1.0, 13.2], [DINGHY, 1.0, 18.3], [SLOOP, 1.0, 25.5],
]
const DOCK_GEAR := [Items.LANTERN, Items.LANTERN, Items.ROD, Items.ROD, Items.BUCKET, Items.BUCKET]
