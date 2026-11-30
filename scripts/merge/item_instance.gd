class_name ItemInstance
extends RefCounted
## Экземпляр предмета на поле. У каждого свой уникальный instance_id:
## два предмета одного item_id — это РАЗНЫЕ экземпляры.

var instance_id: String
var item_id: String
var created_at_unix: float


func _init(p_item_id: String = "", p_instance_id: String = "") -> void:
	item_id = p_item_id
	created_at_unix = Time.get_unix_time_from_system()
	if p_instance_id == "":
		instance_id = UuidUtil.generate()
	else:
		instance_id = p_instance_id


func to_dict() -> Dictionary:
	return {
		"instance_id": instance_id,
		"item_id": item_id,
		"created_at": created_at_unix,
	}


static func from_dict(d: Dictionary) -> ItemInstance:
	var it := ItemInstance.new(String(d.get("item_id", "")), String(d.get("instance_id", "")))
	it.created_at_unix = float(d.get("created_at", 0.0))
	return it
