class_name Sailor extends Player

# A crew member who takes orders from a program instead of keys. A program decides too slowly to sail by hand,
# so each order runs here tick by tick, with the same posts, reach and hands as anyone else.

const STEP_ACROSS := 0.8  # m of water one step crosses, as in Player.leave_boat
const ANSWER_TIME := 1.5  # s for the host to answer
const HEEL_MAX := deg_to_rad(20.0)  # past this the helm heads up and the sheet goes out
const ABAFT := deg_to_rad(110.0)
const SPOTS := {"bow": Vector2(0, -0.7), "middle": Vector2(0, 0.1), "stern": Vector2(0, 0.85), "port": Vector2(-0.8, 0.1), "starboard": Vector2(0.8, 0.1)}

var walk := Vector2.ZERO  # in the (x, z) of whatever is underfoot, at most length 1
var down := {}  # Key -> true while held
var mouse := false
var order := 0  # counts up; an order ends once it is not the latest
var duty := ""  # what the latest order is about, while it lasts
var settled := false  # the order now goes on by itself until the next one
var news: Array[String] = []
var seen := {}
var watched: Boat
var was_at := Vector3.ZERO
var was_turned := 0.0
var way := Vector3.ZERO  # the boat's velocity, measured, because guests are not told it
var turning := 0.0  # rad/s
var warned := ["", 0]  # what was last reported ahead, and how far off, m
var clear_t := 0.0


func _ready() -> void:
	super()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func key(code: Key) -> bool:
	return down.has(code)


func clicking() -> bool:
	return mouse


func cancelling() -> bool:
	return false


func move_dir() -> Vector2:
	return walk.limit_length()


func _unhandled_input(_event: InputEvent) -> void:
	pass


func _physics_process(dt: float) -> void:
	watch(dt)
	# Anyone would grab the side.
	hold(KEY_E, in_water or state == CLIMB)
	super(dt)


func hold(code: Key, on: bool) -> void:
	if on:
		down[code] = true
	else:
		down.erase(code)


# --- News ---

func tell(text: String) -> void:
	if news.is_empty() or news[-1] != text:
		news.append(text)


func changed(what: String, now: Variant) -> bool:
	var before: Variant = seen.get(what)
	seen[what] = now
	return before != null and before != now


func watch(dt: float) -> void:
	if is_on_boat() and watched == boat:
		way = way.lerp((boat.global_position - was_at) / dt, 1.0 - exp(-2.0 * dt))
		turning = lerpf(turning, wrapf(boat.global_rotation.y - was_turned, -PI, PI) / dt, 1.0 - exp(-8.0 * dt))
	else:
		way = Vector3.ZERO
		turning = 0.0
	watched = boat if is_on_boat() else null
	was_at = boat.global_position
	was_turned = boat.global_rotation.y

	if changed("water", in_water) and in_water:
		tell("you fell in the water. you can't swim, but you grab a hull if one is in reach.")
	if changed("dead", state == DEAD):
		tell("you drowned." if state == DEAD else "you are back on the starting dock.")
	if changed("aboard", boat_id if state == ABOARD else -1) and state == ABOARD:
		tell("you are aboard the %s." % Lookout.boat_name(boat))
	if changed("limp", limp) and limp:
		tell("you were knocked off your feet.")
	var lines := captors()
	if changed("lines", lines.size()) and lines:
		tell("%s has you on a fishing line." % lines[-1].display_name)
	if changed("storm", Sea.storm() > 0.15):
		tell("a storm is coming up." if Sea.storm() > 0.15 else "the storm is over.")
	if state == ABOARD:
		var here := ":%d" % boat_id
		# Told again each time it doubles.
		var wet := floori(log(1.0 + boat.bilge / (0.15 * boat.spec.mass)) / log(2.0))
		if wet > seen.get("bilge" + here, 0):
			tell("%d kg of water aboard." % roundi(boat.bilge))
		seen["bilge" + here] = wet
		if changed("fire" + here, boat.ablaze()):
			tell("fire aboard." if boat.ablaze() else "the fire is out.")
		var broken := Lookout.broken(boat)
		if changed("broken" + here, broken) and broken:
			tell(broken)
		if changed("heel" + here, snappedi(rad_to_deg(heeling()), 30)) and heeling() > deg_to_rad(20.0):
			tell("she heels %d degrees." % roundi(rad_to_deg(heeling())))
		if changed("over" + here, boat.global_basis.y.y < 0.3) and boat.global_basis.y.y < 0.3:
			tell("the %s capsized." % Lookout.boat_name(boat))
		warn(Lookout.ahead(boat, way), dt)
	for b in Boat.fleet:
		if changed("sunk:%d" % b.id, b.sunk) and b.sunk:
			tell("the %s sank." % Lookout.boat_name(b))
	for id: int in all:
		var other: Player = all[id]
		if other == self:
			continue
		if other.display_name and not seen.has("met:%d" % id):
			seen["met:%d" % id] = true
			tell("%s is here." % other.display_name)
		if changed("said:%d" % id, other.said_count) and other.feet().distance_to(feet()) < HAIL_RANGE:
			tell("%s says: %s" % [other.display_name, other.said])
		var at := Lookout.pointed_at(other) if other.pointing else ""
		if changed("point:%d" % id, at) and at != "":
			tell("%s points at %s." % [other.display_name, at])


