class_name Damage extends RefCounted

# What breaks aboard, and what breaks it. Host only; the boat holds and replicates what is broken.

const SIDE := 0.7  # m/s lost at a stroke that the planks of a side stand
const STEM := 1.8  # and those of the ends and the bottom
const TEAR := 0.03  # m of planks stove in for each (m/s)^2 beyond that
# N of wind on each m2 of full sail.
const SHEET := 200.0  # parts a sheet
const BOOM := 70.0  # beyond its steady pull, snaps a boom that fetches up on its sheet
const MAST := 180.0  # on all the sails it carries, takes a mast
const SLAM := 0.6  # for each rad a boom swung free, how many times its pull more it fetches up with
const RESPITE := 4.0  # s before a steady overload breaks the next thing, so a crew can save the rest
const FREE := deg_to_rad(120.0)  # rad/s, a boom this fast has nothing to hold it
const LINE := 6.0  # N on each kg of boat that parts a mooring line
const UNDER := 1.5  # m around its foot that a falling mast sweeps

var boat: Boat
var flown := PackedFloat32Array()  # per sail: rad its boom has swung free
var snatch := PackedFloat32Array()  # per sail: how many times its pull the boom fetches up with this tick
var spared := 0.0  # s of respite left


func _init(on: Boat) -> void:
	boat = on
	flown.resize(boat.spec.sails.size())
	snatch.resize(flown.size())
	reset()


func reset() -> void:
	flown.fill(0.0)
	snatch.fill(1.0)
	spared = 0.0


# Judges a hit by the speed it took off the boat. The impulses are no measure: where two land blocks meet, the
# engine reports the same push twice.
func collide(state: PhysicsDirectBodyState3D) -> void:
	var push := Vector3.ZERO
	var at := Vector3.ZERO
	var total := 0.0
	for i in state.get_contact_count():
		var impulse := state.get_contact_impulse(i)
		push += impulse
		at += state.get_contact_local_position(i) * impulse.length()
		total += impulse.length()
	if push.is_zero_approx():
		return
	push = push.normalized()
	var blow := (state.linear_velocity - boat.was).dot(push)
	stave(state.transform.affine_inverse() * (at / total), state.transform.basis.inverse() * push, blow)


# at and push are boat-local.
func stave(at: Vector3, push: Vector3, blow: float) -> void:
	var holds := lerpf(STEM, SIDE, absf(push.x))
	if blow <= holds:
		return
	var dz := boat.hydro.dz
	var k := 2 * clampi(int((at.z + boat.deck.half_length) / dz), 0, Hydro.STATIONS - 1) + int(at.x > 0.0)
	boat.gaps[k] = minf(boat.gaps[k] + TEAR * (blow * blow - holds * holds), dz)


# A boom moved by this much. held says whether its sheet stopped it there.
func swung(i: int, by: float, held: bool, dt: float) -> void:
	snatch[i] = 1.0 + SLAM * flown[i] if held else 1.0
	flown[i] = flown[i] + absf(by) if not held and absf(by) > FREE * dt else 0.0


func strain(dt: float) -> void:
	spared = maxf(0.0, spared - dt)
	for m in boat.downed.size():
		var bends := 0.0
		var stands := 0.0
		var steady := 0.0
		for i in flown.size():
			if boat.spec.sails[i].mast == m:
				var bend := boat.pulls[i] * boat.effort(i, boat.hoists[m])
				steady += bend
				bends += bend * snatch[i]
				stands += MAST * boat.spec.sails[i].area * boat.effort(i, 1.0)
		# Only a slam can take a mast during the respite.
		if bends > stands and (steady < stands or spared == 0.0):
			fell(m)
	for i in flown.size():
		var force: float = boat.pulls[i] / boat.spec.sails[i].area
		if force * (snatch[i] - 1.0) > BOOM:
			part(i, Boat.BOOM_GONE)
		elif force > SHEET and spared == 0.0 and (boat.sides[i] != 0 or not boat.is_headsail(i)):
			part(i, Boat.STARBOARD_GONE if boat.sides[i] > 0 else Boat.SHEET_GONE)


# The sail swings free from now on: a boom out to the shrouds, a headsail with the wind.
func part(i: int, what: int) -> void:
	spared = RESPITE
	boat.parted[i] |= what
	boat.sides[i] = 0
	boat.trims[i] = Boat.JIB_MAX if boat.is_headsail(i) else Boat.SHROUDS
	drop_posts()


func fell(mast: int) -> void:
	spared = RESPITE
	boat.downed[mast] = 1
	boat.hoists[mast] = 0.0
	boat.hoist_targets[mast] = 0.0
	var lee := 1.0
	for i in flown.size():
		if boat.spec.sails[i].mast == mast:
			boat.pulls[i] = 0.0
			boat.sail_fires[i] = 0.0
			lee = signf(boat.angles[i]) if boat.angles[i] != 0.0 else lee
	drop_posts()
	for p: Player in Player.all.values():
		if boat.crew(p.peer) and Vector2(p.pos.x, p.pos.z - boat.spec.masts[mast].x).length() < UNDER:
			p.knock.rpc_id(p.get_multiplayer_authority(), Vector2(lee * Boat.KNOCK_SPEED, 0.0))


func drop_posts() -> void:
	for station: String in boat.stations.keys():
		if boat.lost(station):
			boat.release_station(station)
