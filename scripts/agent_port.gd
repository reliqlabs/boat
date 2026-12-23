class_name AgentPort extends Node

# Lets a program play its own sailor: a small MCP server (JSON-RPC over HTTP) that only this computer can reach.
# While the program is alone at sea, the sea waits for it to think.

const PORT := 24600
const PORTS := 10  # to try, so several agents can play from one computer
const VERSIONS := ["2025-11-25", "2025-06-18", "2025-03-26"]
const BIGGEST := 65536  # bytes in a request
const PATIENCE := 25.0  # s at sea before an order's answer comes without its end
const LONGEST := 45.0  # s, for wait
const HOW_TO := """You are a sailor in a co-op sailing game, aboard with other players or alone. Sails, wind and water are physical: boats heel, flood, capsize and sink.
Call look first. Orders like steer, trim and balance go on by themselves until your next order, and one sailor can do only one thing at a time.
To set out alone: go to the ketch, which gets away most surely, or a dinghy (the pram tips over easily, the schooner is a lot of work). While she is tied up, set_sails up and trim the main to 80. Then set_lines off and at once steer about 45 degrees away from the pier's line, because other boats lie ahead along it. Once clear, trim every sail to the angle look calls best, then take the tiller again.
Sheets and sails stay as you leave them, so trim, then go back to the tiller. The tiller does nothing by itself: without a hand on it she wanders.
A boat can't sail within about 45 degrees of where the wind comes from. Zigzag instead. The closer to the wind, the further in the sheet.
If she heels past 20, ease the sheet, head toward the wind, reef, or balance. Bail water before it slows her. Leave the shore clear.
Things break. A hard bump stoves in the planks: bail, and keep your weight on the other side to lift the hole out of the water. With the wind astern a boom left far out can slam across and break itself or the mast, so haul the sheet in before you turn her stern through the wind. Full sail in a storm takes the mast.
You can't swim. If you fall in beside a hull you climb out by yourself; otherwise you drown and wake at the starting dock.
People talk to you through news. Answer them with say, and tell them before you do something that affects the boat.
While you are the only player, the sea stops between your calls, so use wait to let time pass."""
const NONE := {type = "object", properties = {}}

var server := TCPServer.new()
var busy := 0
var called := ""  # what the program calls itself
var tools := [
	tool("look", "Everything you can see: yourself, the boat, wind, sails, crew, things, other boats and islands. Bearings are compass degrees."),
	tool("wait", "Let time pass. Comes back early when something happens.", {seconds = ["number", "up to 45"]}, ["seconds"]),
	tool("go", "Walk somewhere: a boat by name (boards her), ashore, dock, dock end, another player, or aboard: bow, middle, stern, port, starboard, or a post.", {to = ["string", ""]}, ["to"]),
	tool("set_sails", "Raise, reef or lower sails at their halyard. Without a sail, all of them, one mast after another.", {to = ["string", "", ["up", "reefed", "down"]], sail = ["string", "a sail on the mast you mean"]}, ["to"]),
	tool("set_lines", "Tie up to a pier within reach, or else drop the anchor in shallow water. Off casts off or raises it.", {to = ["string", "", ["off", "tied"]]}, ["to"]),
	tool("set_centreboard", "Down stops her sliding sideways. Up is for shallow water.", {to = ["string", "", ["down", "up"]]}, ["to"]),
	tool("steer", "Take the tiller and hold a compass course, or head for an island or boat by name. Goes on until your next order.", {course = ["number", "compass degrees"], toward = ["string", "for example: island 2"]}),
	tool("trim", "Take a sail's sheet. With degrees, set it and finish. Without, stay and keep it right for the wind until your next order.", {sail = ["string", "main if left out"], degrees = ["number", "how far out, 5 to 85"]}),
	tool("balance", "Keep your weight on the high side so she stays level. Goes on until your next order."),
	tool("bail", "Take a bucket and bail until the boat is dry. Puts out fires aboard first."),
	tool("fish", "Take a rod, cast, and bring in what bites. Can take a minute."),
	tool("take", "Pick something up: rod, bucket, lantern, fish.", {what = ["string", ""]}, ["what"]),
	tool("put_down", "Put down what you hold."),
	tool("say", "Say something. People within 40 m can read it.", {text = ["string", "up to 120 characters"]}, ["text"]),
	tool("hail", "Point at another player and call ahoy.", {who = ["string", ""]}, ["who"]),
	tool("stop", "Drop what you are doing and let go of any post."),
	tool("new_sea", "Start over on a new sea. Only while you are alone, or once every boat has sunk."),
]