# Again only at half the distance, or once the way has been clear for a while.
func warn(block: Array, dt: float) -> void:
	clear_t = 0.0 if block else clear_t + dt
	if clear_t > 10.0:
		warned = ["", 0]
	if block and (block[0] != warned[0] or block[1] * 2 < warned[1]):
		warned = block
		tell("%s %d m ahead." % block)


# --- Orders ---

# Runs one order to its end and returns what came of it. Whatever went on before stops.
func obey(what: String, work: Callable) -> String:
	order += 1
	var my := order
	duty = what
	settled = false
	rest()
	var result: String = await work.call(my)
	if order == my:
		duty = ""
		rest()
	return result


func rest() -> void:
	walk = Vector2.ZERO
	mouse = false
	down.clear()


# Why an order can't go on, or "".
func halted(my: int) -> String:
	if order != my:
		return "dropped for a new order."
	if state == DEAD:
		return "you drowned. you wake on the starting dock in %d s." % ceili(dead_t)
	if in_water or state == CLIMB:
		return "you are in the water."
	return ""


func tick(my: int) -> String:
	await get_tree().physics_frame
	while limp and order == my and state != DEAD:
		await get_tree().physics_frame
	return halted(my)


# Waits until done() holds. False if the host never let it.
func answered(my: int, done: Callable, seconds := ANSWER_TIME) -> bool:
	for i in int(seconds * Engine.physics_ticks_per_second):
		if done.call():
			return true
		if await tick(my) != "":
			return false
	return done.call()


func face(at: Vector3) -> void:
	var to := at - eye()
	yaw = wrapf(atan2(-to.x, -to.z) - (boat.global_rotation.y if is_on_boat() else 0.0), -PI, PI)
	pitch = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.4, 1.4)


func heeling() -> float:
	return absf(asin(clampf(boat.global_basis.x.y, -1.0, 1.0)))


# A loose boom takes standing heads off.
func duck() -> void:
	var low := range(boat.angles.size()).any(func(i: int) -> bool:
		var s: Dictionary = boat.spec.sails[i]
		return not boat.is_headsail(i) and boat.hoists[s.mast] > 0.05 and s.low - boat.deck.floor_y < Boat.HEAD_HEIGHT)
	hold(KEY_CTRL, state == ABOARD and low and not boat.moored)


func walk_deck(my: int, spot: Vector2, near := 0.2) -> String:
	for i in 12 * Engine.physics_ticks_per_second:
		var to := spot - Vector2(pos.x, pos.z)
		if to.length() <= near and not is_flying():
			walk = Vector2.ZERO
			return ""
		walk = (to / 0.35).limit_length()
		yaw = atan2(-to.x, -to.y)
		pitch = -0.3
		duck()
		var stop := await tick(my)
		if stop:
			return stop
		if state != ABOARD:
			return "you are no longer aboard."
	return "you can't get there."


