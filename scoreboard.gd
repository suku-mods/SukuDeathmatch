extends Node
## The Deathmatch HUD. In the race HUD's top-left RankPanel (res://ui/hud.gd,
## under AutumnHUD) the place, lap and race clock are hidden and copies of
## those labels (same fonts and look) show your kills, the time left and,
## below them, the leaders. SukuLoader grows the panel to fit them.
## Freed with the race scene or by main.gd.

const LEADERS := 5
const ROW_HEIGHT := 22.0
const RETRY := 0.5
const TIME_GAP := 8.0  # the time left sits this much lower than the lap did

var main: Node  # main.gd
var _panel: Control
var _kills_label: Label
var _time_label: Label
var _rows: Array[Label] = []
var _hidden: Array[CanvasItem] = []
var _retry := 0.0


func _process(delta: float) -> void:
	if not is_instance_valid(_panel):
		_retry -= delta
		if _retry > 0.0:
			return
		_retry = RETRY
		_attach()
		if not is_instance_valid(_panel):
			return
	for node in _hidden:
		if is_instance_valid(node):
			node.visible = false
	var player: Node = main.race.player
	var mine: int = main.kills_of(player) if is_instance_valid(player) else 0
	_kills_label.text = "%d / %d" % [mine, main.kill_limit]
	var left: float = main.time_left()
	_time_label.text = "%d:%02d LEFT" % [int(left) / 60, int(left) % 60]
	var order: Array = main.ranking()
	var shown: Array = order.slice(0, LEADERS)
	if is_instance_valid(player) and not player in shown:
		shown.append(player)
	for i in _rows.size():
		var row := _rows[i]
		if i >= shown.size():
			row.visible = false
			continue
		var kart: Node = shown[i]
		var place := order.find(kart) + 1
		var name: String = "You" if kart == player else main.name_of(kart)
		row.text = "%d. %s   %d" % [place, name, main.kills_of(kart)]
		row.modulate = Color(1.0, 0.85, 0.35) if kart == player else Color.WHITE
		row.visible = true


func _exit_tree() -> void:
	for node in _hidden:
		if is_instance_valid(node):
			node.visible = true
	for node in [_kills_label, _time_label] + _rows:
		if is_instance_valid(node):
			node.queue_free()


func _attach() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var panel := scene.find_child("RankPanel", true, false) as Control
	if panel == null:
		return
	var rank := panel.find_child("RankValue", true, false) as Label
	var lap := panel.find_child("LapValue", true, false) as Label
	if rank == null or lap == null:
		main.loader.log_error("%s: the HUD's RankPanel has no RankValue/LapValue; no scoreboard" % main.ID)
		set_process(false)
		return
	_panel = panel
	for name in ["RankValue", "RankOutgoing", "LapValue", "RaceTime"]:
		var node := panel.find_child(name, true, false) as CanvasItem
		if node != null:
			_hidden.append(node)
	_kills_label = rank.duplicate(0) as Label
	_kills_label.name = "DeathmatchKills"
	_kills_label.visible = true
	rank.get_parent().add_child(_kills_label)
	_time_label = lap.duplicate(0) as Label
	_time_label.name = "DeathmatchTime"
	_time_label.visible = true
	_time_label.position.y += TIME_GAP
	lap.get_parent().add_child(_time_label)
	var top := _time_label.position.y + lap.size.y + 4.0
	for i in LEADERS + 1:
		var row := lap.duplicate(0) as Label
		row.name = "DeathmatchLeader%d" % i
		row.position = Vector2(lap.position.x, top + i * ROW_HEIGHT)
		row.size = Vector2(lap.size.x, ROW_HEIGHT)
		row.visible = false
		lap.get_parent().add_child(row)
		_rows.append(row)
