class_name Lookout

# Puts what a crew member can see into words, and finds things by those words. Bearings are compass degrees:
# 0 is north (-Z), 90 east (+X).

const SIGHT := 1500.0  # m


static func bearing(to: Vector3) -> int:
	return posmod(roundi(rad_to_deg(atan2(to.x, -to.z))), 360)


# The heading (rad about Y) of a compass course.
static func to_yaw(degrees: float) -> float:
	return -deg_to_rad(degrees)


static func clock() -> String:
	var hour := DayCycle.hour()
	return "%02d:%02d" % [int(hour), int(fmod(hour, 1.0) * 60.0)]


# --- Names ---

static func boat_name(b: Boat) -> String:
	var twins := Boat.fleet.filter(func(o: Boat) -> bool: return o.id < b.id and o.spec.name == b.spec.name).size()
	return b.spec.name if twins == 0 else "%s %d" % [b.spec.name, twins + 1]


static func find_boat(text: String) -> Boat:
	for b in Boat.fleet:
		if boat_name(b) == text:
			return b
	return null


static func called(peer: int) -> String:
	var p: Player = Player.all.get(peer)
	return p.display_name if p else "nobody"


static func find_player(text: String, but: Player) -> Player:
	for p: Player in Player.all.values():
		if p != but and p.display_name.to_lower() == text:
			return p
	return null


static func island_name(index: int) -> String:
	return "home island" if index == 0 else "island %d" % index


static func post_name(b: Boat, post: String) -> String:
	var part := post.get_slice(":", 0)
	var index := post.get_slice(":", 1).to_int()
	match part:
		"board":
			return "centreboard"
		"moor":
			return "mooring lines"
		"halyard":
			return "%s halyard" % b.spec.sails.filter(func(s: Dictionary) -> bool: return s.mast == index)[0].name
		"sheet":
			return "%s sheet" % b.spec.sails[index].name
		"port", "starboard":
			return "%s %s sheet" % [part, b.spec.sails[index].name]
	return post


static func find_post(b: Boat, text: String) -> String:
	for post: String in b.places:
		if post_name(b, post) == text:
			return post
	return ""


static func find_sail(b: Boat, text: String) -> int:
	for i in b.spec.sails.size():
		if b.spec.sails[i].name == text:
			return i
	return -1


static func sails_on(b: Boat, mast: int) -> String:
	return " and ".join(b.spec.sails.filter(func(s: Dictionary) -> bool: return s.mast == mast).map(func(s: Dictionary) -> String: return s.name))


static func is_kind(it: Dictionary, what: String) -> bool:
	return Items.title(it).get_slice(",", 0) == what or (what == "fish" and it.kind < Items.ROD)


# --- Places ---

static func along_pier(isl: Dictionary, p: Vector3) -> float:
	return clampf((Vector2(p.x, p.z) - isl.pier_start).dot(isl.out), 0.0, World.pier_length(isl))


static func off_pier(isl: Dictionary, p: Vector3) -> float:
	return Vector2(p.x, p.z).distance_to(isl.pier_start + isl.out * along_pier(isl, p))


static func pier_by(p: Vector3) -> Dictionary:
	var best: Dictionary = World.instance.islands[0]
	for isl in World.instance.islands:
		if off_pier(isl, p) < off_pier(best, p):
			best = isl
	return best


# Water between the pier and the hull, m.
static func pier_gap(isl: Dictionary, b: Boat) -> float:
	var axis: Vector2 = isl.pier_start + isl.out * along_pier(isl, b.global_position)
	var l := b.to_local(Vector3(axis.x, b.global_position.y, axis.y))
	if b.deck.contains(l.x, l.z):
		return 0.0
	return maxf(0.0, Vector2(l.x, l.z).distance_to(b.deck.nearest_edge(l.x, l.z)[0]) - World.PIER_WIDTH / 2.0)


static func place(p: Player) -> String:
	match p.state:
		Player.DEAD:
			return "drowned"
		Player.CLIMB:
			return "climbing onto the %s" % boat_name(p.boat)
		Player.ABOARD:
			var post := p.boat.station_of(p.peer)
			return "aboard the %s, %s" % [boat_name(p.boat), "at the " + post_name(p.boat, post) if post else spot_on(p.boat, p.pos)]
	var ground := World.instance.ground_height(p.pos.x, p.pos.z)
	if ground < Sea.height(p.pos.x, p.pos.z) - 0.5 and p.pos.y < Sea.height(p.pos.x, p.pos.z):
		return "in the water"
	var isl := pier_by(p.pos)
	var home := island_name(World.instance.islands.find(isl))
	return "on the pier of %s" % home if World.on_pier(isl, Vector2(p.pos.x, p.pos.z)) else "on %s" % home