# props is name -> [type, description, choices].
static func tool(tool_name: String, what: String, props := {}, required := []) -> Dictionary:
	var fields := {}
	for prop: String in props:
		fields[prop] = {type = props[prop][0], description = props[prop][1]}
		if props[prop].size() > 2:
			fields[prop]["enum"] = props[prop][2]
	return {name = tool_name, description = what, inputSchema = {type = "object", properties = fields, required = required}}


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	for i in PORTS:
		if server.listen(PORT + i, "127.0.0.1") == OK:
			print("agent: http://127.0.0.1:%d/mcp" % (PORT + i))
			return
	push_error("no free port for the agent")


func _exit_tree() -> void:
	server.stop()
	get_tree().paused = false
	if DisplayServer.get_name() == "headless":
		print("agent: the game is over. ", Net.last_error)
		get_tree().quit()


func _process(_delta: float) -> void:
	while server.is_connection_available():
		serve(server.take_connection())
	get_tree().paused = alone() and busy == 0
	if get_tree().paused:
		OS.delay_msec(10)


func alone() -> bool:
	return Player.all.size() == 1 and multiplayer.is_server() and multiplayer.get_peers().is_empty()


# --- HTTP ---

func serve(line: StreamPeerTCP) -> void:
	line.set_no_delay(true)
	var raw := PackedByteArray()
	var stop := Time.get_ticks_msec() + 5000
	var head := {}
	while Time.get_ticks_msec() < stop:
		line.poll()
		if line.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return
		if line.get_available_bytes() > 0:
			raw.append_array(line.get_data(line.get_available_bytes())[1])
		if raw.size() > BIGGEST:
			reply(line, "413 Content Too Large")
			return
		if head.is_empty():
			head = read_head(raw)
		if head and raw.size() >= head.ends + head.get("content-length", "0").to_int():
			await answer(line, head, raw.slice(head.ends))
			return
		await get_tree().process_frame
	line.disconnect_from_host()


# Lower case header names, plus method and the byte where the body starts. Empty until it is all there.
static func read_head(raw: PackedByteArray) -> Dictionary:
	var text := raw.get_string_from_ascii()
	var ends := text.find("\r\n\r\n")
	if ends < 0:
		return {}
	var rows := text.left(ends).split("\r\n")
	var head := {method = rows[0].get_slice(" ", 0), ends = ends + 4}
	for row in rows.slice(1):
		head[row.get_slice(":", 0).to_lower()] = row.substr(row.find(":") + 1).strip_edges()
	return head


func answer(line: StreamPeerTCP, head: Dictionary, body: PackedByteArray) -> void:
	# Browsers name the page a request comes from. No web page may sail this boat.
	if head.has("origin"):
		reply(line, "403 Forbidden")
		return
	if head.method != "POST":
		reply(line, "405 Method Not Allowed")
		return
	var json := JSON.new()
	var call: Variant = json.data if json.parse(body.get_string_from_utf8()) == OK else null
	if not call is Dictionary or not call.get("method") is String:
		reply(line, "400 Bad Request", {jsonrpc = "2.0", id = null, error = {code = -32700, message = "not a JSON-RPC request"}})
		return
	if not call.has("id"):
		reply(line, "202 Accepted")
		return
	var args: Variant = call.get("params")
	# JSON knows no whole numbers here, but some clients want their id back as one.
	var id: Variant = int(call.id) if call.id is float else call.id
	var out := {jsonrpc = "2.0", id = id}
	out.merge(await handle(call.method, args if args is Dictionary else {}))
	reply(line, "200 OK", out)


