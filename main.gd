extends Node
## SukuDeathmatch: a race mode where kills count, not laps. Every item hit
## on another racer is a kill. First to the kill limit wins; when the timer
## runs out, the most kills win. Offline and online (every racer needs this
## mod, same version).
##
## How (see README.md):
## - The mode is a loader race mode (course select and the online lobby).
## - Laps: race.total_laps is set out of reach, so nobody finishes by
##   driving. The HUD's place and lap are hidden; scoreboard.gd shows the
##   kills, the time left and the leaders.
## - Kills: race.attack_landed(attacker, target, kind) on the game that runs
##   the race (offline, or the host); the host sends the scores to the guests.
##   One per racer hit (a doll that catches 3 scores 3), except the Maid's
##   Pocket Watch: it hits everyone at once, so one use scores 1.
## - The end: every kart is finished in kill order (race._finish), so the
##   game's own finish, results screen and online flow show the ranking.
##   The game ends a race as soon as the player finishes, so the race is
##   held in its FINISH phase while the karts finish (_end_race() returns
##   early then), and ended once after. The player's finish counts as an
##   autopilot finish: no track record from a deathmatch.

const ID := "suku_deathmatch"
const MODE := "deathmatch"
const NO_LAPS := 100000
const RESULTS_SCRIPT := "res://ui/results_screen.gd"
const DEFAULT_KILLS := 10
const DEFAULT_MINUTES := 5.0

var mod_dir: String
var loader: Node

var race: Node
var active := false
var kill_limit := DEFAULT_KILLS
var seconds := DEFAULT_MINUTES * 60.0
## kart index (loader.kart_index) -> kills.
var kills := {}
var _ended := false
## Kills at the end, by racer index (the results screen's row id); kept
## until the next race loads.
var _final := {}
## The Maid's Pocket Watch (ItemDB.Kind.WATCH) hits every other racer at
## once; one use scores 1 kill. attacker index -> race time of its last
## watch kill.
var _watch_kind := -1
var _watch_kills := {}
const WATCH_WINDOW := 3.0  # seconds: watch hits closer than this are one use
var _board: Node


func _ready() -> void:
	loader.register_race_mode(ID, {"key": MODE, "name": "Deathmatch"})
	loader.net_on_message(ID, _on_net)
	loader.race_loaded.connect(func(found: Node) -> void:
		race = found
		_final.clear()
		_stop())
	loader.watch_nodes(ID, RESULTS_SCRIPT, _on_results)
	loader.race_restarted.connect(func(_found: Node) -> void: _stop())
	loader.race_left.connect(func() -> void:
		_stop()
		race = null)


func _process(_delta: float) -> void:
	if race == null or not is_instance_valid(race):
		return
	# Online the host's word on the mode and the mod check can come after
	# the race scene: start as soon as both say yes.
	if not active and loader.is_race_mode(ID, MODE):
		_start()
	if active and not _ended and loader.is_host() and _phase() == _phase_value("RACING"):
		if float(race.get("_race_time")) >= seconds or _leader_kills() >= kill_limit:
			_end()


func _start() -> void:
	active = true
	_ended = false
	kills.clear()
	race.total_laps = NO_LAPS
	_watch_kills.clear()
	var item_db := load("res://items/item_db.gd") as GDScript
	if item_db != null:
		_watch_kind = int(item_db.get_script_constant_map().get("Kind", {}).get("WATCH", -1))
	if loader.is_host():
		kill_limit = int(loader.get_setting(ID, "kill_limit", DEFAULT_KILLS))
		seconds = float(loader.get_setting(ID, "minutes", DEFAULT_MINUTES)) * 60.0
		if not race.attack_landed.is_connected(_on_attack):
			race.attack_landed.connect(_on_attack)
		_send_scores()
	_board = (load(mod_dir.path_join("scoreboard.gd")) as GDScript).new()
	_board.name = "DeathmatchScoreboard"
	_board.main = self
	get_tree().current_scene.add_child(_board)
	loader.log_info("%s: deathmatch: first to %d kills, %d min" % [ID, kill_limit, int(seconds / 60.0)])


func _stop() -> void:
	active = false
	kills.clear()
	if is_instance_valid(race) and race.attack_landed.is_connected(_on_attack):
		race.attack_landed.disconnect(_on_attack)
	if is_instance_valid(_board):
		_board.queue_free()
	_board = null


