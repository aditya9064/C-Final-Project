extends RefCounted

const SIDE := 10
const TOTAL := 2 * SIDE
const NAMES := ["TEAL", "ORANGE"]
const BOTS := ["KITE", "LYNX", "MICA", "BIRCH", "EMBER", "ROOK", "TALON", "SABLE", "JUNO", "NOVA",
	"ONYX", "GULL", "ASH", "IVY", "REED", "FINCH", "WREN", "FLINT", "VALE", "CIRRUS"]

static func display(player: Dictionary, slot: int) -> String:
	if player.controller != 1:
		return BOTS[slot]
	return player.get("tag", "") if not str(player.get("tag", "")).is_empty() else "PLAYER-%02d" % (slot + 1)

static func valid_tag(tag: String) -> bool:
	if tag.length() > 10:
		return false
	for c in tag:
		if not c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_":
			return false
	return true
