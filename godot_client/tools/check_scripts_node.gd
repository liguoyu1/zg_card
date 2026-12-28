## 全量脚本编译检查（作为场景运行，autoload 齐全，load() 才会真正编译）。
##
## 用法：
##   /Users/liguoyu/.local/bin/godot --headless --path . res://tools/check_scripts.tscn
##
## 为什么不用 `--script tools/check_scripts.gd`：那种模式下 Locale/Meta/Router 等
## autoload 不存在，全站脚本都会报 "Identifier not found"，等于没检查。
extends Node


func _ready() -> void:
	var files: Array[String] = []
	_collect("res://scripts", files)
	var bad: Array[String] = []
	for f in files:
		if load(f) == null:
			bad.append(f)
	print("---- checked %d scripts, failed %d ----" % [files.size(), bad.size()])
	for f in bad:
		print("FAILED: ", f)
	get_tree().quit(1 if bad.size() > 0 else 0)


func _collect(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		var full := dir_path + "/" + n
		if d.current_is_dir():
			if not n.begins_with("."):
				_collect(full, out)
		elif n.ends_with(".gd"):
			out.append(full)
		n = d.get_next()
	d.list_dir_end()