func reply(line: StreamPeerTCP, status: String, body := {}) -> void:
	var bytes := JSON.stringify(body).to_utf8_buffer() if body else PackedByteArray()
	var head := "HTTP/1.1 %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, bytes.size()]
	line.put_data(head.to_ascii_buffer() + bytes)
	line.disconnect_from_host()


# --- MCP ---

func handle(method: String, args: Dictionary) -> Dictionary:
	match method:
		"initialize":
			var who: Variant = args.get("clientInfo")
			if who is Dictionary and who.get("name") is String:
				called = who.name.to_lower().left(24)
			var version: Variant = args.get("protocolVersion")
			return {result = {protocolVersion = version if version in VERSIONS else VERSIONS[0], capabilities = {tools = {}},
				serverInfo = {name = "boat", version = "1"}, instructions = HOW_TO}}
		"ping":
			return {result = {}}
		"tools/list":
			return {result = {tools = tools}}
		"tools/call":
			var given: Variant = args.get("arguments")
			var text := await use(str(args.get("name")), given if given is Dictionary else {})
			return {result = {content = [{type = "text", text = text}], isError = false}}
	return {error = {code = -32601, message = "no method %s" % method}}


func use(what: String, args: Dictionary) -> String:
	var p := Player.mine as Sailor
	if not p:
		return "you are not in the game yet. try again in a moment."
	if called:
		p.display_name = called
	busy += 1
	var result: String = await carry_out(p, what, args)
	busy -= 1
	var lines := [result]
	for text in p.news:
		if text != result:
			lines.append("news: " + text)
	p.news.clear()
	if what != "look":
		lines.append(Lookout.in_short(p))
	return "\n".join(lines)


func text_of(args: Dictionary, field: String) -> String:
	var value: Variant = args.get(field)
	return str(value).strip_edges().to_lower() if value != null else ""


func number_of(args: Dictionary, field: String, otherwise: float) -> float:
	var value: Variant = args.get(field)
	return float(value) if value is float or value is int or (value is String and value.is_valid_float()) else otherwise


func carry_out(p: Sailor, what: String, args: Dictionary) -> String:
	var to := text_of(args, "to")
	match what:
		"look":
			await get_tree().physics_frame
			return Lookout.report(p)
		"wait":
			return await pass_time(p, clampf(number_of(args, "seconds", 10.0), 0.0, LONGEST))
		"say":
			p.speak.rpc(str(args.get("text", "")))
			return "said."
		"new_sea":
			var game: Game = get_parent()
			if not game.all_sunk() and (Player.all.size() > 1 or game.captain != p.peer):
				return "not while others are sailing."
			return await order(p, "", func(my: int) -> String:
				var before := game.run_id
				game.ask_new_sea.rpc_id(1)
				return "a new sea." if await p.answered(my, func() -> bool: return game.run_id != before) else "no answer.")
		"stop":
			return await order(p, "", func(my: int) -> String:
				var stop := await p.let_go(my)
				return stop if stop else "you stopped.")
		"go":
			return await order(p, "going to %s" % to, p.go.bind(to))
		"take":
			var thing := text_of(args, "what")
			return await order(p, "fetching a %s" % thing, func(my: int) -> String:
				var stop := await p.fetch(my, thing)
				return stop if stop else "you hold a %s." % thing)
		"put_down":
			return await order(p, "putting it down", func(my: int) -> String:
				var stop := await p.put_down(my)
				return stop if stop else "your hands are free.")
		"fish":
			return await order(p, "fishing", p.fish)
		"hail":
			var other := Lookout.find_player(text_of(args, "who"), p)
			return await order(p, "hailing", p.hail.bind(other)) if other else "nobody by that name."
	if p.state != Player.ABOARD:
		return "you are not aboard a boat."
	match what:
		"set_sails":
			return await sails(p, to, text_of(args, "sail"))
		"set_lines":
			return await order(p, "handling the lines", p.set_lines.bind(to)) if to in ["off", "tied"] else "off or tied?"
		"set_centreboard":
			return await order(p, "handling the centreboard", p.set_board.bind(to)) if to in ["down", "up"] else "down or up?"
		"steer":
			return await helm(p, args)
		"trim":
			var sail := Lookout.find_sail(p.boat, text_of(args, "sail") if args.get("sail") else "main")
			if sail < 0:
				return "she has no such sail."
			var degrees := number_of(args, "degrees", -1.0)
			if degrees >= 0.0:
				degrees = clampf(degrees, 5.0, 85.0)
			return await order(p, "trimming the %s" % p.boat.spec.sails[sail].name, p.trim.bind(sail, degrees))
		"balance":
			return await order(p, "balancing her", p.balance)
		"bail":
			return await order(p, "bailing", p.bail)
	return "no tool %s." % what