func _on_attack(attacker: Node, target: Node, kind: int) -> void:
	if not active or _ended or attacker == null or target == null or attacker == target:
		return
	if not is_instance_valid(attacker) or attacker.finished:
		return
	var index: int = loader.kart_index(attacker)
	if kind == _watch_kind and _watch_kind >= 0:
		var now := float(race.get("_race_time"))
		if now - float(_watch_kills.get(index, -INF)) < WATCH_WINDOW:
			return
		_watch_kills[index] = now
	kills[index] = int(kills.get(index, 0)) + 1
	_send_scores()


## A kart's name as the game shows it: bots (racer_name "CPU3", meta
## human_player false) by their character ("Sukusuku Alice",
## res://kart/characters/character_db.gd), people by racer_name (the
## online name, or "P1").
func name_of(kart: Node) -> String:
	if not bool(kart.get_meta("human_player", true)) and _characters != null:
		return str(_characters.display_name(str(kart.character_id)))
	return str(kart.racer_name)


var _characters: GDScript = load("res://kart/characters/character_db.gd")


func kills_of(kart: Node) -> int:
	return int(kills.get(loader.kart_index(kart), 0))


func _leader_kills() -> int:
	var best := 0
	for count in kills.values():
		best = maxi(best, int(count))
	return best


## Seconds left (0 once over).
func time_left() -> float:
	if race == null:
		return seconds
	return maxf(0.0, seconds - float(race.get("_race_time")))


## Karts best first: kills, then the game's place (who is further ahead).
func ranking() -> Array:
	var list: Array = race.karts.filter(func(kart: Node) -> bool: return is_instance_valid(kart))
	list.sort_custom(func(a: Node, b: Node) -> bool:
		var ka := kills_of(a)
		var kb := kills_of(b)
		return ka > kb if ka != kb else int(a.place) < int(b.place))
	return list


# --- The end -------------------------------------------------------------------

func _end() -> void:
	_ended = true
	var order := ranking()
	var racing := _phase_value("RACING")
	race.phase = _phase_value("FINISH")  # holds off _end_race() while karts finish
	var player: Node = race.player
	for kart in order:
		if kart.finished:
			continue
		var autopilot: bool = kart.get_meta("debug_ai_autopilot", false)
		if kart == player:
			kart.set_meta("debug_ai_autopilot", true)  # no track record
		race._finish(kart)
		if kart == player and not autopilot:
			kart.remove_meta("debug_ai_autopilot")
	_keep_final()
	race.phase = racing
	race._end_race()
	var top: Node = order[0] if not order.is_empty() else null
	loader.log_info("%s: deathmatch over: %s wins with %d kill(s)" % [ID, loader.describe_kart(top) if top != null else "nobody", kills_of(top) if top != null else 0])
	if loader.is_online():
		loader.net_send(ID, ["over"])


func _phase() -> int:
	return int(race.get("phase"))


func _phase_value(name: String) -> int:
	var phases: Dictionary = race.get_script().get_script_constant_map().get("Phase", {})
	return int(phases.get(name, -1))


## The results screen (res://ui/results_screen.gd, rows built in _ready():
## one "ResultRow<n>" per row of its `rows`, whose "id" is the racer index;
## the time is the row's right-aligned label): kills instead of times.
func _keep_final() -> void:
	_final.clear()
	for index in kills:
		var kart: Node = loader.kart_at(int(index))
		if kart != null:
			_final[int(kart.get_meta("racer_index", index))] = int(kills[index])


func _on_results(screen: Node) -> void:
	if _final.is_empty() or bool(screen.get("overall")):
		return
	var rows: Array = screen.get("rows")
	for i in rows.size():
		var row_node := screen.find_child("ResultRow%d" % (i + 1), true, false)
		if row_node == null:
			continue
		for child in row_node.get_children():
			if child is Label and child.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
				child.text = "%d FRAGS" % int(_final.get(int(rows[i].id), 0))
	for label in screen.find_children("*", "Label", true, false):
		if label.text.ends_with("RACE RESULT"):
			label.text = label.text.replace("RACE RESULT", "DEATHMATCH")


# --- Online -----------------------------------------------------------------------

func _send_scores() -> void:
	if loader.is_online() and loader.is_host():
		loader.net_send(ID, ["scores", kills, kill_limit, seconds])


func _on_net(from: int, data: Variant) -> void:
	if from != 1 or not data is Array or data.is_empty():
		return
	match str(data[0]):
		"scores":
			if data.size() >= 4 and data[1] is Dictionary:
				kills = data[1]
				kill_limit = int(data[2])
				seconds = float(data[3])
		"over":
			_ended = true
			_keep_final()
