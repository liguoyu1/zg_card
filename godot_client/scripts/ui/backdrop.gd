## 背景：水彩战场大图 + 片元级平滑压暗/暗角（单 ShaderMaterial，无分段接缝）。
class_name Backdrop
extends Control

const BG_PATH := "res://assets/ui/bg_battlefield.webp"
const MENU_BG_PATH := "res://assets/ui/bg_menu_hero.webp"
const SCRIM_SHADER := "res://shaders/backdrop_scrim.gdshader"

var _tex: Texture2D = null
var _scrim: ColorRect = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if ResourceLoader.exists(BG_PATH):
		var res := ResourceLoader.load(BG_PATH)
		if res is Texture2D:
			_tex = res as Texture2D
	_scrim = ColorRect.new()
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := ResourceLoader.load(SCRIM_SHADER) as Shader
	if sh != null:
		var mat := ShaderMaterial.new()
		mat.shader = sh
		_scrim.material = mat
	add_child(_scrim)
	queue_redraw()


func set_menu_art() -> void:
	if ResourceLoader.exists(MENU_BG_PATH):
		var res := ResourceLoader.load(MENU_BG_PATH)
		if res is Texture2D:
			_tex = res as Texture2D
			queue_redraw()


func _draw() -> void:
	var size := get_rect().size
	if size.x < 8.0 or _tex == null:
		return
	var tex_size := _tex.get_size()
	var scale := maxf(size.x / tex_size.x, size.y / tex_size.y)
	var draw_size := tex_size * scale
	var offset := (size - draw_size) * 0.5
	draw_texture_rect(_tex, Rect2(offset, draw_size), false, Color(1.04, 1.04, 1.02, 1.0))
