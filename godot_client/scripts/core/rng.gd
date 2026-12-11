## 对局确定性随机源（xorshift32）。
##
## 刻意不用 RandomNumberGenerator：它在不同引擎版本 / 平台上不保证同序列，
## 而联机同步、录像回放、AI 决策复现都要求「同一种子 → 同一局」。
## 状态只有一个 32 位整数，序列跨平台完全一致。
class_name Rng
extends RefCounted

const MASK := 0xFFFFFFFF

var _state: int = 0


func _init(seed_value: int = 0) -> void:
	reseed(seed_value)


func reseed(seed_value: int) -> void:
	_state = seed_value & MASK
	if _state == 0:
		_state = 0x6D2B79F5


func state() -> int:
	return _state


func _next_u32() -> int:
	var x := _state
	x = x ^ ((x << 13) & MASK)
	x = x ^ (x >> 17)
	x = x ^ ((x << 5) & MASK)
	_state = x & MASK
	return _state


## [0, n)
func next_int(n: int) -> int:
	if n <= 0:
		return 0
	return _next_u32() % n


## [from, to] 含上下界
func next_range(from: int, to: int) -> int:
	if to <= from:
		return from
	return from + next_int(to - from + 1)


func next_float() -> float:
	return float(_next_u32() & 0xFFFFFF) / float(0x1000000)


func chance(p: float) -> bool:
	return next_float() < p


func pick(items: Array) -> Variant:
	if items.is_empty():
		return null
	return items[next_int(items.size())]


func shuffled(items: Array) -> Array:
	var out := items.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := next_int(i + 1)
		var tmp: Variant = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out