static func spot_on(b: Boat, l: Vector3) -> String:
	if l.z < -0.5 * b.deck.half_length:
		return "in the bow"
	if l.z > 0.6 * b.deck.half_length:
		return "in the stern"
	if absf(l.x) > 0.4 * b.deck.half_width:
		return "on the %s side" % ("starboard" if l.x > 0.0 else "port")
	return "in the middle"


# What lies in her way, as [name, metres off her bow], or [].
static func ahead(b: Boat, way: Vector3) -> Array:
	if b.moored:
		return []
	var dir := ((way if way.length() > 0.4 else -b.global_basis.z) * Vector3(1, 0, 1)).normalized()
	for d in range(0, 60, 2):
		var at := b.global_position + dir * (d + b.deck.half_length)
		for other in Boat.fleet:
			var l := other.to_local(at)
			if other != b and not other.sunk and absf(l.z) < other.deck.half_length + 1.0 and absf(l.x) < other.deck.half_width + 1.0:
				return ["the " + boat_name(other), d]
		if World.instance.ground_height(at.x, at.z) > -1.2 * b.size:
			return ["shallow water", d]
	return []


# Open water a cast away, as near to straight ahead as it gets.
static func fishing_water(p: Player) -> Vector3:
	for i in 16:
		var turn := TAU / 16.0 * (floorf((i + 1) / 2.0) * (1 if i % 2 else -1))
		var clear := true
		var at := Vector3.ZERO
		for d: float in [6.0, 9.0, 12.0, 15.0]:
			at = p.feet() + Vector3.FORWARD.rotated(Vector3.UP, p.heading() + turn) * d
			clear = clear and World.instance.ground_height(at.x, at.z) < -1.0 \
				and not Boat.fleet.any(func(b: Boat) -> bool: return b.global_position.distance_to(at) < b.deck.half_length + 1.0)
		if clear:
			return at
	return Vector3.INF


# What another player's arm points at, or "".
static func pointed_at(p: Player) -> String:
	var spots := {}
	for id: int in Player.all:
		var other: Player = Player.all[id]
		if other != p:
			spots["you" if other == Player.mine else other.display_name] = other.feet() + Vector3.UP
	for b in Boat.fleet:
		if p.is_on_boat() and p.boat == b:
			for post: String in b.places:
				spots["the " + post_name(b, post)] = b.to_global(Vector3(b.places[post].x, b.deck.floor_y + 0.45, b.places[post].y))
		else:
			spots["the " + boat_name(b)] = b.global_position + Vector3.UP
	for i in World.instance.islands.size():
		var isl: Dictionary = World.instance.islands[i]
		spots[island_name(i)] = Vector3(isl.pos.x, isl.h * 0.4, isl.pos.y)
	var best := ""
	var least := deg_to_rad(9.0)
	for what: String in spots:
		var angle: float = (spots[what] - p.eye()).angle_to(p.look_dir())
		if angle < least:
			least = angle
			best = what
	return best


# --- The report ---

static func in_short(p: Sailor) -> String:
	var parts := [clock(), place(p)]
	if p.state == Player.ABOARD:
		parts.append(moving(p.boat, p.way))
		parts.append(heel(p.boat))
		if p.boat.bilge > 1.0:
			parts.append("%d kg of water aboard" % roundi(p.boat.bilge))
	if p.duty:
		parts.append("busy: " + p.duty)
	return ", ".join(parts) + "."


static func moving(b: Boat, way: Vector3) -> String:
	if b.moored:
		return "%s, bow at %03d" % ["at anchor" if b.anchored() else "tied up", bearing(-b.global_basis.z)]
	var speed := Vector2(way.x, way.z).length()
	var text := "heading %03d, %.1f m/s" % [bearing(-b.global_basis.z), speed]
	return text + " toward %03d" % bearing(way) if speed > 0.2 else text


# All that is broken aboard, or "".
static func broken(b: Boat) -> String:
	var parts := []
	for side in 2:
		var wide := 0.0
		for k in range(side, b.gaps.size(), 2):
			wide += b.gaps[k]
		if wide > 0.0:
			parts.append("a %d cm hole in the %s side." % [ceili(wide * 100.0), ["port", "starboard"][side]])
	for post: String in b.places:
		var why := b.lost(post)
		if post.begins_with("halyard") and why:
			parts.append("the mast of the %s is gone." % sails_on(b, post.get_slice(":", 1).to_int()))
		elif why and why != "the mast is gone.":
			parts.append(why)
	return " ".join(parts)


static func heel(b: Boat) -> String:
	var degrees := roundi(rad_to_deg(asin(clampf(b.global_basis.x.y, -1.0, 1.0))))
	if b.global_basis.y.y < 0.3:
		return "capsized"
	return "level" if absi(degrees) < 2 else "heeling %d to %s" % [absi(degrees), "port" if degrees > 0 else "starboard"]


