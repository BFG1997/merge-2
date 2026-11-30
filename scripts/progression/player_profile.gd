class_name PlayerProfile
extends RefCounted
## Игрок: валюты и опыт. Все значения неотрицательные.

signal changed

var level: int = 1
var xp: int = 0
var coins: int = 0
var stars: int = 0


func reset() -> void:
	level = 1
	xp = 0
	coins = 0
	stars = 0
	changed.emit()


func add_coins(amount: int) -> int:
	coins = maxi(coins + amount, 0)
	changed.emit()
	return coins


func add_xp(amount: int) -> int:
	xp = maxi(xp + amount, 0)
	changed.emit()
	return xp


func add_stars(amount: int) -> int:
	stars = maxi(stars + amount, 0)
	changed.emit()
	return stars


func to_dict() -> Dictionary:
	return {
		"level": level,
		"xp": xp,
		"coins": coins,
		"stars": stars,
	}


func apply_dict(d: Dictionary) -> void:
	level = maxi(int(d.get("level", 1)), 1)
	xp = maxi(int(d.get("xp", 0)), 0)
	coins = maxi(int(d.get("coins", 0)), 0)
	stars = maxi(int(d.get("stars", 0)), 0)
	changed.emit()