# One tick of keeping to a spot on deck, (x, z), however she rolls.
func keep_to(spot: Vector2) -> void:
	var to := spot - Vector2(pos.x, pos.z)
	walk = (to / 0.35).limit_length() if to.length() > 0.1 else Vector2.ZERO


# spot returns a point in the world. Stepping onto a deck ends the walk too.
func walk_land(my: int, spot: Callable, near := 0.3) -> String:
	var left := 60.0
	while left > 0.0:
		var at: Vector3 = spot.call()
		var to := Vector2(at.x - pos.x, at.z - pos.z)
		if state == ABOARD or to.length() <= near:
			walk = Vector2.ZERO
			return ""
		walk = (to / 0.35).limit_length()
		yaw = atan2(-to.x, -to.y)
		pitch = -0.2
		var stop := await tick(my)
		if stop:
			return stop
		left -= 1.0 / Engine.physics_ticks_per_second
	return "you can't get there."


# Along the middle of the pier, so nobody cuts a corner through the water.
func walk_pier(my: int, isl: Dictionary, goal: Vector3) -> String:
	for along: float in [Lookout.along_pier(isl, pos), Lookout.along_pier(isl, goal)]:
		var at: Vector2 = isl.pier_start + isl.out * along
		var stop := await walk_land(my, func() -> Vector3: return Vector3(at.x, 0.0, at.y))
		if stop:
			return stop
	return ""


func let_go(my: int) -> String:
	if state != ABOARD:
		return ""
	var post := boat.station_of(peer)
	if post == "":
		return ""
	boat.req_station.rpc_id(1, post)
	if await answered(my, func() -> bool: return boat.station_of(peer) == ""):
		return ""
	return halted(my) if halted(my) else "you can't let go of the %s." % Lookout.post_name(boat, post)


func reach_post(my: int, post: String) -> String:
	if state != ABOARD:
		return "you are not aboard a boat."
	if boat.sunk:
		return "she sank."
	if boat.lost(post):
		return boat.lost(post)
	var holder: int = boat.stations.get(post, 0)
	if holder != 0 and holder != peer:
		return "%s has the %s." % [Lookout.called(holder), Lookout.post_name(boat, post)]
	var stop := await let_go(my)
	if stop:
		return stop
	var at: Vector2 = boat.places[post]
	stop = await walk_deck(my, at)
	if stop:
		return stop
	face(boat.to_global(Vector3(at.x, boat.deck.floor_y + 0.45, at.y + 0.01)))
	return ""


func take_post(my: int, post: String) -> String:
	if state == ABOARD and boat.station_of(peer) == post:
		return ""
	var stop := await reach_post(my, post)
	if stop:
		return stop
	boat.req_station.rpc_id(1, post)
	if await answered(my, func() -> bool: return boat.station_of(peer) == post):
		return ""
	return halted(my) if halted(my) else "the %s is out of reach." % Lookout.post_name(boat, post)


func go(my: int, to: String) -> String:
	var b := Lookout.find_boat(to)
	if b:
		return await board(my, b)
	if to == "ashore":
		return await step_ashore(my)
	if to in ["dock", "dock end"]:
		var isl: Dictionary = World.instance.islands[0]
		if Vector2(feet().x, feet().z).distance_to(isl.pos) > isl.r * 1.3 + World.DOCK_REACH:
			return "the starting dock is not within a walk."
		if state == ABOARD:
			var stuck := await step_ashore(my)
			if state == ABOARD or halted(my):
				return stuck
		var out := await walk_pier(my, isl, World.instance.dock_point(World.DOCK_REACH - 1.5 if to == "dock end" else 3.0, 0.0))
		return out if out else "you are at the %s." % to
	var other := Lookout.find_player(to, self)
	if other:
		if other.is_on_boat() != is_on_boat() or (is_on_boat() and other.boat_id != boat_id):
			return "%s is somewhere else: %s." % [other.display_name, Lookout.place(other)]
		var stop := await let_go(my)
		if not stop:
			stop = await walk_deck(my, Vector2(other.pos.x, other.pos.z), 0.9) if state == ABOARD else await walk_land(my, func() -> Vector3: return other.pos, 1.0)
		return stop if stop else "you are beside %s." % other.display_name
	if state != ABOARD:
		return "there is no %s to walk to from here." % to
	var post := Lookout.find_post(boat, to)
	if not SPOTS.has(to) and post == "":
		return "there is no %s aboard." % to
	var free := await let_go(my)
	if free:
		return free
	var at: Vector2 = boat.places[post] if post else SPOTS[to] * Vector2(1.0, boat.deck.half_length)
	if not post:
		at.x *= boat.deck.half_beam(at.y)
	var stop := await walk_deck(my, at)
	return stop if stop else "you are at the %s." % to