static func report(p: Sailor) -> String:
	var wind: Vector3 = Sea.wind(p.feet())
	var lines := ["%s. wind %.1f m/s from %03d.%s" % [clock(), wind.length(), bearing(-wind), sky()]]
	lines.append("you: %s.%s%s" % [place(p), holding(p), " busy: %s." % p.duty if p.duty else ""])
	if p.state == Player.ABOARD:
		lines.append_array(boat_lines(p))
	for other: Player in Player.all.values():
		if other != p:
			lines.append("%s: %s.%s" % [other.display_name, place(other), holding(other)])
	var things := things_near(p)
	if things:
		lines.append("within reach on foot: %s." % ", ".join(things))
	for b in Boat.fleet:
		var d := b.global_position.distance_to(p.feet())
		if not (p.is_on_boat() and p.boat == b) and d < SIGHT:
			var isl := pier_by(b.global_position)
			var at := "sunk" if b.sunk else "at anchor" if b.anchored() else "at the pier of %s" % island_name(World.instance.islands.find(isl)) if b.moored else "adrift or sailing"
			lines.append("%s: %s, bearing %03d, %d m." % [boat_name(b), at, bearing(b.global_position - p.feet()), roundi(d)])
	var shores := []
	for i in World.instance.islands.size():
		var isl: Dictionary = World.instance.islands[i]
		var to := Vector3(isl.pos.x, 0.0, isl.pos.y) - p.feet()
		var d := maxf(0.0, Vector2(to.x, to.z).length() - isl.r)
		if d < SIGHT:
			shores.append([d, "%s: bearing %03d, shore %d m off, %d m high, pier on its %03d side." % [
				island_name(i), bearing(to), roundi(d), roundi(isl.h), bearing(Vector3(isl.out.x, 0.0, isl.out.y))]])
	shores.sort()
	lines.append_array(shores.map(func(s: Array) -> String: return s[1]))
	return "\n".join(lines)


static func sky() -> String:
	if Sea.rain() > 0.3:
		return " a storm: rain, lightning and high seas."
	return " dark clouds are building." if Sea.storm() > 0.05 else ""


static func holding(p: Player) -> String:
	var held := Items.instance.held_by(p.peer)
	return " holds a %s." % Items.title(held) if held else ""


static func things_near(p: Player) -> Array:
	var things := []
	for it: Dictionary in Items.instance.all.values():
		if it.holder == 0 and it.boat == (p.boat_id if p.is_on_boat() else -1) and Items.instance.world_pos(it).distance_to(p.feet()) < 60.0:
			things.append(Items.title(it))
	return things


static func boat_lines(p: Sailor) -> Array:
	var b := p.boat
	var lines := ["she is %s, %s. %d kg of water aboard.%s%s" % [moving(b, p.way), heel(b), roundi(b.bilge),
		" on fire." if b.ablaze() else "", " sunk." if b.sunk else ""]]
	if broken(b):
		lines.append(broken(b))
	var off := roundi(rad_to_deg(absf(b.aw_angle)))
	lines.append("apparent wind %.1f m/s, %d degrees off the %s bow." % [b.aw_speed, off, "port" if b.aw_angle > 0.0 else "starboard"])
	for i in b.spec.sails.size():
		lines.append(sail_line(b, i))
	var block := ahead(b, p.way)
	lines.append("centreboard %s.%s" % ["down" if b.board > 0.5 else "up", " %s %d m ahead." % block if block else ""])
	if b.stations:
		lines.append("posts taken: %s." % ", ".join(b.stations.keys().map(func(post: String) -> String:
			return "%s by %s" % [post_name(b, post), "you" if b.stations[post] == p.peer else called(b.stations[post])])))
	return lines


static func sail_line(b: Boat, i: int) -> String:
	var s: Dictionary = b.spec.sails[i]
	var up := b.hoists[s.mast]
	if b.downed[s.mast]:
		return "%s: gone." % s.name
	if up < 0.05:
		return "%s: down." % s.name
	var text := "%s: %s" % [s.name, "reefed" if up < 0.8 else "up"]
	if b.is_headsail(i) and b.sides[i] == 0:
		text += ", loose, no sheet taken in"
	else:
		if b.is_headsail(i):
			text += ", held by the %s sheet" % ("starboard" if b.sides[i] > 0 else "port")
		text += ", sheet at %d degrees" % roundi(rad_to_deg(b.trims[i]))
	var best := clampf(absf(b.aw_angle) - deg_to_rad(22.0), deg_to_rad(8.0), deg_to_rad(80.0))
	return text + ", pulls %d N. best about %d." % [roundi(b.pulls[i]), roundi(rad_to_deg(best))]