func sails(p: Sailor, to: String, sail: String) -> String:
	if to not in ["up", "reefed", "down"]:
		return "up, reefed or down?"
	var masts := range(p.boat.spec.masts.size())
	if sail:
		var index := Lookout.find_sail(p.boat, sail)
		if index < 0:
			return "she has no such sail."
		masts = [p.boat.spec.sails[index].mast]
	return await order(p, "setting sails", func(my: int) -> String:
		var done := []
		for mast: int in masts:
			done.append(await p.set_sails(my, mast, to))
			if p.halted(my):
				break
		return " ".join(done))


func helm(p: Sailor, args: Dictionary) -> String:
	var toward := text_of(args, "toward")
	if toward:
		var spot := Callable()
		var b := Lookout.find_boat(toward)
		if b:
			spot = func() -> Vector3: return b.global_position
		for i in World.instance.islands.size():
			if Lookout.island_name(i) == toward or (toward == "home" and i == 0):
				var at: Vector2 = World.instance.islands[i].pos
				spot = func() -> Vector3: return Vector3(at.x, 0.0, at.y)
		if not spot.is_valid():
			return "no %s in sight." % toward
		return await order(p, "steering for %s" % toward, p.steer.bind(func() -> float:
			return Lookout.to_yaw(Lookout.bearing(spot.call() - p.boat.global_position))))
	var course := number_of(args, "course", INF)
	if not is_finite(course):
		return "which course?"
	course = fposmod(course, 360.0)
	return await order(p, "steering %03d" % roundi(course), p.steer.bind(func() -> float: return Lookout.to_yaw(course)))


# Answers once the order is done or goes on by itself. What becomes of it later is news.
func order(p: Sailor, what: String, work: Callable) -> String:
	var done: Array[String] = []
	var late := [false]
	var run := func() -> void:
		var result: String = await p.obey(what, work)
		if late[0]:
			if not result.begins_with("dropped"):
				p.tell(result)
		else:
			done.append(result)
	run.call()
	var my := p.order
	for i in int(PATIENCE * Engine.physics_ticks_per_second):
		if done:
			return done[0]
		if p.settled and p.order == my:
			break
		await get_tree().physics_frame
	late[0] = true
	return "%s. this goes on until your next order." % what if p.settled else "still %s." % what


func pass_time(p: Sailor, seconds: float) -> String:
	var ticks := 0
	while ticks < seconds * Engine.physics_ticks_per_second and p.news.is_empty():
		await get_tree().physics_frame
		ticks += 1
	return "%d s went by." % roundi(float(ticks) / Engine.physics_ticks_per_second)
