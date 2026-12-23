extends Node

# A program sails through the same tools it gets over HTTP. Run with -- --agent --seed 7.

var failures := 0
var port: AgentPort
var sailor: Sailor


func check(ok: bool, msg: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", msg)


func _ready() -> void:
	Net.pending = {mode = "host", transport = "enet"}
	var game: Game = load("res://scenes/game.tscn").instantiate()
	add_child(game)
	port = game.get_node("AgentPort")
	sailor = Player.mine
	Sea.storm_override = 0.0
	await speaks_mcp()
	await sea_waits_for_a_lone_agent()
	await leaves_the_dock()
	await climbs_back_aboard()
	await bails()
	await keeps_to_the_rules()
	await fishes()
	print("test_agent: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


# The status line and the body of the answer to a raw request.
func ask(body: String, more := "") -> Array:
	var line := StreamPeerTCP.new()
	line.connect_to_host("127.0.0.1", port.server.get_local_port())
	var raw := ("POST /mcp HTTP/1.1\r\nHost: x\r\n%sContent-Length: %d\r\n\r\n%s" % [more, body.length(), body]).to_ascii_buffer()
	var got := PackedByteArray()
	for i in 600:
		line.poll()
		if line.get_status() == StreamPeerTCP.STATUS_CONNECTED and raw:
			line.put_data(raw)
			raw.clear()
		if line.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if line.get_available_bytes() > 0:
				got.append_array(line.get_data(line.get_available_bytes())[1])
		elif got:
			break
		await get_tree().process_frame
	var text := got.get_string_from_utf8()
	return [text.get_slice("\r\n", 0), text.substr(text.find("\r\n\r\n") + 4)]


func speaks_mcp() -> void:
	var hello := await ask('{"jsonrpc":"2.0","id":7,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"Mate"}}}')
	check(hello[0] == "HTTP/1.1 200 OK" and hello[1].contains('"id":7') and hello[1].contains('"protocolVersion":"2025-06-18"'), "an agent can introduce itself: %s" % [hello])
	var list := await ask('{"jsonrpc":"2.0","id":"a","method":"tools/list"}')
	check(JSON.parse_string(list[1]).result.tools.size() == port.tools.size(), "it can list its tools")
	var look := await ask('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"look","arguments":{}}}')
	check(look[1].contains("on the pier of home island") and sailor.display_name == "mate", "it sees where it stands, under its own name: %s" % look[1])
	check((await ask('{"jsonrpc":"2.0","method":"notifications/initialized"}'))[0].contains("202"), "a notification gets no answer")
	check((await ask("{}", "Origin: http://example.com\r\n"))[0].contains("403"), "a web page can't play")
	check((await ask("nonsense"))[0].contains("400"), "nonsense is refused")


func sea_waits_for_a_lone_agent() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var then: float = Sea.time
	for i in 30:
		await get_tree().process_frame
	check(Sea.time == then, "the sea stops while a lone agent thinks")
	await port.use("wait", {seconds = 2})
	check(absf(Sea.time - then - 2.0) < 0.1, "and goes on for as long as it waits, %.2f s" % (Sea.time - then))


func leaves_the_dock() -> void:
	await port.use("go", {to = "dinghy"})
	var b := sailor.boat
	check(sailor.state == Player.ABOARD and b.spec.name == "dinghy", "it boards the boat it names")
	await port.use("set_sails", {to = "reefed"})
	check(absf(b.hoists[0] - Boat.REEF) < 0.03, "it reefs, hoist %.2f" % b.hoists[0])
	await port.use("set_sails", {to = "up"})
	check(b.hoists[0] > 0.97, "and shakes the reef out")
	await port.use("trim", {degrees = 80})
	check(absf(b.trims[0] - deg_to_rad(80)) < deg_to_rad(4), "it sets a sheet, %.0f degrees" % rad_to_deg(b.trims[0]))
	var from := b.global_position
	await port.use("set_lines", {to = "off"})
	var course := Lookout.bearing(-b.global_basis.z) - 45
	await port.use("steer", {course = course})
	check(b.station_of(sailor.peer) == "tiller", "it takes the tiller")
	for i in 4:
		await port.use("wait", {seconds = 10})
	var off := wrapf(Lookout.to_yaw(course) - b.global_rotation.y, -PI, PI)
	check(b.global_position.distance_to(from) > 25.0 and absf(off) < 0.2, "alone, it sails clear of the dock on its course: %.0f m, %.0f degrees off" % [b.global_position.distance_to(from), rad_to_deg(off)])


func climbs_back_aboard() -> void:
	await port.use("set_sails", {to = "down"})
	sailor.to_world(true, sailor.boat.to_global(Vector3(1.0, 0.0, 0.0)))
	sailor.pos = sailor.boat.to_global(Vector3(1.1, -1.0, 0.0))
	for i in 8:
		await port.use("wait", {seconds = 1})
	check(sailor.state == Player.ABOARD, "whoever falls in beside the boat climbs back by reflex, state %d" % sailor.state)


func bails() -> void:
	sailor.boat.bilge = 30.0
	var said := await port.use("bail", {})
	check(sailor.boat.bilge <= 2.0 and Items.instance.held_kind(sailor.peer) == Items.BUCKET, "it finds a bucket and bails her dry: %s" % said)


func keeps_to_the_rules() -> void:
	sailor.boat.stations["tiller"] = 99
	var crew := Player.new()
	crew.name = "99"
	Player.all[99] = crew
	crew.to_boat(sailor.boat, Player.ABOARD, Vector3.ZERO)
	crew.display_name = "bob"
	var said := await port.use("steer", {course = 0})
	check(said.begins_with("bob has the tiller."), "it can't take a post from somebody: %s" % said)
	Player.all.erase(99)
	crew.free()
	await port.use("say", {text = "  hello\nthere "})
	check(sailor.said == "hello there" and sailor.said_t > 0.0, "it speaks on one line")
	said = await port.use("steer", {course = "north"})
	check(said.begins_with("which course?"), "it is told what is missing: %s" % said)
	check((await port.use("go", {to = "the moon"})).begins_with("there is no the moon"), "and what does not exist")


func fishes() -> void:
	seed(3)
	await port.use("new_sea", {})
	check(sailor.state == Player.WORLD and sailor.duty == "", "a new sea puts it back on the dock with nothing to do")
	var game: Game = port.get_parent()
	var run := game.run_id
	game.captain = 5
	game.ask_new_sea.rpc_id(1)
	check(game.run_id == run and (await port.use("new_sea", {})).begins_with("not while"), "only the captain may start one while a boat floats")
	game.captain = 1
	await port.use("go", {to = "dock end"})
	for i in 2:
		var said := await port.use("fish", {})
		for n in 6:
			if sailor.duty == "":
				break
			said = await port.use("wait", {seconds = 45})
		check(sailor.duty == "" and sailor.note != "", "fishing %d comes to an end: %s" % [i, said])
