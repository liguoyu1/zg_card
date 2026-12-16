## 文本清洗：把字体里没有的字符剔掉。
##
## 服务端下发的公告标题常带 emoji（🔔 📢 🎉…），而随包字体是子集化的，
## 缺字形的地方会渲染成"豆腐块"——用户在主菜单公告条上看到的方框就是这么来的。
## 这里按随包字体逐字符判断，保不住的直接丢掉，而不是留给引擎画空框。
class_name TextSanitizer
extends RefCounted

static var _fonts: Array[Font] = []


static func _load_fonts() -> Array[Font]:
	if not _fonts.is_empty():
		return _fonts
	# 必须包含随包的全部字体，否则该语言的字符会被当成「缺字形」清掉：
	# 之前漏了 ui_thai.ttf，泰语的公告被整段删空（泰语是正式支持语言）。
	for path in ["res://assets/fonts/ui_regular.ttf", "res://assets/fonts/ui_title.ttf",
			"res://assets/fonts/ui_symbols.ttf", "res://assets/fonts/ui_thai.ttf"]:
		if ResourceLoader.exists(path):
			var f := load(path) as Font
			if f != null:
				_fonts.append(f)
	return _fonts


## 去掉字体不支持的可打印字符；保留换行与空格，结果 strip
static func clean(text: String) -> String:
	if text == "":
		return ""
	var fonts := _load_fonts()
	if fonts.is_empty():
		return text
	var out := ""
	for i in text.length():
		var code := text.unicode_at(i)
		if code == 10:
			out += "\n"
			continue
		if code == 9 or code == 32:
			out += " "
			continue
		if code < 32:
			continue
		# 变体选择符 / 零宽连接符 / 肤色修饰：emoji 残留，直接丢
		if code == 0xFE0F or code == 0xFE0E or code == 0x200D or (code >= 0x1F3FB and code <= 0x1F3FF):
			continue
		var ok := false
		for f in fonts:
			if f.has_char(code):
				ok = true
				break
		if ok:
			out += String.chr(code)
	if out.strip_edges() == "":
		# 整条都是 emoji 时不能返回空，否则公告条只剩"公告 |"
		return ""
	return out.strip_edges()