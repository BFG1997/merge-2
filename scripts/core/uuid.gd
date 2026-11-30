class_name UuidUtil
extends RefCounted
## Генерация UUID v4 для instance_id предметов, profile_id и last_write_id.


static func generate() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var b := PackedByteArray()
	b.resize(16)
	for i in range(16):
		b[i] = rng.randi() % 256
	# версия 4 и вариант RFC 4122
	b[6] = (b[6] & 0x0F) | 0x40
	b[8] = (b[8] & 0x3F) | 0x80
	var hex := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [
		hex.substr(0, 8),
		hex.substr(8, 4),
		hex.substr(12, 4),
		hex.substr(16, 4),
		hex.substr(20, 12),
	]
