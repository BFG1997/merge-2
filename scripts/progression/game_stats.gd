class_name GameStats
extends RefCounted
## Игровая статистика (блок "statistics" в сохранении).

var items_spawned: int = 0
var merges_done: int = 0
var moves_done: int = 0
var orders_done: int = 0
var total_saves: int = 0
var playtime_seconds: float = 0.0


func reset() -> void:
	items_spawned = 0
	merges_done = 0
	moves_done = 0
	orders_done = 0
	total_saves = 0
	playtime_seconds = 0.0


func to_dict() -> Dictionary:
	return {
		"items_spawned": items_spawned,
		"merges_done": merges_done,
		"moves_done": moves_done,
		"orders_done": orders_done,
		"total_saves": total_saves,
		"playtime_seconds": playtime_seconds,
	}


func apply_dict(d: Dictionary) -> void:
	items_spawned = maxi(int(d.get("items_spawned", 0)), 0)
	merges_done = maxi(int(d.get("merges_done", 0)), 0)
	moves_done = maxi(int(d.get("moves_done", 0)), 0)
	orders_done = maxi(int(d.get("orders_done", 0)), 0)
	total_saves = maxi(int(d.get("total_saves", 0)), 0)
	playtime_seconds = maxf(float(d.get("playtime_seconds", 0.0)), 0.0)
