extends RefCounted

const CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6
const SIDE := 10
const TOTAL := 2 * SIDE
const NAMES := ["TEAL", "ORANGE"]
const BOTS := ["KITE", "LYNX", "MICA", "BIRCH", "EMBER", "ROOK", "TALON", "SABLE", "JUNO", "NOVA",
	"ONYX", "GULL", "ASH", "IVY", "REED", "FINCH", "WREN", "FLINT", "VALE", "CIRRUS"]

static func display(player: Dictionary, slot: int) -> String:
	if player.controller == 0:
		return "Open"
	if player.controller == 2:
		return BOTS[slot]
	return player.get("tag", "") if not str(player.get("tag", "")).is_empty() else "PLAYER-%02d" % (slot + 1)

static func valid_tag(tag: String) -> bool:
	if tag.length() > 10:
		return false
	for c in tag:
		if not c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_":
			return false
	return true

static func valid_code(code: String) -> bool:
	if code.length() != CODE_LENGTH:
		return false
	for c in code:
		if not c in CODE_ALPHABET:
			return false
	return true