func board(my: int, b: Boat) -> String:
	if state == ABOARD and b == boat:
		return "you are aboard the %s." % Lookout.boat_name(b)
	if b.sunk:
		return "she sank."
	if state == ABOARD:
		var stuck := await step_ashore(my)
		if state == ABOARD or halted(my):
			return stuck
	var isl := Lookout.pier_by(b.global_position)
	if Vector2(pos.x, pos.z).distance_to(isl.pos) > isl.r * 1.3 + World.DOCK_REACH:
		return "the %s is not within a walk." % Lookout.boat_name(b)
	var gap := Lookout.pier_gap(isl, b)
	if gap > STEP_ACROSS + 0.4:
		return "the %s lies %.1f m off the pier. you can't step across." % [Lookout.boat_name(b), gap]
	var stop := await walk_pier(my, isl, b.global_position)
	if not stop:
		stop = await walk_land(my, func() -> Vector3: return b.global_position, 0.05)
	if stop:
		return stop
	return "you are aboard the %s." % Lookout.boat_name(boat) if state == ABOARD else "you missed the %s." % Lookout.boat_name(b)


func step_ashore(my: int) -> String:
	if state != ABOARD:
		return "you are ashore."
	var best := INF
	var from := Vector2.ZERO
	var out := 0.0
	for i in 25:
		var z := boat.deck.half_length * (i / 12.0 - 1.0) * 0.95
		for side: float in [-1.0, 1.0]:
			var edge := Vector2(side * boat.deck.half_beam(z), z)
			var at := boat.to_global(Vector3(edge.x + side * STEP_ACROSS * 0.8, 0.0, z))
			if World.instance.ground_height(at.x, at.z) > Sea.height(at.x, at.z) + 0.3 and edge.distance_to(Vector2(pos.x, pos.z)) < best:
				best = edge.distance_to(Vector2(pos.x, pos.z))
				from = edge - Vector2(side * 0.15, 0.0)
				out = side
	if out == 0.0:
		return "no land within a step."
	var stop := await let_go(my)
	if not stop:
		stop = await walk_deck(my, from, 0.12)
	if stop:
		return stop
	walk = Vector2(out, 0.0)
	await answered(my, func() -> bool: return state != ABOARD)
	walk = Vector2.ZERO
	return halted(my) if halted(my) else "you are ashore."


# to is "up", "reefed" or "down".
func set_sails(my: int, mast: int, to: String) -> String:
	var post := "halyard:%d" % mast
	var stop := await reach_post(my, post)
	if stop:
		return stop
	# Guests see how far a sail is up, not where it is going, so let it finish first.
	var now := -1.0
	while now != boat.hoists[mast]:
		now = boat.hoists[mast]
		for i in 15:
			stop = await tick(my)
			if stop:
				return stop
	var want: float = {"up": 1.0, "reefed": Boat.REEF, "down": 0.0}[to]
	if absf(now - want) > 0.03:
		# E lowers a sail or sets it whole, R changes between whole and reefed.
		if want == 0.0 or (want == 1.0 and now < 0.05):
			boat.req_station.rpc_id(1, post)
		else:
			boat.req_reef.rpc_id(1, post)
		if not await answered(my, func() -> bool: return absf(boat.hoists[mast] - want) < 0.02, 4.0):
			return halted(my) if halted(my) else "the halyard is stuck."
	return "%s %s." % [Lookout.sails_on(boat, mast), to]


func set_board(my: int, to: String) -> String:
	var want := 1.0 if to == "down" else 0.0
	var stop := await reach_post(my, "board")
	if stop:
		return stop
	if absf(boat.board - want) > 0.5:
		boat.req_station.rpc_id(1, "board")
		if not await answered(my, func() -> bool: return absf(boat.board - want) < 0.05, 3.0):
			return halted(my) if halted(my) else "the centreboard is stuck."
	return "centreboard %s." % to


