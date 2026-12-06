extends Node3D
## Sky City shop: an uplink to Umpqua Hobby & Drone (features/shop) at the
## home pad. Same shop window, same items (the child nodes of $items, named
## "key for price"), same parts and loadout, so nothing has to be flown home.
##
## Fly within message_range: the shop window opens; close it and press
## Interact to open it again while you're still here.

const Catalog = preload("res://features/shop/catalog.gd")
const ShopPanel = preload("res://features/shop/shop_panel.gd")
const Loadout = preload("res://features/parts/loadout.gd")

const CAMPAIGN_LEVELLED = Catalog.CAMPAIGN_LEVELLED
const CAMPAIGN_STACKED = Catalog.CAMPAIGN_STACKED

var message_range = 5
var drone
var world
var catalog = null
var _latched := false
var _prompt := ""


func _ready():
	drone = get_drone()
	world = drone.world


func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))


func item_names() -> Array:
	var out = []
	for obj in $items.get_children():
		out.append(String(obj.name))
	return out


func has_crystals(needed):
	return _catalog() != null and catalog.has_crystals(needed)


func charge_crystals(needed):
	if _catalog():
		catalog.charge(needed)


func _catalog():
	if catalog == null and drone and drone.inventory is Dictionary:
		catalog = Catalog.new(drone, item_names())
	return catalog


func _panel():
	var p = get_tree().get_first_node_in_group("shop_panel")
	if p == null:
		p = ShopPanel.new()
		p.name = "shop_panel"
		add_child(p)
	if not p.closed.is_connected(_on_closed):
		p.closed.connect(_on_closed)
	if p.get_node_or_null("sell") == null and has_node("sell"):
		var s = AudioStreamPlayer.new()
		s.name = "sell"
		s.stream = $sell.stream
		s.process_mode = Node.PROCESS_MODE_ALWAYS
		p.add_child(s)
	return p


func _loadout():
	var l = get_tree().get_first_node_in_group("drone_loadout")
	if l == null:
		# No hobby shop in this world: run a loadout of our own.
		l = Loadout.new()
		l.name = "loadout"
		world.add_child(l)
	return l


func open_shop():
	if _catalog() == null:
		return
	_latched = true
	_set_prompt("")
	_panel().open(catalog, _loadout(), "UMPQUA HOBBY & DRONE", "Sky City uplink  ·  same shop, same parts, delivered to your loadout")


func _on_closed():
	_latched = true


func _set_prompt(text: String) -> void:
	if text == _prompt:
		return
	_prompt = text
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui:
		ui.set_prompt("sky_city_shop", text)
	elif text != "" and world.has_method("message"):
		world.message(text)


func _process(_delta):
	if drone == null or not (drone.inventory is Dictionary):
		return
	var p = get_tree().get_first_node_in_group("shop_panel")
	if p and p.is_open:
		return
	var here = global_position.distance_to(drone.global_position) < message_range and not drone.dead and not drone.is_paused()
	if not here:
		_latched = false
		_set_prompt("")
		return
	if not _latched:
		open_shop()
	else:
		_set_prompt("Press Interact to open the shop uplink")
		if Input.is_action_just_pressed("interact"):
			open_shop()
