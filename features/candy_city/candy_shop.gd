extends "res://shop_ui.gd"
## The Sweet Spot: the Sky City's candy shop. The same shop window, items,
## parts and loadout as every other shop front (features/shop), under its
## own name, plus the shop-exclusive parts tagged "candy" in parts_data.gd
## (the Sugar-Coat Cloak). candy_city.gd builds this node with an "items"
## child (one node per "key for price") and a "sell" sound.

func _catalog():
	var c = super._catalog()
	if c != null and not ("candy" in c.shop_tags):
		c.shop_tags = ["candy"]
	return c


func open_shop():
	if _catalog() == null:
		return
	_latched = true
	_set_prompt("")
	_panel().open(catalog, _loadout(), "THE SWEET SPOT", "Sky City candy shop  ·  parts, upgrades and the Sugar-Coat Cloak")