func set_lines(my: int, to: String) -> String:
	var tied := to == "tied"
	var stop := await reach_post(my, "moor")
	if stop:
		return stop
	if boat.moored != tied:
		if tied and boat.find_ties().is_empty():
			return "no pier within %d m of her ends, and too deep here for the anchor." % roundi(Boat.LINE_REACH)
		boat.req_station.rpc_id(1, "moor")
		if not await answered(my, func() -> bool: return boat.moored == tied):
			return halted(my) if halted(my) else "the lines are stuck."
	if boat.anchored():
		return "she lies at anchor."
	return "she is tied up." if tied else "she is free."


# course returns the heading to steer, rad about Y.
func steer(my: int, course: Callable) -> String:
	var stop := await take_post(my, "tiller")
	if stop:
		return stop
	settled = true
	while boat.station_of(peer) == "tiller":
		var off := wrapf(course.call() - boat.global_rotation.y, -PI, PI)
		# Heading up takes the wind out of the sails before it can take the boat over. With the wind well aft,
		# that would first turn her broadside to it, so there she bears away.
		var heel := heeling()
		if heel > HEEL_MAX and absf(boat.aw_angle) > 0.5:
			off += signf(boat.aw_angle) * minf(2.0 * (heel - HEEL_MAX), 0.7) * (1.0 if absf(boat.aw_angle) < ABAFT else -1.0)
		var blade := clampf(-1.6 * off + 0.9 * turning, -Boat.MAX_RUDDER, Boat.MAX_RUDDER)
		hold(KEY_D, boat.rudder > blade + 0.05)
		hold(KEY_A, boat.rudder < blade - 0.05)
		stop = await tick(my)
		if stop:
			return stop
	return "you lost the tiller."


# degrees is how far out the sheet lets the sail; below 0 keeps it right for the wind until the next order.
func trim(my: int, sail: int, degrees: float) -> String:
	var post := ""
	while true:
		var out := absf(boat.aw_angle)
		var want := deg_to_rad(degrees) if degrees >= 0.0 else clampf(out - deg_to_rad(22.0), deg_to_rad(8.0), deg_to_rad(80.0))
		var heel := heeling()
		if degrees < 0.0 and heel > HEEL_MAX:
			want = minf(want + 2.0 * (heel - HEEL_MAX), deg_to_rad(85.0))
		var need := "sheet:%d" % sail
		var pull := signf(roundf((boat.trims[sail] - want) / deg_to_rad(5.0)))
		if boat.is_headsail(sail):
			# The lee sheet, and never against the other one.
			var side := 1 if boat.aw_angle > 0.0 else -1
			if boat.sides[sail] == -side:
				need = "%s:%d" % ["port" if side > 0 else "starboard", sail]
				pull = -1.0
			else:
				need = "%s:%d" % ["starboard" if side > 0 else "port", sail]
				if boat.sides[sail] == 0:
					pull = 1.0
		if need != post or boat.station_of(peer) != need:
			if post == need:
				return "you lost the %s." % Lookout.post_name(boat, post)
			hold(KEY_W, false)
			hold(KEY_S, false)
			var stop := await take_post(my, need)
			if stop:
				return stop
			post = need
		hold(KEY_W, pull > 0.0)
		hold(KEY_S, pull < 0.0)
		if pull == 0.0:
			if degrees >= 0.0:
				return "%s sheet at %d degrees." % [boat.spec.sails[sail].name, roundi(rad_to_deg(boat.trims[sail]))]
			settled = true
		var stop := await tick(my)
		if stop:
			return stop
	return ""


# Sits wherever the boat needs the weight.
func balance(my: int) -> String:
	if state != ABOARD:
		return "you are not aboard a boat."
	var stop := await let_go(my)
	settled = true
	while not stop and state == ABOARD:
		var side := clampf(boat.global_basis.x.y / 0.15, -1.0, 1.0)
		keep_to(Vector2(side * 0.85 * boat.deck.half_beam(0.0), 0.0))
		hold(KEY_CTRL, true)
		stop = await tick(my)
	return stop if stop else "you are no longer aboard."


