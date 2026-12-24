extends "res://tests/test_save.gd"


func _run_work15() -> void:
        await super()
        _current = "work15_1_portraits"
        var registry := _registry()
        var card = load("res://scripts/ui/order_card.gd").new()
        _tree.root.add_child(card)
        var sample := registry.get_order("story_30").duplicate(true) as OrderDefinition
        sample.character_avatar_path = "res://assets/characters/tikhon.png"
        var previous: Texture2D
        for id in ["marta", "tikhon", "goro", "roswell", "candice"]:
                sample.character_id = id
                card._show_customer(sample)
                var texture: Texture2D = card.avatar_image.texture
                check(texture != null and texture.resource_path == "res://assets/characters/%s.png" % id,
                        "W151 path " + id)
                check(texture != previous and card.avatar_image.visible and not card.avatar_text.visible,
                        "W151 switch " + id)
                card._show_customer(sample)
                check(card.avatar_image.texture == texture, "W151 reuse " + id)
                var pixels := texture.get_image() if texture != null else null
                check(pixels != null and pixels.detect_alpha() == Image.ALPHA_BLEND and pixels.has_mipmaps(),
                        "W151 alpha mipmaps " + id)
                previous = texture
        sample.character_id = "unknown"
        card._show_customer(sample)
        check(card.avatar_image.texture == null and card.avatar_text.visible
                and card.avatar_text.text == sample.character_name.left(1), "W151 unknown")
        check(card.avatar_image.mouse_filter == Control.MOUSE_FILTER_IGNORE
                and card.avatar.mouse_filter == Control.MOUSE_FILTER_IGNORE, "W151 input")
        card.free()
        for n in range(1, 31):
                var order := registry.get_order("story_%02d" % n)
                check(order.character_id in ["marta", "tikhon"], "W151 story %d" % n)
        for customer in OrderService.REPEAT_CUSTOMERS:
                check(customer.character_id in ["marta", "tikhon"], "W151 repeat " + customer.character_id)
