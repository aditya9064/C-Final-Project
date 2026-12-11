extends Node

# Headless proof: load the C++ GDExtension, exercise every claim, assert, quit.
var _gw : Node = null
var _ok := true
var _frames := 0

func _fail(msg: String) -> void:
	_ok = false
	print("  FAIL: ", msg)

func _ready() -> void:
	if not ClassDB.class_exists("FireteamBridge") or not ClassDB.class_exists("GameWorldNode"):
		print("SPIKE_RESULT FAIL: classes not registered (extension did not load)")
		get_tree().quit(1); return

	var b := FireteamBridge.new()

	# 1) GDScript -> C++ numeric round-trip (via fireteam::Vector2)
	var r : int = b.moved_x_times_100(2.0, 3.0)
	print("SPIKE_CALC: moved_x_times_100(2,3) = ", r, " (expect 600)")
	if r != 600: _fail("numeric round-trip")

	# 2) existing GameWorld/Entity/GameState (develop)
	var s : String = b.core_selftest()
	print("SPIKE_CORE: ", s)
	if not (s.contains("entities=2") and s.contains("health=70") and s.contains("phase=1")): _fail("core_selftest")

	# 3) teammate Weapon/Rifle (PR #16) -> FireResult::Hit == 0
	var fr : int = b.fire_result()
	print("SPIKE_WEAPON: Rifle.fire -> FireResult=", fr, " (expect 0=Hit)")
	if fr != 0: _fail("weapon fire")

	# 4) exception thrown in C++ core, caught at the boundary
	var ex : String = b.throw_and_catch()
	print("SPIKE_EXCEPT: ", ex)
	if not ex.begins_with("caught:"): _fail("exception boundary")

	# 5) teammate NetworkManager (PR #17): real ENet localhost connect
	var nc : int = b.net_connect_test()
	print("SPIKE_NET: net_connect_test = ", nc, " (1=client+server connected)")
	if nc != 1: _fail("enet localhost connect")

	# 6) engine -> C++: a C++ Node3D ticked by the physics loop. Set up now, check after frames.
	_gw = GameWorldNode.new()
	add_child(_gw)

func _physics_process(_delta: float) -> void:
	if _gw == null: return
	_frames += 1
	if _frames >= 6:
		var ticks : int = _gw.get_tick_count()
		var x : float = _gw.get_entity_x()
		print("SPIKE_TICK: engine drove GameWorldNode ", ticks, " physics ticks; entity x=", x)
		if ticks < 3: _fail("engine did not tick the C++ node")
		if x <= 0.0: _fail("engine-driven update did not advance the entity")
		print("SPIKE_RESULT ", "PASS" if _ok else "FAIL")
		get_tree().quit(0 if _ok else 1)