func fetch(my: int, what: String) -> String:
	var items := Items.instance
	var mine_now := items.held_by(peer)
	if mine_now and Lookout.is_kind(mine_now, what):
		return ""
	var stop := await let_go(my)
	if stop:
		return stop
	var best := 0
	var near := INF
	for id: int in items.all:
		var it: Dictionary = items.all[id]
		var d := items.world_pos(it).distance_to(feet())
		if it.holder == 0 and Lookout.is_kind(it, what) and it.boat == (boat_id if state == ABOARD else -1) and d < minf(near, 60.0):
			near = d
			best = id
	if best == 0:
		return "no %s %s." % [what, "aboard" if state == ABOARD else "ashore nearby"]
	stop = await put_down(my)
	if stop:
		return stop
	if near > Items.REACH * 0.7:
		var it: Dictionary = items.all[best]
		if state == ABOARD:
			var z := clampf(it.pos.z, -0.9 * boat.deck.half_length, 0.9 * boat.deck.half_length)
			stop = await walk_deck(my, Vector2(clampf(it.pos.x, -0.8 * boat.deck.half_beam(z), 0.8 * boat.deck.half_beam(z)), z), 0.6)
		else:
			var at := items.world_pos(it)
			stop = await walk_pier(my, Lookout.pier_by(pos), at) if World.on_pier(Lookout.pier_by(at), Vector2(at.x, at.z)) else ""
			if not stop:
				stop = await walk_land(my, func() -> Vector3: return at, 0.8)
		if stop:
			return stop
	if items.all.has(best):
		face(items.world_pos(items.all[best]))
		items.take.rpc_id(1, best)
	if await answered(my, func() -> bool: return items.all.has(best) and items.all[best].holder == peer):
		return ""
	return halted(my) if halted(my) else "you can't reach the %s." % what


func put_down(my: int) -> String:
	if Items.instance.held_kind(peer) < 0:
		return ""
	Items.instance.put_down.rpc_id(1)
	if await answered(my, func() -> bool: return Items.instance.held_kind(peer) < 0):
		return ""
	return halted(my) if halted(my) else "you can't put it down here."


func bail(my: int) -> String:
	if state != ABOARD:
		return "you are not aboard a boat."
	var stop := await fetch(my, "bucket")
	if stop:
		return stop
	yaw = PI / 2.0
	pitch = -0.2
	while boat.bilge > 2.0 or boat.ablaze():
		mouse = true
		keep_to(Vector2(0.0, 0.2 * boat.deck.half_length))
		duck()
		stop = await tick(my)
		if stop:
			return stop
		if state != ABOARD or boat.sunk:
			return "you are no longer aboard."
	return "the boat is dry."


func fish(my: int) -> String:
	var stop := await fetch(my, "rod")
	if stop:
		return stop
	var spot := Lookout.fishing_water(self)
	if not spot.is_finite():
		return "no open water within a cast."
	face(spot)
	hold(KEY_CTRL, true)
	stop = await tick(my)
	var cast := false
	while not stop:
		match fishing.state:
			Fishing.IDLE:
				if cast:
					return note
				# It takes a fresh press, and the last fight may have ended with the button down.
				mouse = not fishing.was_down
			Fishing.CHARGING:
				cast = true
				mouse = fishing.charge < 0.6
			Fishing.BITE:
				mouse = true
			Fishing.FIGHT:
				mouse = tension < 0.8 * Fishing.LINE_LIMIT and not (fishing.running and fishing.pull * 1.5 > 0.9 * Fishing.LINE_LIMIT)
			_:
				mouse = false
		stop = await tick(my)
	return stop


func hail(my: int, other: Player) -> String:
	for i in Engine.physics_ticks_per_second:
		if other.feet().distance_to(feet()) > HAIL_RANGE:
			return "%s is too far off to hear you." % other.display_name
		face(other.feet() + Vector3.UP * other.eye_height())
		hold(KEY_F, true)
		var stop := await tick(my)
		if stop:
			return stop
	return "you pointed at %s and called ahoy." % other.display_name
