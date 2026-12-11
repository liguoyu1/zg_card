## 卡牌实体：既是数据定义，也是对局中的实例（带 uid 与状态位）。
##
## 与 Flutter 版的差异：不再每步 copyWith 造新对象，改为显式 `clone()` +
## 就地修改。战斗动画需要持有「同一张牌的引用」去补间，不可变对象会让
## 引用失效。需要快照时（亡语结算、AI 推演）调用 clone()。
class_name CardData
extends RefCounted

var base_id: String = ""
var uid: String = ""
var name: String = ""
var type: int = Enums.MINION
var cost: int = 0
var attack: int = 0
var health: int = 0
var max_health: int = 0
var keywords: int = 0
var owner: String = "neutral"
var rarity: int = Enums.COMMON
var description: String = ""
var flavor: String = ""
var image: String = ""

var has_attacked_this_turn: bool = false
var is_dormant: bool = false
var used_first_windfury_attack: bool = false


static func from_dict(d: Dictionary) -> CardData:
	var c := CardData.new()
	c.base_id = str(d.get("id", ""))
	c.uid = c.base_id
	c.name = str(d.get("name", c.base_id))
	c.type = Enums.type_from_key(str(d.get("type", "minion")))
	c.cost = int(d.get("cost", 0))
	c.attack = int(d.get("attack", 0))
	c.health = int(d.get("health", 0))
	c.max_health = int(d.get("max_health", c.health))
	c.keywords = Enums.keywords_from_keys(d.get("keywords", []))
	c.owner = str(d.get("owner", "neutral"))
	c.rarity = Enums.rarity_from_key(str(d.get("rarity", "common")))
	c.description = str(d.get("description", ""))
	c.flavor = str(d.get("flavor", ""))
	c.image = str(d.get("image", ""))
	return c


func clone() -> CardData:
	var c := CardData.new()
	c.base_id = base_id
	c.uid = uid
	c.name = name
	c.type = type
	c.cost = cost
	c.attack = attack
	c.health = health
	c.max_health = max_health
	c.keywords = keywords
	c.owner = owner
	c.rarity = rarity
	c.description = description
	c.flavor = flavor
	c.image = image
	c.has_attacked_this_turn = has_attacked_this_turn
	c.is_dormant = is_dormant
	c.used_first_windfury_attack = used_first_windfury_attack
	return c


func is_minion() -> bool:
	return type == Enums.MINION


func is_spell() -> bool:
	return type == Enums.SPELL


func is_weapon() -> bool:
	return type == Enums.WEAPON


func has(kw: int) -> bool:
	return (keywords & kw) != 0


func add_keywords(bits: int) -> void:
	keywords |= bits


func remove_keywords(bits: int) -> void:
	keywords &= ~bits


func can_attack() -> bool:
	if not is_minion():
		return false
	if is_dormant:
		return false
	if has_attacked_this_turn:
		return false
	if attack <= 0:
		return false
	return true


func buff(atk: int, hp: int, keywords_to_add: int = 0) -> void:
	attack = maxi(0, attack + atk)
	health += hp
	if max_health > 0:
		max_health = maxi(health, max_health + hp)
	keywords |= keywords_to_add


func take_damage(amount: int) -> void:
	health -= amount


func is_dead() -> bool:
	return health <= 0


func weight() -> int:
	return attack + health
