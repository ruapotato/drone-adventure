extends Node3D
## A bank front in the world (the Candy City bank on the market island):
## fly up to it and press Interact, or land on its pad, and the bank window
## (features/shop/bank_panel.gd) opens. Crystals in the vault
## (drone.inventory["bank"]) are safe if you crash; carried ones drop.
##
## Children (made by whoever places the bank): "sell" (AudioStreamPlayer,
## the transaction sound) and "items" (unused, kept for old scenes).

const BankPanel = preload("res://features/shop/bank_panel.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

const PROMPT := "Press [interact] to open the bank vault"

var message_range = 5
var title := "CANDY CITY BANK"
var subtitle := "The chocolate-coin vault  ·  a good place to keep your crystals in case you crash"
var drone
var world
var menu_in_use := false   # true while the bank window is up
var _latched := false
var _prompt := ""


func _ready():
	drone = get_drone()
	world = drone.get("world") if drone else null


func get_drone():
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n.find_child("drone") if n else null


func has_crystals(needed):
	if drone == null:
		return false
	return int(drone.inventory.get("crystals", 0)) + int(drone.inventory.get("bank", 0)) >= needed


## Carried crystals first, then the vault.
func charge_crystals(needed):
	var carried = int(drone.inventory.get("crystals", 0))
	var from_pocket = mini(needed, carried)
	drone.inventory["crystals"] = carried - from_pocket
	if needed > from_pocket:
		drone.inventory["bank"] = maxi(int(drone.inventory.get("bank", 0)) - (needed - from_pocket), 0)


func _panel():
	var sell = get_node_or_null("sell")
	var p = BankPanel.ensure(self, sell.stream if sell else null)
	if not p.closed.is_connected(_on_closed):
		p.closed.connect(_on_closed)
	return p


func open_bank():
	if drone == null or not (drone.inventory is Dictionary):
		return
	_latched = true
	menu_in_use = true
	_set_prompt("")
	_panel().open(drone, title, subtitle)


func _on_closed():
	_latched = true
	menu_in_use = false


func _set_prompt(text: String) -> void:
	if text == _prompt:
		return
	_prompt = text
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui:
		ui.set_prompt("bank", text)   # the HUD fills in [interact] for the device in use
	elif text != "" and world and world.has_method("message"):
		world.message(Prompts.fmt(text))


func _process(_delta):
	if drone == null or not (drone.inventory is Dictionary):
		return
	for g in ["bank_panel", "shop_panel"]:
		var p = get_tree().get_first_node_in_group(g)
		if p and p.is_open:
			_set_prompt("")
			return
	var here = global_position.distance_to(drone.global_position) < message_range and not drone.dead and not drone.is_paused()
	if not here:
		_latched = false
		_set_prompt("")
		return
	if not _latched and drone.get("landed"):
		open_bank()   # landing on the bank's pad walks you straight in
		return
	_set_prompt(PROMPT)
	if Input.is_action_just_pressed("interact"):
		open_bank()
