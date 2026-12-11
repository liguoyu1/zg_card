## 英雄定义（含英雄技能）。对局中英雄本身不复制，只复制血量。
class_name HeroData
extends RefCounted

var id: String = ""
var name: String = ""
var class_id: String = "neutral"
var kingdom: String = ""
var health: int = 30
var power_name: String = ""
var power_desc: String = ""
var skill: String = Enums.SKILL_DEFENSIVE
var flavor: String = ""
var art: String = ""


static func from_dict(d: Dictionary) -> HeroData:
	var h := HeroData.new()
	h.id = str(d.get("id", ""))
	h.name = str(d.get("name", h.id))
	h.class_id = str(d.get("class", "neutral"))
	h.kingdom = str(d.get("kingdom", ""))
	h.health = int(d.get("health", 30))
	h.power_name = str(d.get("power_name", ""))
	h.power_desc = str(d.get("power_desc", ""))
	h.skill = str(d.get("skill", Enums.SKILL_DEFENSIVE))
	h.flavor = str(d.get("flavor", ""))
	h.art = str(d.get("art", ""))
	return h
