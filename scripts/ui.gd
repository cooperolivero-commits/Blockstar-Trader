extends CanvasLayer
## Every screen and HUD element. Menus are plain Godot controls, so mouse, keyboard and controller
## (D-pad / stick + A, B to go back) all work, and the focused button is outlined in cyan.

var main
var th: Theme
var font: Font
var hud: Control
var stat: RichTextLabel
var statbox: Control
var stat_h := 150.0
var deco: Control
var objbox: VBoxContainer
var topbar: HBoxContainer
var radar: Control
var marks: Control
var prompt_l: Label
var hint_l: Label
var toasts: VBoxContainer
var fade: ColorRect
var hitflash: ColorRect
var cloud: ColorRect
var flashr: ColorRect
var ov: Control
var panel: PanelContainer
var title_l: Label
var tabs_box: HBoxContainer
var content: VBoxContainer
var scroll: ScrollContainer
var kind := ""
var builder: Callable
var after_close: Callable
var prompt_t := ""
var prompt_small := false
var prompt_small_show := false
var prompt_box: Control
var hyper_k := 0.0
var hyper_box: Control
var cs_box: Control
var cs_lines := []
var cs_i := 0
var cs_t := 0.0
var cs_done = Callable()
var cs_port: SubViewport
var cs_kind := ""
var crawl_t := -1.0
var wheel_kind := ""
var wheel_items := []
var wheel_sel := -1
var wheel_vec = Vector2.ZERO
var wheel_box: Control
var prompt_show := ""
var stat_t := 0.0
var shake_t := 0.0
var map_tab := "galaxy"
var gal_sel := -1
var preview_vp: SubViewport
var preview_hero: Node3D
var preview_look := {}
var focus_idx := 0

const GOLD := Color(1.0, 0.82, 0.25)
const DIM := Color(0.7, 0.74, 0.82)
const BAD := Color(1.0, 0.4, 0.45)
const GOOD := Color(0.55, 1.0, 0.6)

class DrawBox extends Control:
	var fn: Callable
	func _draw() -> void:
		if fn.is_valid():
			fn.call(self)

func _ready() -> void:
	layer = 10
	font = ThemeDB.fallback_font
	make_theme()
	hud = Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.theme = th
	add_child(hud)
	marks = DrawBox.new()
	marks.fn = draw_marks_all
	marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(marks)
	statbox = DrawBox.new()
	statbox.fn = draw_stat
	statbox.position = Vector2(14, 14)
	statbox.size = Vector2(440, 150)
	statbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(statbox)
	objbox = VBoxContainer.new()
	objbox.position = Vector2(12, 230)
	objbox.custom_minimum_size = Vector2(360, 0)
	hud.add_child(objbox)
	topbar = HBoxContainer.new()
	place(topbar, Control.PRESET_TOP_RIGHT, -330, 12, -12, 52)
	topbar.custom_minimum_size = Vector2(318, 40)
	topbar.alignment = BoxContainer.ALIGNMENT_END
	hud.add_child(topbar)
	topbar.add_child(btn("? Help", toggle_help))
	topbar.add_child(btn("Map", toggle_maps))
	topbar.add_child(btn("Menu", open_pause))
	for b in topbar.get_children():
		b.focus_mode = Control.FOCUS_NONE
	radar = DrawBox.new()
	radar.fn = draw_radar
	place(radar, Control.PRESET_TOP_RIGHT, -192, 60, -12, 240)
	radar.custom_minimum_size = Vector2(180, 180)
	radar.size = Vector2(180, 180)
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(radar)
	prompt_l = Label.new()
	prompt_l.visible = false
	hud.add_child(prompt_l)
	hint_l = Label.new()
	hint_l.visible = false
	hud.add_child(hint_l)
	# prompts are drawn as button badges + words
	prompt_box = DrawBox.new()
	prompt_box.fn = draw_prompts
	prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(prompt_box, Control.PRESET_FULL_RECT, 0, 0, 0, 0)
	hud.add_child(prompt_box)
	hyper_box = DrawBox.new()
	hyper_box.fn = draw_hyper
	hyper_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(hyper_box, Control.PRESET_FULL_RECT, 0, 0, 0, 0)
	add_child(hyper_box)
	move_child(hyper_box, 0)
	wheel_box = DrawBox.new()
	wheel_box.fn = draw_wheel
	wheel_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wheel_box.visible = false
	place(wheel_box, Control.PRESET_FULL_RECT, 0, 0, 0, 0)
	hud.add_child(wheel_box)
	cs_box = DrawBox.new()
	cs_box.fn = draw_cutscene
	cs_box.mouse_filter = Control.MOUSE_FILTER_STOP
	cs_box.visible = false
	place(cs_box, Control.PRESET_FULL_RECT, 0, 0, 0, 0)
	add_child(cs_box)
	toasts = VBoxContainer.new()
	place(toasts, Control.PRESET_CENTER_TOP, -330, 60, 330, 420)
	toasts.custom_minimum_size = Vector2(660, 0)
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toasts)
	hitflash = full_rect(Color(1, 0, 0, 0))
	cloud = full_rect(Color(1, 1, 1, 0))
	flashr = full_rect(Color(1, 1, 1, 0))
	# overlay
	ov = Control.new()
	ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ov.theme = th
	ov.visible = false
	add_child(ov)
	var dim := ColorRect.new()
	dim.color = Color(0, 0.01, 0.03, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ov.add_child(dim)
	panel = PanelContainer.new()
	place(panel, Control.PRESET_CENTER, -490, -340, 490, 340)
	deco = DrawBox.new()
	deco.fn = draw_deco
	deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ov.add_child(deco)
	place(deco, Control.PRESET_CENTER, -490, -340, 490, 340)
	ov.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	panel.add_child(pv)
	var head := HBoxContainer.new()
	pv.add_child(head)
	title_l = Label.new()
	title_l.add_theme_font_size_override("font_size", px(26))
	title_l.add_theme_font_override("font", font_t)
	title_l.add_theme_color_override("font_color", GOLD)
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_l)
	tabs_box = HBoxContainer.new()
	head.add_child(tabs_box)
	var cl = btn("Close", back)
	cl.name = "CloseBtn"
	head.add_child(cl)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = false
	get_viewport().gui_focus_changed.connect(_focus_changed)
	pv.add_child(scroll)
	# a right gutter so the scroll bar never covers buttons at the end of a row
	var gutter := MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 22)
	scroll.add_child(gutter)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	gutter.add_child(content)
	nav_hint = lbl("", 15, Color(0.53, 0.87, 0.95))
	nav_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(nav_hint)
	fade = full_rect(Color(0, 0, 0, 0))
	make_preview()
	hud.visible = false
	refresh()

func place(c:Control, preset:int, l:float, t:float, r:float, b:float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b

func draw_deco(c:Control) -> void:
	var w = c.size.x
	var h = c.size.y
	var L := 34.0
	var o := -7.0
	var col := Color(1.0, 0.76, 0.29, 0.95)
	for corner in [Vector2(o, o), Vector2(w - o, o), Vector2(o, h - o), Vector2(w - o, h - o)]:
		var sx = 1.0 if corner.x < w / 2 else -1.0
		var sy = 1.0 if corner.y < h / 2 else -1.0
		c.draw_line(corner, corner + Vector2(L * sx, 0), col, 3)
		c.draw_line(corner, corner + Vector2(0, L * sy), col, 3)
	# header rule under the title, with a cyan chip
	c.draw_rect(Rect2(20, 54, w - 40, 1), Color(1.0, 0.76, 0.29, 0.45))
	c.draw_rect(Rect2(20, 52, 120, 3), Color(1.0, 0.76, 0.29, 0.9))
	c.draw_rect(Rect2(146, 52, 26, 3), Color(0.43, 0.82, 1.0, 0.9))

func full_rect(c:Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r

var font_b: Font
var font_t: FontVariation

func make_theme() -> void:
	var fr: Font = Game.pixel_font(false)
	var fb: Font = Game.pixel_font(true)
	font = fr
	font_b = fb
	font_t = FontVariation.new()
	font_t.base_font = fb
	font_t.spacing_glyph = 2
	th = Theme.new()
	th.default_font = fr
	th.default_font_size = 16
	var pn := StyleBoxFlat.new()
	pn.bg_color = Color(0.027, 0.043, 0.075, 0.95)
	pn.border_color = Color(1.0, 0.76, 0.29, 0.85)
	pn.set_border_width_all(1)
	pn.border_width_top = 2
	pn.shadow_color = Color(1.0, 0.7, 0.2, 0.16)
	pn.shadow_size = 14
	pn.set_content_margin_all(20)
	pn.content_margin_top = 16
	th.set_stylebox("panel", "PanelContainer", pn)
	var b := StyleBoxFlat.new()
	b.bg_color = Color(0.07, 0.1, 0.16, 0.96)
	b.border_color = Color(0.3, 0.4, 0.55, 0.9)
	b.set_border_width_all(1)
	b.skew = Vector2.ZERO
	b.content_margin_left = 18
	b.content_margin_right = 18
	b.content_margin_top = 7
	b.content_margin_bottom = 7
	var bh: StyleBoxFlat = b.duplicate()
	bh.border_color = Color(0.45, 0.82, 1.0)
	bh.bg_color = Color(0.09, 0.16, 0.24, 1)
	var bp: StyleBoxFlat = b.duplicate()
	bp.bg_color = GOLD
	bp.border_color = GOLD
	var bf: StyleBoxFlat = b.duplicate()
	bf.border_color = GOLD
	bf.set_border_width_all(3)
	bf.border_width_left = 8
	bf.bg_color = Color(0.05, 0.25, 0.34, 1)
	bf.border_color = Color(0.38, 0.97, 1.0)
	bf.shadow_color = Color(1.0, 0.75, 0.2, 0.35)
	bf.shadow_size = 8
	var bd: StyleBoxFlat = b.duplicate()
	bd.bg_color = Color(0.05, 0.06, 0.09, 0.85)
	bd.border_color = Color(0.18, 0.2, 0.25, 0.9)
	th.set_stylebox("normal", "Button", b)
	th.set_stylebox("hover", "Button", bh)
	th.set_stylebox("pressed", "Button", bp)
	th.set_stylebox("focus", "Button", bf)
	th.set_stylebox("disabled", "Button", bd)
	th.set_font("font", "Button", fb)
	th.set_color("font_color", "Button", Color(0.88, 0.93, 1.0))
	th.set_color("font_hover_color", "Button", Color(1, 1, 1))
	th.set_color("font_pressed_color", "Button", Color(0.05, 0.04, 0.0))
	th.set_color("font_focus_color", "Button", Color.WHITE)
	th.set_color("font_disabled_color", "Button", Color(0.4, 0.43, 0.5))
	th.set_color("font_color", "Label", Color(0.9, 0.93, 1.0))
	th.set_color("default_color", "RichTextLabel", Color(0.9, 0.93, 1.0))
	th.set_font("normal_font", "RichTextLabel", fr)
	th.set_font("bold_font", "RichTextLabel", fb)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.76, 0.29, 0.55)
	th.set_stylebox("grabber", "VScrollBar", sb)
	th.set_stylebox("grabber_highlight", "VScrollBar", sb)
	th.set_stylebox("grabber_pressed", "VScrollBar", sb)
	var sbs := StyleBoxFlat.new()
	sbs.bg_color = Color(0.1, 0.12, 0.18, 0.8)
	sbs.content_margin_left = 4
	sbs.content_margin_right = 4
	th.set_stylebox("scroll", "VScrollBar", sbs)

# ------------------------------------------------------------------ small builders
func btn(t:String, cb:Callable, enabled:bool = true, primary:bool = false) -> Button:
	var b := Button.new()
	b.text = t
	if font_b.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x > 510:
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size.x = 310
	b.disabled = not enabled
	var _cb1 = func():
		Sfx.play("ui")
		cb.call()
	b.pressed.connect(_cb1)
	if primary:
		var s := StyleBoxFlat.new()
		s.bg_color = Color(0.12, 0.20, 0.28, 1)
		s.border_color = GOLD
		s.border_width_left = 3
		s.set_corner_radius_all(3)
		s.content_margin_left = 12
		s.content_margin_right = 12
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		b.add_theme_stylebox_override("normal", s)
		b.add_theme_color_override("font_color", GOLD)
	return b

func lbl(t:String, sz:int = 18, c:Color = Color(0.92, 0.94, 1.0), wrap_text:bool = true) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", px(sz))
	l.add_theme_color_override("font_color", c)
	if wrap_text:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(200, 0)
	return l

func rtl(t:String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = t
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r

func sec(t:String) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var l = lbl("◆ " + t.to_upper(), 15, GOLD, false)
	l.add_theme_font_override("font", font_t)
	v.add_child(l)
	var line := ColorRect.new()
	line.color = Color(1.0, 0.76, 0.29, 0.35)
	line.custom_minimum_size = Vector2(0, 1)
	v.add_child(line)
	content.add_child(v)

func note(t:String) -> void:
	content.add_child(lbl(t, 16, DIM))

## A card: title + right text, description, and a row of buttons
func card(title:String, right:String, desc:String, buttons:Array, parent:Control = null) -> PanelContainer:
	var pc := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.048, 0.091, 0.142, 0.98)
	st.border_color = Color(1.0, 0.76, 0.29, 0.75)
	st.border_width_left = 3
	st.border_width_bottom = 1
	st.set_content_margin_all(12)
	pc.add_theme_stylebox_override("panel", st)
	var v := VBoxContainer.new()
	pc.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	var tl = rtl("[b]%s[/b]" % title)
	h.add_child(tl)
	if right != "":
		var rl = lbl(right, 17, GOLD, font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x > 340)
		rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.add_child(rl)
	if desc != "":
		v.add_child(rtl("[color=#b8c0cc]%s[/color]" % desc))
	if buttons.size() > 0:
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		for b in buttons:
			row.add_child(b)
		v.add_child(row)
	(parent if parent else content).add_child(pc)
	return pc

# ------------------------------------------------------------------ overlay system
func open(k:String, title:String, b:Callable, tabs:Array = []) -> void:
	if Net.joining and k != "coop":
		Net.leave()
	# menus need a free mouse pointer
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var fresh := not ov.visible or k != kind or k == "maps"
	if fresh:
		focus_idx = 0
		_nav_dir = Vector2.ZERO
		wait_for_center = main.pad.on and Vector2(main.pad.lx, main.pad.ly).length() > 0.5
		scroll.scroll_vertical = 0
		get_viewport().gui_release_focus()
	kind = k
	builder = b
	title_l.text = title.to_upper()
	title_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for c in tabs_box.get_children():
		tabs_box.remove_child(c)
		c.queue_free()
	for t in tabs:
		tabs_box.add_child(t)
	ov.visible = true
	# small menus get a compact window, everything else the full one
	var hw = 300 if k in ["pause", "dead"] else 490
	var hh = 268 if k in ["pause", "dead"] else 340
	place(panel, Control.PRESET_CENTER, -hw, -hh, hw, hh)
	place(deco, Control.PRESET_CENTER, -hw, -hh, hw, hh)
	deco.queue_redraw()
	var clb = panel.find_child("CloseBtn", true, false)
	if clb:
		clb.visible = not (k in ["title", "dead"])
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	render()

func render() -> void:
	var f = get_viewport().gui_get_focus_owner()
	var buttons = all_buttons()
	# Preserve the row and action even when a trade enables extra buttons.
	var path: Array = []
	if f != null and buttons.has(f):
		focus_idx = buttons.find(f)
		if content.is_ancestor_of(f):
			var node: Node = f
			while node != content:
				path.push_front(node.get_index())
				node = node.get_parent()
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()
	if builder.is_valid():
		builder.call()
	if not path.is_empty():
		var restored: Node = content
		for index in path:
			if index >= restored.get_child_count():
				break
			restored = restored.get_child(index)
		var updated := all_buttons()
		if updated.has(restored):
			focus_idx = updated.find(restored)
	call_deferred("_focus")

func all_buttons() -> Array:
	var out := []
	_collect(content, out)
	_collect(tabs_box, out)
	return out

func _collect(n:Node, out:Array) -> void:
	for c in n.get_children():
		if c is Button and c.is_visible_in_tree() and not c.is_queued_for_deletion() and not c.disabled:
			out.append(c)
		_collect(c, out)

func _focus() -> void:
	if browsing_stars():
		get_viewport().gui_release_focus()
		return
	if not ov.visible:
		return
	var b = all_buttons()
	if b.is_empty():
		var cb: Button = panel.find_child("CloseBtn", true, false)
		if cb and cb.is_visible_in_tree():
			cb.grab_focus()
		return
	focus_idx = clampi(focus_idx, 0, b.size() - 1)
	b[focus_idx].grab_focus()
	reveal_focus.call_deferred(b[focus_idx])

func _focus_changed(button:Control) -> void:
	if ov.visible and button is Button and scroll.is_ancestor_of(button):
		manual_scroll = false
		focus_idx = maxi(0, all_buttons().find(button))
		reveal_focus.call_deferred(button)

func reveal_focus(button) -> void:
	if not is_instance_valid(button) or not button.has_focus() or not scroll.is_ancestor_of(button):
		return
	var item: Control = button
	var p = button.get_parent()
	while p != content and p != null:
		if p is ScrollContainer:
			p.ensure_control_visible(button)
			item = p
		if p is PanelContainer and p.size.y < scroll.size.y - 8:
			item = p
		p = p.get_parent()
	scroll.ensure_control_visible(item)
	if focus_idx == 0 and item.global_position.y - content.global_position.y < scroll.size.y - item.size.y:
		scroll.scroll_vertical = 0

func close_all() -> void:
	if Net.joining:
		Net.leave()
	# swallow the button that closed the menu so it doesn't also dodge/jump/fire
	main.block_t = 0.3
	ov.visible = false
	kind = ""
	builder = Callable()
	for c in content.get_children():
		c.queue_free()
	if after_close.is_valid():
		var cb = after_close
		after_close = Callable()
		cb.call()

func back() -> void:
	if kind == "title" or kind == "dead":
		return
	if kind == "guide":
		show_title()
		return
	if kind == "settings" or kind == "coop":
		if main.mode == "title":
			show_title()
		else:
			open_pause()
		return
	if ov.visible:
		close_all()
	elif main.mode != "title":
		open_pause()

func capturing() -> bool:
	return ov.visible or cs_box.visible

func paused() -> bool:
	return (ov.visible and kind != "") or cs_box.visible

## Controller menu navigation: D-pad / left stick move between buttons, A presses.
# Navigate by visual rows in content coordinates. The header never scrolls.
var star_cursor := false

func browsing_stars() -> bool:
	return kind == "maps" and map_tab == "galaxy" and star_cursor

func pick_star(id:int) -> void:
	gal_sel = id
	star_cursor = true
	scroll.scroll_vertical = 0
	get_viewport().gui_release_focus()
	render()

func pad_nav(dir:Vector2) -> void:
	if browsing_stars():
		var size2 := Vector2(550,460)
		var at := gal_px(Game.gal[gal_sel], size2)
		var closest := INF
		var selected: int = gal_sel
		for sy in Game.gal:
			var delta := gal_px(sy, size2) - at
			var along := delta.dot(dir)
			if along <= 0.01:
				continue
			var cost := delta.length_squared() / along + absf(delta.cross(dir))
			if cost < closest:
				closest = cost
				selected = sy.i
		if selected != gal_sel:
			pick_star(selected)
		return
	var bs := all_buttons()
	if bs.is_empty():
		scroll.scroll_vertical += int(dir.y * 100)
		return
	var cur = get_viewport().gui_get_focus_owner()
	if not bs.has(cur):
		_focus()
		return
	var origin: Vector2 = cur.get_global_rect().get_center()
	var best = null
	var score := INF
	for button in bs:
		if button == cur:
			continue
		var d: Vector2 = button.get_global_rect().get_center() - origin
		var header := tabs_box.is_ancestor_of(button)
		var in_header := tabs_box.is_ancestor_of(cur)
		if header != in_header:
			if dir.x != 0 or header != (dir.y < 0):
				continue
			d.y = -100000.0 if header else 100000.0 + button.global_position.y - content.global_position.y
		if dir.x != 0 and absf(d.y) > 12:
			continue
		if dir.y != 0 and absf(d.y) <= 12:
			continue
		var along := d.dot(dir)
		if along <= 1:
			continue
		var cost := along * 64 + absf(d.dot(dir.orthogonal()))
		if cost < score:
			score = cost
			best = button
	if best != null:
		best.grab_focus()
		focus_idx = bs.find(best)
		reveal_focus(best)
		Sfx.play("tick", 0.3)
	elif dir.y != 0:
		scroll.scroll_vertical += int(dir.y * 110)

var nav_hint: Label
var _nav_t := 0.0
var _nav_dir := Vector2.ZERO
var _scroll_pos := 0.0
var manual_scroll := false
var wait_for_center := false

func _process(dt:float) -> void:
	hyper_box.visible = hyper_k > 0.01
	if hyper_box.visible:
		hyper_box.queue_redraw()
	toasts.visible = not cs_box.visible and wheel_kind==""
	if cs_box.visible:
		cs_t += dt
		if cs_kind=="talk" and cs_port and cs_port.has_meta("npc"):
			var speaker: Node3D = cs_port.get_meta("npc")
			var pose := Anim.base()
			var t := Time.get_ticks_msec()*0.001
			Anim.locomotion(pose,0,0,0,t)
			var gesture := smoothstep(0.1,0.6,cs_t)*(1.0-smoothstep(1.1,2.0,cs_t))
			pose.nx = sin(cs_t*5.4)*0.07+0.09*gesture
			pose.ny = -0.17+sin(t*1.7)*0.08
			pose.ty = -0.12*gesture
			pose.sR -= 0.62*gesture
			pose.eR -= 0.93*gesture
			pose.zR += 0.27*gesture
			Anim.apply(speaker,pose,dt,12.0)
		if crawl_t >= 0.0:
			crawl_t += dt
			if crawl_t > 46.0:
				cs_next()
		cs_box.queue_redraw()
	if not ov.visible:
		return
	nav_hint.visible = main.use_pad
	if main.use_pad:
		var ps := pad_style() == "ps"
		var action := "Cross  Select" if ps else "A  Select"
		if kind not in ["title", "dead"]:
			action += "   Circle  Back" if ps else "   B  Back"
		var pages := "L1/R1" if ps else "LB/RB"
		nav_hint.text = "D-pad  Move   " + action
		if kind == "maps":
			nav_hint.text += "   " + pages + "  Maps"
		elif scroll.get_v_scroll_bar().max_value > scroll.size.y + 1:
			nav_hint.text += "   RS  Scroll   " + pages + "  Page"
	if not main.pad.on:
		return
	if absf(main.pad.ry) > 0.22:
		manual_scroll = true
		_scroll_pos += main.pad.ry * dt * 760
		var active_scroll = scroll
		if kind == "maps" and map_tab in ["city","galaxy"]:
			var inner = content.find_children("*","ScrollContainer",true,false)
			if not inner.is_empty(): active_scroll = inner[0]
		active_scroll.scroll_vertical += int(_scroll_pos)
		_scroll_pos -= int(_scroll_pos)
	_nav_t -= dt
	var v := Vector2(main.pad.lx, main.pad.ly)
	if wait_for_center:
		wait_for_center = v.length() > 0.38
		return
	var dir := Vector2.ZERO
	if v.length() > (0.38 if _nav_dir != Vector2.ZERO else 0.58):
		dir = Vector2(signf(v.x), 0) if absf(v.x) > absf(v.y) else Vector2(0, signf(v.y))
	if dir != Vector2.ZERO and (dir != _nav_dir or _nav_t <= 0.0):
		_nav_t = 0.34 if dir != _nav_dir else 0.115
		pad_nav(dir)
	_nav_dir = dir

func _input(e:InputEvent) -> void:
	if cs_box.visible:
		var adv: bool = (e is InputEventKey and e.pressed and not e.echo) or (e is InputEventMouseButton and e.pressed) or (e is InputEventJoypadButton and e.pressed)
		if adv:
			if crawl_t >= 0.0 or cs_t > 0.35:
				cs_next()
			get_viewport().set_input_as_handled()
		return
	if not ov.visible:
		return
	if e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		manual_scroll = true
	if e is InputEventJoypadMotion or e is InputEventJoypadButton:
		# Consume built-in GUI actions so one stick movement cannot move focus twice.
		get_viewport().set_input_as_handled()
		if e is InputEventJoypadButton or absf(e.axis_value) > 0.4:
			main.use_pad = true
	if e is InputEventJoypadButton and e.pressed:
		var dirs = {JOY_BUTTON_DPAD_UP: Vector2.UP, JOY_BUTTON_DPAD_DOWN: Vector2.DOWN, JOY_BUTTON_DPAD_LEFT: Vector2.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2.RIGHT}
		if dirs.has(e.button_index):
			pad_nav(dirs[e.button_index])
			get_viewport().set_input_as_handled()
			return
		if e.button_index == JOY_BUTTON_B and kind == "maps" and map_tab == "galaxy" and not star_cursor:
			pick_star(gal_sel)
			return
		if e.button_index == JOY_BUTTON_A:
			if browsing_stars():
				for action_btn in all_buttons():
					if content.is_ancestor_of(action_btn):
						star_cursor = false
						action_btn.grab_focus()
						return
				toast("Current system" if gal_sel == int(Game.s.sys) else "No available jump. Check fuel and range.", "w")
				return
			var fo = get_viewport().gui_get_focus_owner()
			if fo is Button and fo.is_visible_in_tree() and panel.is_ancestor_of(fo) and not fo.disabled:
				if manual_scroll and scroll.is_ancestor_of(fo) and not scroll.get_global_rect().has_point(fo.get_global_rect().get_center()):
					manual_scroll = false
					reveal_focus(fo)
				else:
					fo.pressed.emit()
			else:
				_focus()
			get_viewport().set_input_as_handled()
			return
		if e.button_index == JOY_BUTTON_B or e.button_index == JOY_BUTTON_START:
			back()
			get_viewport().set_input_as_handled()
		elif kind == "maps" and (e.button_index == JOY_BUTTON_LEFT_SHOULDER or e.button_index == JOY_BUTTON_RIGHT_SHOULDER):
			var order = ["city", "system", "galaxy"] if main.on_planet() else ["system", "galaxy"]
			var i = order.find(map_tab)
			open_maps(order[(i + (1 if e.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1) + order.size()) % order.size()])
			get_viewport().set_input_as_handled()
		elif e.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
			var step := -1 if e.button_index == JOY_BUTTON_LEFT_SHOULDER else 1
			scroll.scroll_vertical += int(step * scroll.size.y * 0.84)
			var bs := all_buttons()
			if step < 0:
				bs.reverse()
			for button in bs:
				if scroll.is_ancestor_of(button) and scroll.get_global_rect().has_point(button.get_global_rect().get_center()):
					button.grab_focus()
					focus_idx = all_buttons().find(button)
					break
	if e is InputEventJoypadMotion and kind == "maps" and map_tab == "galaxy":
		if e.axis in [JOY_AXIS_TRIGGER_LEFT,JOY_AXIS_TRIGGER_RIGHT]:
			if e.axis_value > 0.6 and not trigger_latch.get(e.axis,false):
				trigger_latch[e.axis] = true
				cycle_gal(1 if e.axis == JOY_AXIS_TRIGGER_RIGHT else -1)
			elif e.axis_value < 0.3:
				trigger_latch[e.axis] = false
var trigger_latch := {}

# ------------------------------------------------------------------ HUD
func on_mode(m:String) -> void:
	var play = m in ["space", "surf", "pad", "foot", "car", "land", "lift"]
	hud.visible = play
	if m != "surf":
		clouds(0.0)
	refresh()

func refresh() -> void:
	stat_t = 0.0

func tick(dt:float) -> void:
	stat_t -= dt
	if stat_t <= 0.0 and Game.s.has("credits") and main.mode != "title":
		stat_t = 0.25
		update_stat()
		update_objs()
	prompt_show = prompt_t
	prompt_small_show = prompt_small
	prompt_small = false
	prompt_box.queue_redraw()
	prompt_t = ""
	hitflash.color.a = maxf(0.0, hitflash.color.a - dt * 2.0)
	flashr.color.a = maxf(0.0, flashr.color.a - dt * 0.8)
	if shake_t > 0.0:
		shake_t -= dt
	marks.queue_redraw()
	radar.visible = Game.cfg.get("radar", true) and hud.visible
	if radar.visible:
		radar.queue_redraw()
	if preview_hero and preview_vp and ov.visible and kind == "tailor":
		preview_hero.rotation.y += dt * 0.8
		var ip = Anim.base()
		Anim.locomotion(ip, 0.0, 0.0, 0.0, Time.get_ticks_msec() * 0.001)
		Anim.apply(preview_hero, ip, dt, 8.0)

func update_stat() -> void:
	statbox.queue_redraw()
	objbox.position = Vector2(14, 14 + stat_h + 10)

const AMBER := Color(1.0, 0.76, 0.29)
const CYAN := Color(0.43, 0.82, 1.0)

func seg_bar(c:Control, p:Vector2, w:float, k:float, col:Color, n:int = 24) -> void:
	var sw = w / n
	for i in n:
		var on = float(i) / n < clampf(k, 0.0, 1.0)
		c.draw_rect(Rect2(p + Vector2(i * sw, 0), Vector2(sw - 2, 9)), col if on else Color(0.16, 0.19, 0.25, 0.9))

func draw_stat(c:Control) -> void:
	if not Game.s.has("credits"):
		return
	var s: Dictionary = Game.s
	var st: Dictionary = Game.stats()
	var m: String = main.mode
	var w = c.size.x
	var h = stat_h
	var poly := PackedVector2Array([Vector2(0, 0), Vector2(w - 22, 0), Vector2(w, 22), Vector2(w, h), Vector2(16, h), Vector2(0, h - 16), Vector2(0, 0)])
	c.draw_colored_polygon(poly, Color(0.02, 0.035, 0.065, 0.86))
	c.draw_polyline(poly, Color(1.0, 0.76, 0.29, 0.7), 1.5)
	c.draw_rect(Rect2(0, 0, 90, 3), AMBER)
	c.draw_rect(Rect2(94, 0, 18, 3), CYAN)
	var y := 30.0
	draw_text(c, Vector2(14, y), D.cr(s.credits), AMBER, 24, false, font_b)
	var status: String = {"pad":"LANDED","foot":"ON FOOT","car":"SKIMMER","space":"SPACE","land":"APPROACH","lift":"LIFTOFF","surf":"FLIGHT"}.get(m,"")
	if status != "" and font_b.get_string_size(D.cr(s.credits), HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x < w - 164:
		c.draw_rect(Rect2(w - 137, 11, 111, 23), Color(0.05, 0.19, 0.24))
		draw_text(c, Vector2(w - 81, 28), status, CYAN, 12, true, font_b)
	var where_s: String = (main.cur_st.name if main.cur_st != null else Game.gal[int(s.sys)].name + " system").to_upper()
	# its own line under the credits, shortened with "…" if it would run past the frame
	var maxw: float = w - 52.0
	if font.get_string_size(where_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x > maxw:
		while where_s.length() > 3 and font.get_string_size(where_s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x > maxw:
			where_s = where_s.substr(0, where_s.length() - 1)
		where_s += "…"
	y += 20
	draw_text(c, Vector2(14, y), "◆ " + where_s, Color(0.6, 0.68, 0.8), 12)
	y += 22
	# karma meter: centre notch, fills toward the light (cyan) or the dark (red)
	draw_text(c, Vector2(14, y), "KARMA", Color(0.6, 0.68, 0.8), 12)
	var kx := 104.0
	var kw = w - 118.0
	c.draw_rect(Rect2(kx, y - 9, kw, 8), Color(0.14, 0.17, 0.23))
	var kv = clampf(float(s.karma) / 100.0, -1.0, 1.0)
	var mid = kx + kw / 2.0
	if kv >= 0.0:
		c.draw_rect(Rect2(mid, y - 9, kw / 2.0 * kv, 8), CYAN)
	else:
		c.draw_rect(Rect2(mid + kw / 2.0 * kv, y - 9, -kw / 2.0 * kv, 8), Color(1.0, 0.3, 0.35))
	c.draw_rect(Rect2(mid - 1, y - 12, 2, 14), Color(1, 1, 1, 0.8))
	y += 16
	var kl: String = "%+d  %s" % [int(s.karma), Game.karma_label().to_upper()]
	draw_text(c, Vector2(kx, y), kl, CYAN if s.karma > 9 else (Color(1.0, 0.4, 0.45) if s.karma < -9 else Color(0.8, 0.84, 0.9)), 13)
	y += 20
	if m in ["space", "surf", "land", "lift", "pad"]:
		draw_text(c, Vector2(14, y), "HULL", Color(0.6, 0.68, 0.8), 12)
		seg_bar(c, Vector2(kx, y - 9), kw - 56, float(s.hull) / maxf(1.0, float(st.hull)), Color(1.0, 0.62, 0.25))
		draw_text(c, Vector2(w - 50, y), "%d" % int(s.hull), Color(0.9, 0.93, 1.0), 13)
		y += 18
		if m == "space":
			draw_text(c, Vector2(14, y), "SHIELD", Color(0.6, 0.68, 0.8), 12)
			seg_bar(c, Vector2(kx, y - 9), kw - 56, main.space.shield / maxf(1.0, float(st.shield)), CYAN)
			draw_text(c, Vector2(w - 50, y), "%d" % int(main.space.shield), Color(0.9, 0.93, 1.0), 13)
			y += 18
		var info: String = "FUEL %d/%d   CARGO %d/%d" % [int(s.fuel), int(st.fuel), Game.cargo_used(), int(st.cargo)]
		if m == "space":
			info += "   MSL %d   FLR %d" % [int(s.mis), int(s.flr)]
		draw_text(c, Vector2(14, y + 2), info, Color(0.75, 0.8, 0.9), 13)
		y += 20
		if m == "space":
			var spd: String = "SPEED %d M/S%s" % [int(main.space.speed * 4.0), "   ▲ BOOST" if main.space.boost_k > 0.2 else ("   AUTOPILOT" if main.space.auto else "")]
			draw_text(c, Vector2(14, y + 2), spd, AMBER if main.space.boost_k > 0.2 else Color(0.75, 0.8, 0.9), 13)
			y += 20
	else:
		draw_text(c, Vector2(14, y), "HEALTH", Color(0.6, 0.68, 0.8), 12)
		seg_bar(c, Vector2(kx, y - 9), kw - 56, float(s.hp) / 100.0, Color(0.45, 1.0, 0.55))
		draw_text(c, Vector2(w - 50, y), "%d" % int(s.hp), Color(0.9, 0.93, 1.0), 13)
		y += 20
		if m == "car":
			var cs: float = absf(main.surf.car_spd) * 3.6
			draw_text(c, Vector2(14, y + 2), "SKIMMER %d KM/H%s" % [int(cs), "   ▲ BOOST" if main.surf.car_boost > 0.2 else ""], AMBER if main.surf.car_boost > 0.2 else Color(0.75, 0.8, 0.9), 13)
			y += 20
		var owned_p = Game.powers_owned()
		if not owned_p.is_empty():
			draw_text(c, Vector2(14, y), "FOCUS", Color(0.6, 0.68, 0.8), 12)
			seg_bar(c, Vector2(kx, y - 9), kw - 56, float(s.get("focus", 100.0)) / 100.0, Color(0.7, 0.55, 1.0))
			y += 20
		if s.get("boots", false):
			draw_text(c, Vector2(14, y), "BOOTS", Color(0.6, 0.68, 0.8), 12)
			seg_bar(c, Vector2(kx, y - 9), kw - 56, float(s.get("boots_fuel", 1.0)), Color(1.0, 0.65, 0.3))
			y += 20
		var eq: String = s.get("eq", "none")
		var wl: String = "WEAPON " + ("HOLSTERED" if eq == "none" else D.WEAP[eq].n.to_upper())
		draw_text(c, Vector2(14, y + 2), wl, Color(0.75, 0.8, 0.9), 13)
		y += 20
		if not owned_p.is_empty():
			var ps: String = s.get("pow_sel", owned_p[0])
			if not owned_p.has(ps):
				ps = owned_p[0]
			draw_text(c, Vector2(14, y + 2), "POWER " + D.POWERS[ps].n.to_upper(), Color(0.75, 0.8, 0.9), 13)
		y += 20
	var wn = Game.wanted_here()
	if wn > 0:
		draw_text(c, Vector2(14, y + 2), "WANTED " + "★".repeat(wn) + "  · GUARDS HOSTILE", Color(1.0, 0.35, 0.4), 13, false, font_b)
		y += 20
	var nh = y + 8.0
	if absf(nh - stat_h) > 1.0:
		stat_h = nh
		c.size = Vector2(w, nh)

var obj_sig := ""
func update_objs() -> void:
	var L: Array = Game.objectives()
	var rows := []
	for o in L:
		var q = o.get("q", null)
		var head := ""
		if q != null:
			head = ("☀ GOOD +%d" % int(q.karma)) if q.good else ("☾ BAD %d" % int(q.karma))
			if q.reward > 0:
				head += "  ·  " + D.cr(q.reward)
		rows.append([o, "%s\n%s\n%s" % [str(o.t).to_upper(), Game.where(o), head + ("   " if head != "" else "") + "GO ▸"]])
	var sig := ""
	for rw in rows:
		sig += rw[1]
	if sig == obj_sig:
		return
	obj_sig = sig
	for c in objbox.get_children():
		c.queue_free()
	for rw in rows:
		var b := Button.new()
		b.text = rw[1]
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", px(14))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.02, 0.035, 0.065, 0.85)
		sb.border_color = AMBER
		sb.border_width_left = 3
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		var sh: StyleBoxFlat = sb.duplicate()
		sh.bg_color = Color(0.08, 0.12, 0.2, 0.95)
		sh.border_color = CYAN
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sh)
		b.add_theme_stylebox_override("pressed", sh)
		b.add_theme_color_override("font_color", Color(0.9, 0.93, 1.0))
		var oc: Dictionary = rw[0]
		var cb = func(): go_to(oc)
		b.pressed.connect(cb)
		objbox.add_child(b)

func prompt(t:String, small:bool = false) -> void:
	prompt_t = t
	prompt_small = small

func toast(t:String, k:String = "n") -> void:
	t = ctl(t)
	for message in toasts.get_children():
		if message.get_child(0).text == t:
			return
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.02, 0.035, 0.065, 0.9)
	st.border_color = {"g": CYAN, "b": BAD, "w": GOLD}.get(k, DIM)
	st.border_width_left = 4
	st.border_width_bottom = 1
	st.skew = Vector2(0.12, 0)
	st.content_margin_left = 18
	st.content_margin_right = 14
	st.content_margin_top = 7
	st.content_margin_bottom = 7
	p.add_theme_stylebox_override("panel", st)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l = lbl(t, 17)
	l.custom_minimum_size = Vector2(620, 0)
	p.add_child(l)
	toasts.add_child(p)
	while toasts.get_child_count() > 3:
		toasts.get_child(0).queue_free()
		toasts.remove_child(toasts.get_child(0))
	p.modulate.a = 0
	var tw = p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.12)
	tw.tween_interval(4.2)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)

func flash_hit() -> void:
	hitflash.color.a = 0.28

func flash(c:Color, a:float = 1.0) -> void:
	flashr.color = Color(c.r, c.g, c.b, minf(1.0, a))

func clouds(k:float) -> void:
	cloud.color.a = clampf(k, 0.0, 1.0) * 0.9

func shake(t:float) -> void:
	shake_t = t

# ------------------------------------------------------------------ on-screen markers
func draw_marks_all(c:Control) -> void:
	draw_marks(c)
	if main.coop != null:
		main.coop.draw(c, self)

func draw_marks(c:Control) -> void:
	if main.mode == "space" and main.space.warp_t > 0:
		return
	var m: String = main.mode
	var cam: Camera3D = main.cam
	var vs = c.size
	var ctr = vs / 2.0
	if m == "space":
		var spc = main.space
		# planets
		for k in spc.planets.size():
			var p: Dictionary = spc.planets[k]
			var d: float = spc.pos.distance_to(p.pos) - p.R
			if cam.is_position_behind(p.pos) and d >= p.R * 2.6:
				continue
			if p.d.st.size() > 0 and d < p.R * 2.6:
				var aim: String = spc.approach_city(p)
				for id in p.d.st:
					var beacon: Vector3 = spc.beacon_pos(p,id)
					var far_side: bool = (spc.pos-p.pos).dot(spc.city_axis(id)) < p.R*0.96
					var tint := GOLD if aim == id else Color("8cefff")
					var label: String = Game.st[id].name
					if far_side and id != aim:
						label += " · far side"
						tint = DIM
					edge_or_mark(c,beacon,tint,("▼ " if id == aim else "◇ ")+label+" · "+D.fd(spc.pos.distance_to(beacon)*4))
				continue
			if cam.is_position_behind(p.pos): continue
			var sp2 = cam.unproject_position(p.pos)
			var col = GOLD if k == spc.nav else Color(0.6, 0.8, 1.0)
			var sub: String = "%d settlement%s" % [p.d.st.size(), "" if p.d.st.size() == 1 else "s"] if p.d.st.size() > 0 else D.PT[p.d.type].n
			draw_text(c, sp2 + Vector2(0, -12), "%s · %s" % [p.d.name, D.fd(d * 4.0)], col, 15, true)
			draw_text(c, sp2 + Vector2(0, 6), sub, DIM, 13, true)
		if spc.station != null and not cam.is_position_behind(spc.station.pos):
			var ss = cam.unproject_position(spc.station.pos)
			if spc.pos.distance_to(spc.station.pos)<1400:
				edge_or_mark(c,spc.station.pos+Vector3(0,0,115),CYAN,"BAY 01")
				ss.y -= 62
			var scol = GOLD if spc.nav == -2 else Color(0.45, 0.95, 1.0)
			draw_text(c, ss + Vector2(0, -12), "%s · %s" % [spc.station.se.name, D.fd(spc.pos.distance_to(spc.station.pos) * 4.0)], scol, 15, true)
			draw_text(c, ss + Vector2(0, 6), "space station", DIM, 13, true)
		# objective markers (gold diamond) for jobs in this system
		for o in Game.objectives():
			if int(o.sys) == spc.sys_i and o.st != "":
				var pl: Dictionary = spc.planets[int(Game.st[o.st].pl)]
				edge_or_mark(c, pl.pos, GOLD, "◆ " + o.t)
		if spc.ev != null and not spc.ev.done:
			edge_or_mark(c, spc.ev.pos, GOLD, "◆ %s · %s" % [spc.ev.title, D.fd(spc.pos.distance_to(spc.ev.pos) * 4.0)])
		# ships
		for e in spc.enemies:
			var col2 = BAD if e.hostile else (GOLD if e.quest else Color(0.75, 0.8, 0.88))
			if cam.is_position_behind(e.pos) or not Rect2(Vector2.ZERO, vs).has_point(cam.unproject_position(e.pos)):
				if e.hostile or e.quest:
					edge_arrow(c, e.pos, col2)
				continue
			var p2 = cam.unproject_position(e.pos)
			var sz := 16.0
			if e == spc.target:
				sz = 22.0
			bracket(c, p2, sz, col2)
			if e == spc.target or spc.pos.distance_to(e.pos) < 1500.0:
				draw_text(c, p2 + Vector2(0, sz + 14), "%s · %s" % [e.name, D.fd(spc.pos.distance_to(e.pos) * 4.0)], col2, 13, true)
				var hpk: float = e.hp / e.max
				c.draw_rect(Rect2(p2 + Vector2(-20, sz + 20), Vector2(40, 4)), Color(0.2, 0.2, 0.2))
				c.draw_rect(Rect2(p2 + Vector2(-20, sz + 20), Vector2(40 * hpk, 4)), col2)
			if e == spc.target:
				c.draw_arc(p2, 30, -PI / 2, -PI / 2 + TAU * spc.lock_k, 32, GOLD if spc.lock_k >= 1.0 else Color(1, 1, 1, 0.6), 3)
				if spc.lock_k >= 1.0:
					draw_text(c, p2 + Vector2(0, -36), ctl("LOCKED · R / LB"), GOLD, 13, true)
				var lead: Vector3 = e.pos + e.vel * (spc.pos.distance_to(e.pos) / 1600.0)
				if not cam.is_position_behind(lead):
					c.draw_circle(cam.unproject_position(lead), 4, Color(1, 1, 1, 0.7))
		for ms in spc.missiles:
			if ms.owner == "e" and ms.get("at_me", true) and ms.decoy == null:
				edge_or_mark(c, ms.pos, Color(1, 0.2, 0.2), "MISSILE")
		# crosshair
		var rc := Color(1.0, 0.76, 0.29, 0.85)
		for a in [0.0, PI / 2, PI, PI * 1.5]:
			var d = Vector2.from_angle(a)
			c.draw_line(ctr + d * 10, ctr + d * 22, rc, 2)
		c.draw_arc(ctr, 30, -0.5, 0.5, 8, rc, 1.5)
		c.draw_arc(ctr, 30, PI - 0.5, PI + 0.5, 8, rc, 1.5)
		c.draw_circle(ctr, 1.8, rc)
		# throttle bar
		var tb = Rect2(Vector2(vs.x / 2 - 110, vs.y - 60), Vector2(220, 10))
		c.draw_rect(tb, Color(0.1, 0.12, 0.18, 0.8))
		c.draw_rect(Rect2(tb.position, Vector2(220 * spc.thr, 10)), GOLD)
		draw_text(c, tb.position + Vector2(110, -6), "THROTTLE  W/S · RT/LT", DIM, 12, true)
		var _ln2 = func(x): return x.owner == "e" and x.get("at_me", true) and x.decoy == null
		if spc.missiles.any(_ln2):
			draw_text(c, Vector2(ctr.x, vs.y * 0.28), ctl("⚠ MISSILE LOCK · POP FLARES (Q / RB)"), BAD, 22, true)
	elif m in ["foot", "car", "surf"]:
		var sf = main.surf
		if m == "surf" and sf.sp.y > 230:
			var target_city := Vector3(0,30,sf.half)
			edge_or_mark(c,target_city,GOLD,sf.se.name+" · "+D.fd(sf.sp.distance_to(target_city)))
		var wp = sf.quest_waypoint()
		if wp != null:
			edge_or_mark(c, wp.p + Vector3(0, 2, 0), GOLD, "◆ %s · %s" % [wp.t, D.fd(sf.me_pos().distance_to(wp.p))])
		if wp == null and sf.waypoint == null and m in ["foot","car"] and sf.se.kind=="capital" and sf.se.hub in D.FAC:
			for door in sf.doors:
				if door.kind!="hub": continue
				var dst: float = sf.me_pos().distance_to(door.front)
				if dst > 32 and sf.me_pos().z>door.front.z:
					edge_or_mark(c,door.front+Vector3.UP*9,D.col(D.FAC[sf.se.hub].col),door.name+" · "+D.fd(dst))
				elif sf.me_pos().distance_to(door.pos)>5 and sf.me_pos().z<=door.front.z:
					edge_or_mark(c,door.pos+Vector3.UP*2.7,GOLD,"Altar")
		if sf.waypoint != null:
			edge_or_mark(c, sf.waypoint + Vector3(0, 2, 0), Color(1, 1, 1), "◇ Marker · " + D.fd(sf.me_pos().distance_to(sf.waypoint)))
		if m == "foot":
			c.draw_circle(ctr, 2.5, Color(1, 1, 1, 0.7))
			if sf.power_cd > 0.0 and Game.s.get("fac", "") != "":
				draw_text(c, Vector2(ctr.x, vs.y - 70), "Power ready in %ds" % int(ceil(sf.power_cd)), DIM, 14, true)
	if shake_t > 0.0:
		pass

## Snap text sizes to whole multiples of the 8 px pixel font so every letter stays crisp.
static func px(sz:int) -> int:
	if sz < 20:
		return 16
	if sz < 30:
		return 24
	return 32

func fit_line(ff:Font, t:String, sz:int, limit:float) -> String:
	if ff.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x <= limit:
		return t
	var lo := 0
	var hi := t.length()
	while lo < hi:
		var mid := ceili((lo + hi) * 0.5)
		if ff.get_string_size(t.left(mid) + "...", HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x <= limit:
			lo = mid
		else:
			hi = mid - 1
	return t.left(lo) + "..." if lo > 0 else ""

func draw_text(c:Control, p:Vector2, t:String, col:Color, sz:int = 15, center:bool = false, f:Font = null) -> void:
	sz = px(sz)
	var ff: Font = f if f != null else font
	var w = ff.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var limit := c.size.x - 12.0
	if limit <= 0 or c.size.y < 1:
		return
	if w > limit:
		t = fit_line(ff, t, sz, limit)
		w = ff.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var pos = p - Vector2(w / 2.0 if center else 0.0, 0)
	pos.x = clampf(pos.x, 6, c.size.x - w - 6)
	pos.y = clampf(pos.y, ff.get_ascent(sz) + 3, c.size.y - ff.get_descent(sz) - 3)
	c.draw_string_outline(ff, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 6, Color(0, 0, 0, 0.85))
	c.draw_string(ff, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)

func bracket(c:Control, p:Vector2, s:float, col:Color) -> void:
	var l = s * 0.45
	for dx in [-1, 1]:
		for dy in [-1, 1]:
			var q = p + Vector2(dx * s, dy * s)
			c.draw_line(q, q - Vector2(dx * l, 0), col, 2)
			c.draw_line(q, q - Vector2(0, dy * l), col, 2)

func edge_or_mark(c:Control, wp:Vector3, col:Color, t:String) -> void:
	var cam: Camera3D = main.cam
	var vs = c.size
	if not cam.is_position_behind(wp):
		var p = cam.unproject_position(wp)
		if Rect2(Vector2(20, 20), vs - Vector2(40, 40)).has_point(p):
			var pts = PackedVector2Array([p + Vector2(0, -9), p + Vector2(9, 0), p + Vector2(0, 9), p + Vector2(-9, 0)])
			c.draw_colored_polygon(pts, col)
			draw_text(c, p + Vector2(0, -16), t, col, 14, true)
			return
	edge_arrow(c, wp, col, t)

func edge_arrow(c:Control, wp:Vector3, col:Color, t:String = "") -> void:
	var cam: Camera3D = main.cam
	var vs = c.size
	var ctr = vs / 2.0
	var local = cam.global_transform.affine_inverse() * wp
	var d := Vector2(local.x, -local.y)
	if d.length() < 0.001:
		d = Vector2(0, 1)
	d = d.normalized()
	var e = ctr + d * (minf(vs.x, vs.y) / 2.0 - 40.0)
	var a = d.angle()
	var pts = PackedVector2Array([e + Vector2.from_angle(a) * 14, e + Vector2.from_angle(a + 2.5) * 10, e + Vector2.from_angle(a - 2.5) * 10])
	c.draw_colored_polygon(pts, col)
	if t != "":
		draw_text(c, e - d * 26 + Vector2(0, 5), t, col, 13, true)

# ------------------------------------------------------------------ radar
func draw_radar(c:Control) -> void:
	var m: String = main.mode
	if not (m in ["space", "foot", "car", "pad", "surf"]):
		return
	var W = c.size.x
	var C := Vector2(W / 2, W / 2)
	var R = W / 2 - 8
	c.draw_circle(C, R + 4, Color(0.02, 0.04, 0.08, 0.8))
	c.draw_arc(C, R + 4, 0, TAU, 48, Color(1, 0.76, 0.29, 0.75), 2)
	for k in 12:
		var tick = Vector2.from_angle(k * TAU / 12.0)
		c.draw_line(C + tick * (R + 4), C + tick * (R - 2 if k % 3 else R - 8), Color(1, 0.76, 0.29, 0.7), 1.5)
	for k in 10:
		var a2: float = main.game_t * 2.2 - k * 0.06
		c.draw_line(C, C + Vector2.from_angle(a2) * R, Color(0.43, 0.82, 1.0, 0.22 - k * 0.02), 2)
	c.draw_arc(C, R * 0.33, 0, TAU, 32, Color(1, 1, 1, 0.08), 1)
	c.draw_arc(C, R * 0.66, 0, TAU, 32, Color(1, 1, 1, 0.08), 1)
	c.draw_line(C - Vector2(R, 0), C + Vector2(R, 0), Color(1, 1, 1, 0.07))
	c.draw_line(C - Vector2(0, R), C + Vector2(0, R), Color(1, 1, 1, 0.07))
	var unit := ""
	if m == "space":
		var spc = main.space
		var rng := 5000.0
		unit = "20 km"
		var f: Vector3 = spc.bas.z
		var rt: Vector3 = -spc.bas.x
		var up: Vector3 = spc.bas.y
		var prj = func(p:Vector3) -> Vector3:
			var d: Vector3 = p - spc.pos
			return Vector3(d.dot(rt) / rng * R, -d.dot(f) / rng * R, d.dot(up))
		for k in spc.planets.size():
			var q: Vector3 = prj.call(spc.planets[k].pos)
			rmark(c, C, R, Vector2(q.x, q.y), GOLD if k == spc.nav else Color(0.3, 0.65, 1.0), clampf(spc.planets[k].R / rng * R, 4, 10), "o", true)
		for k2 in spc.crates:
			var q2: Vector3 = prj.call(k2.pos)
			rmark(c, C, R, Vector2(q2.x, q2.y), Color(0.55, 0.85, 0.3), 2.5, "s", false)
		if spc.ev != null and not spc.ev.done:
			var q3: Vector3 = prj.call(spc.ev.pos)
			rmark(c, C, R, Vector2(q3.x, q3.y), GOLD, 6, "d", true)
		for e in spc.enemies:
			var q4: Vector3 = prj.call(e.pos)
			var col = BAD if e.hostile else (GOLD if e.quest else Color(0.7, 0.75, 0.82))
			rmark(c, C, R, Vector2(q4.x, q4.y), col, 4, "o" if q4.z < -60 else "c", e.hostile)
		if main.coop != null:
			for id in main.coop.av:
				var sh = main.coop.av[id].ship
				if sh != null and is_instance_valid(sh) and sh.visible:
					var qc: Vector3 = prj.call(sh.position)
					rmark(c, C, R, Vector2(qc.x, qc.y), Color(0.45, 1.0, 0.65), 5, "d", true)
		for ms in spc.missiles:
			if ms.owner == "e" and ms.get("at_me", true) and ms.decoy == null and int(main.game_t * 8) % 2 == 0:
				var q5: Vector3 = prj.call(ms.pos)
				rmark(c, C, R, Vector2(q5.x, q5.y), Color(1, 0.15, 0.15), 3, "s", true)
	else:
		var sf = main.surf
		var me: Vector3 = sf.me_pos()
		var f0: float
		var f1: float
		if m == "foot":
			f0 = -sin(sf.cam_yaw)
			f1 = -cos(sf.cam_yaw)
		elif m == "car":
			f0 = sin(sf.car_yaw)
			f1 = cos(sf.car_yaw)
		else:
			f0 = sf.sbas.z.x
			f1 = sf.sbas.z.z
			var fl = Vector2(f0, f1).normalized()
			f0 = fl.x
			f1 = fl.y
		var rng = 900.0 if m == "surf" else 110.0
		unit = "900 m" if m == "surf" else "110 m"
		var r0 = -f1
		var r1 = f0
		var prj2 = func(px:float, pz:float) -> Vector2:
			var dx = px - me.x
			var dz = pz - me.z
			return Vector2(-(dx * r0 + dz * r1) / rng * R, -(dx * f0 + dz * f1) / rng * R)
		for mk in sf.city_marks():
			var q6: Vector2 = prj2.call(mk.x, mk.z)
			if mk.k == "door":
				rmark(c, C, R, q6, D.col(mk.c), 7, "c", false, mk.l)
			elif mk.k == "giver" and m != "surf":
				rmark(c, C, R, q6, GOLD if mk.good else BAD, 6, "c", false, "!")
			elif mk.k == "pad":
				rmark(c, C, R, q6, Color(1, 0.76, 0.23), 4, "s", m == "surf" and not mk.occ)
		if m != "surf":
			for n in sf.npcs:
				if n.dead or not (n.hostile or n.kind == "guard"):
					continue
				rmark(c, C, R, prj2.call(n.pos.x, n.pos.z), BAD if n.hostile else Color(0.45, 0.65, 1.0), 3.5, "c", false)
			if m == "foot" and sf.car != null and is_instance_valid(sf.car):
				rmark(c, C, R, prj2.call(sf.car_p.x, sf.car_p.z), Color(0.45, 0.95, 1.0), 5, "c", false, "c")
			rmark(c, C, R, prj2.call(sf.sp.x, sf.sp.z), Color(1, 0.76, 0.23), 6, "d", true)
		if main.coop != null:
			for id in main.coop.av:
				var a: Dictionary = main.coop.av[id]
				for key in ["hero", "car", "sship"]:
					var n2 = a[key]
					if n2 != null and is_instance_valid(n2) and n2.visible:
						rmark(c, C, R, prj2.call(n2.global_position.x, n2.global_position.z), Color(0.45, 1.0, 0.65), 5, "d", true)
						break
		if sf.waypoint != null:
			rmark(c, C, R, prj2.call(sf.waypoint.x, sf.waypoint.z), Color(1, 1, 1), 6, "d", true)
		if m == "surf" and sf.sp.y > 230:
			var target_city := Vector3(0,30,sf.half)
			edge_or_mark(c,target_city,GOLD,sf.se.name+" · "+D.fd(sf.sp.distance_to(target_city)))
		var wp = sf.quest_waypoint()
		if wp != null:
			rmark(c, C, R, prj2.call(wp.p.x, wp.p.z), GOLD, 7, "d", true)
	var tri = PackedVector2Array([C + Vector2(0, -8), C + Vector2(6, 6), C + Vector2(0, 2), C + Vector2(-6, 6)])
	c.draw_colored_polygon(tri, Color(1, 1, 1))
	draw_text(c, Vector2(C.x, W - 2), unit, Color(1, 1, 1, 0.5), 12, true)

func rmark(c:Control, C:Vector2, R:float, p:Vector2, col:Color, sz:float, shape:String, edge:bool, txt:String = "") -> void:
	var d = p.length()
	if d > R:
		if not edge:
			return
		p = p / d * R
	var X = C + p
	match shape:
		"o": c.draw_arc(X, sz, 0, TAU, 16, col, 2)
		"s": c.draw_rect(Rect2(X - Vector2(sz, sz), Vector2(sz * 2, sz * 2)), col)
		"d": c.draw_colored_polygon(PackedVector2Array([X + Vector2(0, -sz), X + Vector2(sz, 0), X + Vector2(0, sz), X + Vector2(-sz, 0)]), col)
		_: c.draw_circle(X, sz, col)
	if txt != "":
		draw_text(c, X + Vector2(0, 5), txt, Color(0.05, 0.05, 0.05), 11, true)

# ------------------------------------------------------------------ navigation
func go_to(o:Dictionary) -> void:
	var sys = int(o.sys)
	if sys != int(Game.s.sys):
		gal_sel = sys
		open_maps("galaxy")
		return
	if o.st == "":
		toast("Your target is somewhere in this system. Fly around: the radar will show it.", "g")
		return
	var se2: Dictionary = Game.st[o.st]
	if main.mode == "space":
		main.space.set_nav(int(se2.pl))
		return
	if main.cur_st != null and main.cur_st.id == se2.id:
		toast("It's marked with a gold diamond on your screen and radar.", "g")
		return
	toast("%s is on %s. Take off to reach it." % [se2.name, Game.planet_of(se2).name], "w")

# ------------------------------------------------------------------ title / death / pause / settings / help
func title_banner(c:Control) -> void:
	var w := int(c.size.x)
	c.draw_rect(Rect2(0, 0, w, 126), Color("0b1b30"))
	for i in 62:
		var x := (i * 337 + 11) % maxi(1, w)
		var y := (i * 157 + i * i) % 113
		c.draw_rect(Rect2(x, y, 2 + i % 3, 2 + i % 3), Color("7996b5"))
	# Pixel sunset over a stepped silhouette.
	for row in 19:
		var half_width := floori(sqrt(100 - (row - 9) * (row - 9))) * 6
		c.draw_rect(Rect2(w - 141 - half_width, row * 6 + 5, half_width * 2, 5), GOLD.lerp(Color("f0655c"), row / 18.0))
	for i in 24:
		var h := 10 + (i * 17 + i * i) % 52
		c.draw_rect(Rect2(w - 288 + i * 12, 126 - h, 12, h), Color("11162b"))
		for j in range(8, h - 3, 9):
			c.draw_rect(Rect2(w - 285 + i * 12, 126 - j, 4, 3), Color("3b8fbb"))
	c.draw_rect(Rect2(0, 123, w, 3), CYAN)
	c.draw_string(font_b, Vector2(22, 82), "BLOCKSTAR TRADER", HORIZONTAL_ALIGNMENT_LEFT, -1, 48, GOLD)

func show_title() -> void:
	var b = func():
		var banner := DrawBox.new()
		banner.custom_minimum_size = Vector2(0, 126)
		banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		banner.fn = title_banner
		content.add_child(banner)
		content.add_child(lbl("Pick up a contract. Cross the stars. Make a name for yourself.", 18, CYAN))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 10)
		if Game.has_save():
			var _ln3 = func(): main.start_game(true)
			row.add_child(btn("Continue", _ln3, true, true))
		var _ln4 = func():
			close_all()
			var go = func(): main.start_game(false)
			intro_crawl(go)
		row.add_child(btn("New game", _ln4, true, not Game.has_save()))
		row.add_child(btn("Co-op", open_coop))
		row.add_child(btn("Settings", open_settings))
		var _ln5 = func(): Sfx.quit_game()
		row.add_child(btn("Quit", _ln5))
		content.add_child(row)
		sec("Getting started")
		note("Walk to the market for cargo, or use the pad terminal to refuel and upgrade your ship.")
		note("Trade between worlds. Ice settlements need food and desert towns pay well for water.")
		note("Open the map to plot a route. Press H or D-pad up for controls wherever you are.")
		var guide = func():
			open("guide", "Pilot guide", func():
				note("Approach a glowing landing pad and follow the boarding prompt. Your skimmer parks beside the ship.")
				note("Look for job givers with signs. Your choices change your karma and which factions will welcome you.")
				note("Select a job below your status to plot a route. A gold diamond in space marks a random encounter.")
				note("Check a shop display to compare prices or preview outfits. Settings includes difficulty, sensitivity, sound and retro filters.")
				content.add_child(btn("Back", show_title)))
		content.add_child(btn("Pilot guide", guide))
	open("title", "", b)
	ov.get_child(0).color = Color(0, 0.01, 0.03, 0.35)

## Co-op: host a game from this computer, or join a friend's by their address.
func coop_field(t:String, val:String, hint:String) -> LineEdit:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := lbl(t, 17, DIM, false)
	l.custom_minimum_size = Vector2(150, 0)
	h.add_child(l)
	var e := LineEdit.new()
	e.text = val
	e.placeholder_text = hint
	e.custom_minimum_size = Vector2(320, 38)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_size_override("font_size", px(18))
	h.add_child(e)
	content.add_child(h)
	return e

func open_coop() -> void:
	var in_title: bool = main.mode == "title"
	var b = func():
		if Net.active:
			content.add_child(lbl("You're in a co-op game%s." % (" (hosting)" if Net.is_host else ""), 20, GOLD))
			if Net.is_host:
				var code: String = Net.room_code()
				if code == "":
					note("Couldn't find this computer's address. Is Tailscale running?")
				else:
					content.add_child(lbl("Room code:  %s" % code, 30, CYAN))
					if not Net.is_tailscale_code(code):
						note("That code only works on the same Wi-Fi. Turn on Tailscale and reopen this to get an internet code.")
					var _cp = func():
						DisplayServer.clipboard_set(code)
						toast("Room code copied.", "g")
					content.add_child(btn("Copy code", _cp))
			for id in Net.peers:
				note("%s · %s" % [Net.pname(id), main.coop.where(id)])
			if Net.peers.is_empty():
				note("Nobody else is here yet. Your friend types your Tailscale address and presses Join.")
			var _lv = func():
				Net.leave()
				toast("You left co-op. You can keep playing.", "w")
				close_all()
			content.add_child(btn("Leave co-op", _lv, true, true))
			return
		if Net.joining:
			content.add_child(lbl("Connecting...", 20, GOLD))
			var _cx = func():
				Net.leave()
				open_coop()
			content.add_child(btn("Cancel", _cx, true, true))
			return
		note("Play together for free. One of you hosts and gets a room code; the others type it in to join.")
		note("To play over the internet, both computers need Tailscale (free) running and signed in to the same Tailscale account or tailnet. On the same Wi-Fi you don't need it.")
		var nm := coop_field("Your name", str(Game.cfg.get("coop_name", Net.default_name())), "Pilot name")
		var ip := coop_field("Room code", str(Game.cfg.get("coop_ip", "")), "e.g. KQ7XB")
		var keep = func():
			Game.cfg.coop_name = nm.text.strip_edges()
			Game.cfg.coop_ip = ip.text.strip_edges()
			Game.save_settings()
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 10)
		var _host = func():
			keep.call()
			var err: String = Net.host(nm.text)
			if err != "":
				toast(err, "b")
				return
			if in_title:
				close_all()
				main.start_game(Game.has_save())
			else:
				close_all()
			var rc: String = Net.room_code()
			toast("Hosting co-op. Room code: %s (also under the radar and in Menu → Co-op)." % rc if rc != "" else "Hosting co-op, but couldn't find this computer's address. Is Tailscale running?", "g")
		var _join = func():
			keep.call()
			var err: String = Net.join(ip.text, nm.text)
			if err != "":
				toast(err, "b")
				return
			open_coop()
		row.add_child(btn("Host game" if in_title else "Host this game", _host, true, true))
		if in_title:
			row.add_child(btn("Join game", _join, true))
		content.add_child(row)
		if in_title:
			note("Hosting continues your saved game (or starts a new one). Joining puts you in the host's galaxy with a separate co-op pilot, so your own save is untouched.")
		else:
			note("To join someone else's game, quit to the title screen and use Co-op there.")
		var _back = func():
			if in_title:
				show_title()
			else:
				open_pause()
		var brow := HBoxContainer.new()
		brow.add_child(btn("Back", _back))
		content.add_child(brow)
	open("coop", "Co-op", b)

func hide_title() -> void:
	ov.get_child(0).color = Color(0, 0.01, 0.03, 0.72)
	close_all()

func show_dead(reason:String) -> void:
	var b = func():
		content.add_child(lbl(reason, 26, BAD))
		content.add_child(lbl("You'll wake up at the last place you docked. It will cost 10% of your credits, and you'll lose your cargo.", 18, DIM))
		var _ln1 = func(): main.respawn()
		content.add_child(btn("Respawn", _ln1, true, true))
	open("dead", "Knocked out", b)

func hide_dead() -> void:
	close_all()

func open_pause() -> void:
	if main.mode == "title":
		return
	var b = func():
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 8)
		v.add_child(btn("Resume", close_all, true, true))
		var _cb2 = func():
			Game.save()
			toast("Game saved.", "g")
		v.add_child(btn("Save game", _cb2))
		v.add_child(btn("Settings", open_settings))
		v.add_child(btn("Co-op (playing with friends)", open_coop))
		var _cb3 = func():
			close_all()
			toggle_help()
		v.add_child(btn("Controls (help)", _cb3))
		if Game.s.quest != null and main.surf.se != null:
			var _cb4 = func():
				main.surf.drop_quest()
				close_all()
			v.add_child(btn("Drop current job", _cb4))
		elif Game.s.quest != null:
			var _cb5 = func():
				Game.s.quest = null
				Game.save()
				toast("Job dropped.", "w")
				close_all()
			v.add_child(btn("Drop current job", _cb5))
		var _cb6 = func():
			Game.save()
			Sfx.quit_game()
		v.add_child(btn("Save and quit to desktop", _cb6))
		v.add_child(btn("Cheats (playtest)", open_cheats))
		v.add_child(btn("Restart game...", confirm_restart))
		content.add_child(v)
		note("The game also saves itself every 45 seconds and whenever you land.")
	open("pause", "Paused", b)

# ------------------------------------------------------------------ weapon / power wheels
func wheel_open(kind:String) -> void:
	wheel_items.clear()
	if kind == "weapon":
		for k in D.WEAP_ORDER:
			if k == "none" or Game.s.weap.get(k, false):
				wheel_items.append({"id": k, "n": "Holster" if k == "none" else D.WEAP[k].n, "col": D.WEAP_COL[k], "ok": true})
			elif k == "grenade" and int(Game.s.get("gren", 0)) > 0:
				wheel_items.append({"id": "grenade", "n": "Grenade x%d" % int(Game.s.gren), "col": D.WEAP_COL.grenade, "ok": true})
	else:
		var owned = Game.powers_owned()
		for k in D.POWERS:
			if owned.has(k):
				var pw: Dictionary = D.POWERS[k]
				wheel_items.append({"id": k, "n": pw.n, "col": pw.col, "ok": float(Game.s.get("focus", 100.0)) >= float(pw.cost) or Game.cheat("power"), "cost": int(pw.cost)})
	if wheel_items.is_empty():
		toast("No powers yet. Join a faction, or find a hermit sage in a village." if kind == "power" else "No weapons.", "w")
		return
	wheel_kind = kind
	wheel_sel = -1
	wheel_vec = Vector2.ZERO
	wheel_box.visible = true
	Engine.time_scale = 0.3
	Sfx.play("open", 0.5)

func wheel_close() -> String:
	Engine.time_scale = 1.0
	wheel_box.visible = false
	var k = wheel_kind
	wheel_kind = ""
	if wheel_sel < 0 or wheel_sel >= wheel_items.size():
		return ""
	return wheel_items[wheel_sel].id

func wheel_update(mouse_d:Vector2) -> void:
	if wheel_kind == "":
		return
	wheel_vec = (wheel_vec + mouse_d * 0.8).limit_length(140.0)
	if main.pad.on and Vector2(main.pad.rx, main.pad.ry).length() > 0.4:
		wheel_vec = Vector2(main.pad.rx, main.pad.ry) * 140.0
	if wheel_vec.length() > 40.0:
		var n = wheel_items.size()
		var a = fposmod(wheel_vec.angle() + PI / 2 + PI / n, TAU)
		var i = int(a / TAU * n) % n
		if i != wheel_sel:
			wheel_sel = i
			Sfx.play("tick", 0.3)
	wheel_box.queue_redraw()

func draw_wheel(c:Control) -> void:
	var C = c.size / 2.0
	var n = wheel_items.size()
	var R := 248.0 if n>=7 else 215.0
	c.draw_circle(C, R + 30, Color(0.02, 0.03, 0.06, 0.75))
	c.draw_arc(C, R + 30, 0, TAU, 48, Color(1, 0.76, 0.29, 0.8), 2.0)
	for i in n:
		var it: Dictionary = wheel_items[i]
		var a = -PI / 2 + i * TAU / n
		var p = C + Vector2.from_angle(a) * R * 0.72
		var sel = i == wheel_sel
		var col: Color = D.col(it.col).lightened(0.16)
		if not it.ok:
			col = col.darkened(0.6)
		var box := Rect2(p - Vector2(64, 30), Vector2(128, 60))
		c.draw_rect(box, Color(0.08, 0.12, 0.2, 0.95) if sel else Color(0.04, 0.05, 0.09, 0.9))
		c.draw_rect(box, col if sel else Color(col, 0.5), false, 3.0 if sel else 1.5)
		var words = wrap_text(String(it.n).to_upper(), 118)
		if words.size() > 2:
			words = [words[0], " ".join(words.slice(1))]
		for k in words.size():
			words[k] = fit_line(font, words[k], 16, 118)
			var tw = font.get_string_size(words[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			c.draw_string(font, Vector2(p.x - tw / 2.0, p.y - 6 + k * 18 - (words.size() - 1) * 9), words[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
		if it.has("cost"):
			var ct = "%d" % int(it.cost)
			c.draw_string(font, Vector2(p.x + 56 - font.get_string_size(ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x, p.y + 26), ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.6, 0.8, 1.0))
	var title = "POWERS · FOCUS %d" % int(Game.s.get("focus", 0)) if wheel_kind == "power" else "WEAPONS"
	var tw2 = font_b.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	c.draw_string(font_b, C + Vector2(-tw2 / 2.0, 6), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, GOLD)
	if wheel_vec.length() > 10:
		c.draw_line(C, C + wheel_vec.normalized() * 60.0, GOLD, 3.0)

# ------------------------------------------------------------------ hyperspace + cutscenes
func draw_hyper(c:Control) -> void:
	var sz = c.size
	var C = sz / 2.0
	var k = hyper_k
	# Leave a clear aperture for the live 3D ship and its engines.
	var aperture: float = sz.y * 0.235
	if main.mode == "space":
		C = main.cam.unproject_position(main.space.ship.global_position)
	for sector in 48:
		var a0 := Vector2.from_angle(TAU*sector/48.0)
		var a1 := Vector2.from_angle(TAU*(sector+1)/48.0)
		c.draw_colored_polygon(PackedVector2Array([C+a0*aperture,C+a1*aperture,C+a1*sz.length()*2,C+a0*sz.length()*2]),Color(0.02,0.04,0.12,k*0.72))
	var t = main.game_t
	var rr := RandomNumberGenerator.new()
	rr.seed = 9
	for i in 220:
		var a = rr.randf() * TAU
		var spd = rr.randf_range(0.5, 1.6)
		var ph = fposmod(rr.randf() + t * spd * 0.9, 1.0)
		var r0 = aperture + pow(ph, 2.2) * sz.length() * 0.6
		var r1 = r0 + 30.0 + ph * 260.0 * k
		var d = Vector2.from_angle(a + sin(t * 0.7) * 0.05)
		var col = Color(0.55, 0.85, 1.0, k * ph) if i % 5 else Color(1.0, 1.0, 1.0, k * ph)
		c.draw_line(C + d * r0, C + d * r1, col, 2.0 + ph * 3.0)
	for i in 9:
		var phase := fposmod(i / 9.0 + t * 0.48, 1.0)
		var radius: float = aperture + phase * phase * sz.length() * 0.55
		var rot: float = t * 0.32 + phase * 0.46
		for j in 6:
			var start := rot + j * TAU / 6.0
			c.draw_arc(C, radius, start, start + 0.83, 4, Color(0.31, 0.74, 1, k * sin(phase * PI) * 0.48), 1.4 + phase * 3.0)
	# the tunnel throat
	for i in 6:
		var rad = aperture + i * 26.0 + sin(t * 4.0 + i) * 6.0
		c.draw_arc(C, rad, 0, TAU, 24, Color(0.5, 0.8, 1.0, k * (0.5 - i * 0.07)), 3.0)

## Story crawl at the start of a new game. Any key skips.
const CRAWL = ["BLOCKSTAR TRADER", "", "The Core worlds are quiet. Too quiet,", "say the traders who remember the war.", "",
	"Two orders still walk the star lanes.", "The Order of the Lumen keeps the light:", "healers, wardens, protectors of the small.", "",
	"The Umbral Covenant keeps nothing but power,", "and power is all they promise", "to anyone ruthless enough to take it.", "",
	"Between them drift the rest of us:", "pilots, smugglers, dreamers,", "and one battered little ship", "with your name on the registry.", "",
	"You have three thousand credits,", "a blaster, and a whole galaxy", "that hasn't decided what it thinks of you.", "", "Yet."]

func intro_crawl(done:Callable) -> void:
	cs_lines = []
	cs_kind = "crawl"
	crawl_t = 0.0
	cs_t = 0.0
	cs_done = done
	cs_box.visible = true
	Sfx.music("title")

func draw_cutscene(c:Control) -> void:
	var sz = c.size
	if cs_kind == "crawl":
		c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0))
		var rr := RandomNumberGenerator.new()
		rr.seed = 3
		for i in 160:
			c.draw_rect(Rect2(Vector2(rr.randf() * sz.x, rr.randf() * sz.y), Vector2(2, 2)), Color(1, 1, 1, rr.randf_range(0.3, 1.0)))
		var y0 = sz.y + 40.0 - crawl_t * 38.0
		for i in CRAWL.size():
			var y = y0 + i * 42.0
			if y < -40 or y > sz.y + 40:
				continue
			# fake perspective: lines shrink and fade as they recede up the screen
			var depth = clampf(1.0 - y / sz.y, 0.0, 1.0)
			var scl = lerpf(1.0, 0.35, depth)
			var fs = 32 if (i == 0) else 24
			var col := Color(1.0, 0.82, 0.3, clampf(1.6 - depth * 1.6, 0.0, 1.0))
			var tw = font_b.get_string_size(CRAWL[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			c.draw_set_transform(Vector2(sz.x / 2.0, y), 0.0, Vector2(scl, scl))
			c.draw_string(font_b, Vector2(-tw / 2.0, 0), CRAWL[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_hint_line(c, "Any key / A: Skip", Vector2(sz.x - 220, sz.y - 30), false, Color(1, 1, 1, 0.5))
		return
	# dialogue scene: letterbox, portrait window, typed text
	var bar = sz.y * 0.12
	c.draw_rect(Rect2(0, 0, sz.x, bar), Color(0, 0, 0))
	c.draw_rect(Rect2(0, sz.y - bar, sz.x, bar), Color(0, 0, 0))
	c.draw_rect(Rect2(0, bar, sz.x, sz.y - bar * 2), Color(0, 0, 0, 0.55))
	if cs_i >= cs_lines.size():
		return
	var ln: Dictionary = cs_lines[cs_i]
	var pr := Rect2(sz.x * 0.08, sz.y * 0.22, sz.y * 0.5, sz.y * 0.56)
	if cs_port != null:
		c.draw_texture_rect(cs_port.get_texture(), pr, false)
	c.draw_rect(pr, D.col(ln.get("col", 0xffc24a)), false, 3.0)
	var tx = pr.end.x + 40.0
	c.draw_string(font_b, Vector2(tx, pr.position.y + 30), str(ln.who).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, D.col(ln.get("col", 0xffc24a)))
	var shown = String(ln.text).substr(0, int(cs_t * 45.0))
	var lines = wrap_text(shown, int(sz.x - tx - 60))
	for i in lines.size():
		c.draw_string(font, Vector2(tx, pr.position.y + 80 + i * 26), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.92, 0.94, 1.0))
	draw_hint_line(c, "E / A: Continue", Vector2(sz.x - 240, sz.y - bar / 2.0), false, GOLD)

func wrap_text(t:String, cols:int) -> Array:
	var out := []
	var cur := ""
	for w in t.split(" "):
		if font.get_string_size(cur + " " + w, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x > cols and cur != "":
			out.append(cur)
			cur = w
		else:
			cur = w if cur == "" else cur + " " + w
	if cur != "":
		out.append(cur)
	return out

## Play a dialogue scene: lines = [{who, text, col}], with a 3D portrait of a robed speaker.
func cutscene(lines:Array, fac:String, done:Callable = Callable()) -> void:
	cs_lines = lines
	cs_i = 0
	cs_t = 0.0
	crawl_t = -1.0
	cs_kind = "talk"
	cs_done = done
	if cs_port == null:
		cs_port = SubViewport.new()
		cs_port.size = Vector2i(320, 360)
		cs_port.own_world_3d = true
		cs_port.transparent_bg = false
		add_child(cs_port)
	for ch in cs_port.get_children():
		ch.queue_free()
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.5, 2.1)
	cam.fov = 40
	cs_port.add_child(cam)
	cam.look_at(Vector3(0, 1.35, 0))
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = D.col(D.FAC[fac].col).darkened(0.82) if fac != "" else Color(0.05, 0.06, 0.1)
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 0.7
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment = e
	cs_port.add_child(env)
	var lt := DirectionalLight3D.new()
	lt.rotation_degrees = Vector3(-30, 30, 0)
	cs_port.add_child(lt)
	var sp: Dictionary = D.SPECIES[0] if fac != "umbral" else D.SPECIES[2]
	var npc_n = Vox.npc(sp, sp.col[1], D.FAC[fac].robe if fac != "" else 0x8a6a4a, 0x2b2f3a, fac != "")
	npc_n.rotation.y = 0.25
	cs_port.add_child(npc_n)
	hud.hide()
	cs_port.set_meta("npc", npc_n)
	if fac != "":
		var tint: int = D.FAC[fac].col
		for side in [-1,1]:
			for i in 4:
				var block := MeshInstance3D.new()
				var shard := BoxMesh.new()
				shard.size = Vector3(0.08,1.9-i*0.32,0.12)
				block.mesh = shard
				block.material_override = Vox.glow(tint,1.0)
				block.position = Vector3(side*(0.55+i*0.15),1.15,-0.94)
				cs_port.add_child(block)
		var rim := OmniLight3D.new()
		rim.position = Vector3(-1,2,0.6)
		rim.light_color = D.col(tint)
		rim.light_energy = 2.2
		cs_port.add_child(rim)
	cs_box.visible = true
	Sfx.talk("human" if fac != "umbral" else "tusk", 0.8)

func cs_next() -> void:
	if crawl_t >= 0.0:
		crawl_t = -1.0
		cs_box.visible = false
		if cs_done.is_valid():
			var cb = cs_done
			cs_done = Callable()
			cb.call()
		return
	cs_i += 1
	cs_t = 0.0
	if cs_i >= cs_lines.size():
		cs_box.visible = false
		on_mode(main.mode)
		main.block_t = 0.3
		if cs_done.is_valid():
			var cb2 = cs_done
			cs_done = Callable()
			cb2.call()
	else:
		Sfx.talk("human", 0.7)

func cutscene_rank(fac:String, rank:int) -> void:
	var f: Dictionary = D.FAC[fac]
	var unlocked := []
	for k in D.POWERS:
		if (D.POWERS[k].fac == fac or D.POWERS[k].fac == "any") and int(D.POWERS[k].r) == rank:
			unlocked.append(D.POWERS[k].n)
	var lead = "Grand Luminary Aveline" if fac == "lumen" else "Eclipse-Lord Vharruk"
	var lines = [{"who": lead, "col": f.col, "text": "You have served the %s well. From this day you are %s." % [f.n, f.ranks[rank]]}]
	if not unlocked.is_empty():
		lines.append({"who": lead, "col": f.col, "text": ("Then learn this: %s. " % ", ".join(unlocked)) + ("Use it to shield the weak." if fac == "lumen" else "Use it to make them kneel.")})
	cutscene(lines, fac)

func cutscene_join(fac:String) -> void:
	var f: Dictionary = D.FAC[fac]
	var lead = "Grand Luminary Aveline" if fac == "lumen" else "Eclipse-Lord Vharruk"
	var lines := []
	if fac == "lumen":
		lines = [{"who": lead, "col": f.col, "text": "So. Another wanderer who keeps choosing kindness when cruelty would pay better. We noticed."},
			{"who": lead, "col": f.col, "text": "Take this blade. It is not a weapon so much as a promise: that you will stand between the small and the hungry."},
			{"who": lead, "col": f.col, "text": "Hold Q, or RB, to call on the light. It will answer more fully as you rise."}]
	else:
		lines = [{"who": lead, "col": f.col, "text": "You have a talent for leaving things worse than you found them. Good."},
			{"who": lead, "col": f.col, "text": "This blade drinks fear. Feed it. The Covenant rewards results, never excuses."},
			{"who": lead, "col": f.col, "text": "Hold Q, or RB, and let the dark answer. Fail us and it will answer for us."}]
	lines.append({"who":lead,"col":f.col,"text": "You begin with "+", ".join(Game.temple_powers(fac,0))+". Complete three duties per promotion. Each one sends you to a different star system, further out with every rank. Any "+D.FAC[fac].n+" hub hands out duties and takes your reports."})
	cutscene(lines, fac)

func cutscene_expelled(fac:String) -> void:
	var f: Dictionary = D.FAC[fac]
	var lead = "Grand Luminary Aveline" if fac == "lumen" else "Eclipse-Lord Vharruk"
	var t = "Your hands are no longer clean. The light will not follow you where you are going. Go." if fac == "lumen" else "Mercy. Charity. You've gone soft, and soft things break. You are no longer one of us."
	cutscene([{"who": lead, "col": f.col, "text": t}], fac)

func confirm_restart() -> void:
	var b = func():
		note("Start a brand-new galaxy? Your current save will be replaced.")
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		var _yes = func():
			close_all()
			main.restart_game()
		h.add_child(btn("Yes, restart", _yes, true, true))
		h.add_child(btn("Cancel", open_pause))
		content.add_child(h)
	open("pause", "Restart?", b)

## Playtest cheats. Toggles live in Game.s.cheats so they persist with the save.
func open_cheats() -> void:
	var b = func():
		var ch: Dictionary = Game.s.get("cheats", {})
		Game.s.cheats = ch
		sec("Toggles")
		var tg := GridContainer.new()
		tg.columns = 2
		tg.add_theme_constant_override("h_separation", 10)
		tg.add_theme_constant_override("v_separation", 8)
		for row in [["money", "Infinite credits"], ["god", "God mode"], ["jumps", "Free jumps (any range, no fuel)"], ["free", "Free shopping"], ["boots", "Endless rocket fuel"], ["power", "Endless focus"]]:
			var key: String = row[0]
			var on: bool = ch.get(key, false)
			var flip = func():
				ch[key] = not ch.get(key, false)
				render()
			tg.add_child(btn("%s: %s" % [row[1], "ON" if on else "OFF"], flip, true, on))
		content.add_child(tg)
		sec("Instant")
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 8)
		var acts = [
			["+100,000 cr", func(): Game.s.credits = int(Game.s.credits) + 100000],
			["Karma +25", func(): Game.karma(25, "cheat")],
			["Karma -25", func(): Game.karma(-25, "cheat")],
			["Karma to 0", func(): Game.s.karma = 0],
			["Repair + refuel", func(): Game.cheat_repair()],
			["Max upgrades", func(): Game.cheat_upgrades()],
			["All weapons + boots", func(): Game.cheat_gear()],
			["Clear bounties", func(): Game.cheat_clear_bounty()],
			["+10 missiles/flares", func(): Game.cheat_ammo()],
			["Join Lumen (max rank)", func(): Game.cheat_faction("lumen")],
			["Join Umbral (max rank)", func(): Game.cheat_faction("umbral")],
			["Leave faction", func(): Game.s.fac = ""],
			["Make it day", func(): Game.s.time = 120.0],
			["Make it night", func(): Game.s.time = 360.0],
			["Spawn pirates", func(): main.cheat_spawn()],
			["Get the Wayfarer (walkable ship)", func(): Game.cheat_ship("wayfarer")],
			["Spawn a freighter (space)", func(): main.space.cheat_freighter()],
			["Become faction leader", func(): cheat_lead()],
			["Win campaign stage", func(): cheat_campaign_step()],
			["Complete job objective", func(): cheat_job_done()],
		]
		for a in acts:
			var cb2: Callable = a[1]
			var doit = func():
				cb2.call()
				Game.changed.emit()
				toast("Cheat: " + a[0], "w")
				refresh()
			grid.add_child(btn(a[0], doit))
		content.add_child(grid)
		if main.mode == "space":
			# jump straight onto a landing pad anywhere in this system (playtesting)
			sec("Land at (this system)")
			var g3 := GridContainer.new()
			g3.columns = 3
			g3.add_theme_constant_override("h_separation", 10)
			g3.add_theme_constant_override("v_separation", 8)
			var sy: Dictionary = Game.gal[int(Game.s.sys)]
			for pk in sy.planets.size():
				for sid in sy.planets[pk].st:
					var st2: Dictionary = Game.st[sid]
					var land = func():
						close_all()
						main.enter_settlement(st2, "pad")
					g3.add_child(btn("%s (%s, %s)" % [st2.name, st2.kind, st2.pt], land))
			content.add_child(g3)
			# warp straight to a faction capital and ride up into its sanctuary
			sec("Faction sanctuaries")
			var g4 := GridContainer.new()
			g4.columns = 2
			g4.add_theme_constant_override("h_separation", 10)
			for fk in ["lumen", "umbral"]:
				var fid: String = fk
				var visit = func():
					close_all()
					for id in Game.st:
						var cap: Dictionary = Game.st[id]
						if cap.kind == "capital" and cap.get("hub", "") == fid:
							main.space.arrive(int(cap.sys))
							await main.enter_settlement(cap, "pad")
							main.surf.disembark()
							main.enter_sanctuary(cap, main.surf.mp)
							return
				g4.add_child(btn("Visit the %s sanctuary" % D.FAC[fid].n, visit))
			content.add_child(g4)
		if main.mode == "foot" and main.surf.se != null:
			sec("Teleport (on foot)")
			var g2 := GridContainer.new()
			g2.columns = 3
			g2.add_theme_constant_override("h_separation", 10)
			g2.add_theme_constant_override("v_separation", 8)
			for d in main.surf.doors:
				var dd: Dictionary = d
				var tp = func():
					close_all()
					main.surf.teleport(dd.get("front", dd.pos))
				g2.add_child(btn(str(d.name), tp))
			var tpp = func():
				close_all()
				main.surf.teleport(main.surf.pads[main.surf.home_i].pos + Vector3(0, 0, -16))
			g2.add_child(btn("Your ship", tpp))
			var lineup = func():
				close_all()
				main.surf.skim_lineup()
			g2.add_child(btn("Skimmer lineup", lineup))
			var lineup2 = func():
				close_all()
				main.surf.people_lineup()
			g2.add_child(btn("People lineup", lineup2))
			var tour = func():
				close_all()
				main.surf.shop_tour()
			g2.add_child(btn("Shop tour (next)", tour))
			var SS = load("res://scripts/shopstyle.gd")
			var restyle = func():
				close_all()
				var i: int = SS.ALL.find(SS.force)
				SS.force = "" if i == SS.ALL.size() - 1 else SS.ALL[i + 1]
				toast("Rebuilding town: " + ("every shop is " + SS.force if SS.force != "" else "normal shop styles"))
				main.surf.tour_i = -1
				await main.enter_settlement(main.cur_st, "pad")
				main.surf.disembark()
				main.surf.shop_tour()
			g2.add_child(btn("Force shop style (next)", restyle))
			content.add_child(g2)
	open("cheats", "Cheats", b)

func open_settings() -> void:
	var b = func():
		var c: Dictionary = Game.cfg
		if not Game.s.is_empty():
			sec("Difficulty (saved with this galaxy)")
			var row := HBoxContainer.new()
			for k in Game.DIFF:
				var kk: String = k
				var _cb7 = func():
					Game.s.diff = kk
					Game.save()
					render()
				var bb = btn(Game.DIFF[k].n + (" ✓" if Game.s.get("diff", "normal") == k else ""), _cb7)
				row.add_child(bb)
			content.add_child(row)
			note(Game.DIFF[Game.s.get("diff", "normal")].d)
		sec("Sound")
		var _ln2 = func(): c.mus = not c.mus
		set_row("Music", "On" if c.mus else "Off", _ln2)
		var _ln3 = func(): c.mv = minf(1.0, c.mv + 0.1)
		var _ln4 = func(): c.mv = maxf(0.0, c.mv - 0.1)
		set_row("Music volume", "%d%%" % int(c.mv * 100), _ln3, _ln4)
		var _ln5 = func(): c.sfx = not c.sfx
		set_row("Sound effects", "On" if c.sfx else "Off", _ln5)
		var _ln6 = func(): c.sv = minf(1.0, c.sv + 0.1)
		var _ln7 = func(): c.sv = maxf(0.0, c.sv - 0.1)
		set_row("Effects volume", "%d%%" % int(c.sv * 100), _ln6, _ln7)
		sec("Controls and screen")
		var _ln8 = func(): c.sens = minf(2.0, c.sens + 0.1)
		var _ln9 = func(): c.sens = maxf(0.3, c.sens - 0.1)
		set_row("Look sensitivity", "%d%%" % int(c.sens * 100), _ln8, _ln9)
		if not Game.s.is_empty():
			var _ln10 = func(): Game.s.inv = not Game.s.get("inv", false)
			set_row("Invert flight pitch", "On" if Game.s.get("inv", false) else "Off", _ln10)
		var _ln11 = func(): c.radar = not c.radar
		set_row("Radar", "On" if c.radar else "Off", _ln11)
		var _ln12 = func(): c.dn = not c.dn
		set_row("Day and night on planets", "On" if c.dn else "Off", _ln12)
		var _cb8 = func():
			c.gfx = "low" if c.gfx == "high" else "high"
			main.apply_gfx()
		set_row("Graphics", "High" if c.gfx == "high" else "Low", _cb8)
		var _cbr = func():
			c.retro = (int(c.get("retro", 1)) + 1) % main.RETRO_NAMES.size()
			main.apply_gfx()
		set_row("Retro filter", main.RETRO_NAMES[clampi(int(c.get("retro", 1)), 0, main.RETRO_NAMES.size() - 1)], _cbr)
		note("Low graphics turns off shadows and glow and renders at 75% resolution.")
		var _cb9 = func():
			if main.mode == "title":
				show_title()
			else:
				open_pause()
		content.add_child(btn("Back", _cb9))
	open("settings", "Settings", b)

func set_row(name_s:String, val:String, cb_plus:Callable, cb_minus:Callable = Callable()) -> void:
	var h := HBoxContainer.new()
	var l = lbl(name_s, 18, Color(0.92, 0.94, 1.0), false)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	if cb_minus.is_valid():
		var _cb10 = func():
			cb_minus.call()
			Game.save_settings()
			render()
		h.add_child(btn("-", _cb10))
	var v = lbl(val, 18, GOLD, false)
	v.custom_minimum_size = Vector2(70, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(v)
	var _cb11 = func():
		cb_plus.call()
		Game.save_settings()
		render()
	h.add_child(btn("+" if cb_minus.is_valid() else "Toggle", _cb11))
	content.add_child(h)

const HELP = {
	"space": [["Throttle", "W / S", "RT / LT"], ["Steer & pitch", "Mouse or arrows", "Left stick"], ["Roll", "A / D", "Right stick"], ["Fire cannons", "Left click / Space", "A"],
		["Lock-on missile", "R", "LB"], ["Flares (shake missiles)", "Q", "RB or D-pad ↓"], ["Cycle target", "T", "D-pad ← / →"], ["Boost", "Shift", "B (hold)"],
		["Autopilot to target", "F", "X"], ["Land / respond to a signal", "E", "Y"], ["Maps (system / galaxy)", "M, N", "Back"], ["Controls help", "H", "D-pad ↑"], ["Pause menu", "Esc", "Start"]],
	"surf": [["Throttle", "W / S", "RT / LT"], ["Steer & pitch", "Mouse or arrows", "Left stick"], ["Boost", "Shift", "B (hold)"], ["Land at a nearby pad", "E", "Y or A"],
		["Autopilot to a free pad", "F", "X"], ["Leave the planet", "Climb above the clouds", "Climb above the clouds"], ["City map", "M", "Back"], ["Controls help", "H", "D-pad ↑"]],
	"pad": [["Walk around", "E", "A"], ["Take off", "Space", "Y"], ["Ship terminal", "the button below", "Select it"], ["City map", "M", "Back"], ["Controls help", "H", "D-pad ↑"]],
	"foot": [["Move", "WASD", "Left stick"], ["Look", "Mouse (click to lock)", "Right stick"], ["Run", "Shift", "L3"], ["Jump", "Space", "A"],
		["Attack (guns lock on, blades combo)", "Left click / F", "RT"], ["Block & parry (beam blade)", "Right click / R", "LT"], ["Dodge (sidestep)", "C", "B"],
		["Switch weapon", "1 2 3 · 0 holster · Tab", "Y or D-pad ← / →"], ["Faction power", "Q", "RB"], ["Use / talk / ride / board", "E", "X"], ["City map", "M", "Back"], ["Controls help", "H", "D-pad ↑"]],
	"car": [["Drive", "W / S", "RT / LT"], ["Steer", "A / D", "Left stick"], ["Boost", "Shift", "A"], ["Hop off", "E", "X or Y"], ["City map", "M", "Back"]],
	"land": [["Skip the animation", "Enter", "A"]]}

var _ctl_re: RegEx

## "ps" for PlayStation pads, "xb" for everything else
func pad_style() -> String:
	var pads = Input.get_connected_joypads()
	if pads.is_empty():
		return "xb"
	var n = Input.get_joy_name(pads[0]).to_lower()
	for k in ["ps", "dualsense", "dualshock", "sony", "playstation"]:
		if k in n:
			return "ps"
	return "xb"

const PS_MAP = {"A": "✕", "B": "○", "X": "□", "Y": "△", "LB": "L1", "RB": "R1", "LT": "L2", "RT": "R2", "Back": "SHARE", "Start": "OPTIONS", "L3": "L3", "R3": "R3"}
const BADGE_COL = {"✕": Color(0.45, 0.65, 1.0), "○": Color(1.0, 0.4, 0.42), "□": Color(1.0, 0.5, 0.85), "△": Color(0.35, 0.95, 0.75),
	"A": Color(0.35, 0.9, 0.35), "B": Color(1.0, 0.35, 0.35), "X": Color(0.35, 0.6, 1.0), "Y": Color(1.0, 0.85, 0.25)}

## Draw one button badge at p (left-centre). Returns its width.
func badge(c:Control, p:Vector2, key:String) -> float:
	var sz := 16
	var tw = font_b.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var round_btn = key in BADGE_COL
	var h := 26.0
	var w = h if round_btn else maxf(h, tw + 14.0)
	var r := Rect2(p.x, p.y - h / 2.0, w, h)
	var col: Color = BADGE_COL.get(key, AMBER)
	if round_btn:
		# chunky octagon "circle"
		var cc = r.get_center()
		var pts := PackedVector2Array()
		for k in 8:
			pts.append(cc + Vector2.from_angle(k * TAU / 8.0 + PI / 8.0) * h * 0.54)
		c.draw_colored_polygon(pts, Color(0.04, 0.05, 0.08, 0.95))
		pts.append(pts[0])
		c.draw_polyline(pts, col, 2.0)
	else:
		c.draw_rect(r, Color(0.04, 0.05, 0.08, 0.95))
		c.draw_rect(r, col, false, 2.0)
		c.draw_rect(Rect2(r.position.x + 2, r.end.y - 4, r.size.x - 4, 2), Color(col, 0.45))
	c.draw_string(font_b, Vector2(r.position.x + (w - tw) / 2.0, p.y + 7), key, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
	return w

## Draws "KEY: words · KEY: words" as badges. Keyboard or pad half chosen by ctl().
func draw_hint_line(c:Control, t:String, p:Vector2, centered:bool, col:Color, sz:int = 16) -> void:
	var segs := []
	for part in ctl(t, true).split("·"):
		var s2 = part.strip_edges()
		if s2 == "":
			continue
		var i = s2.find(": ")
		if i > 0:
			segs.append([s2.substr(0, i), s2.substr(i + 2)])
		else:
			segs.append(["", s2])
	var total := 0.0
	for sg in segs:
		total += measure_seg(sg, sz) + 26.0
	var limit := c.size.x - 40
	while total - 26 > limit and sz > 16:
		sz -= 2
		total = 0.0
		for sg in segs:
			total += measure_seg(sg, sz) + 26.0
	if total - 26 > limit:
		var excess := total - 26 - limit
		for sg in segs:
			var width := font.get_string_size(sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
			sg[1] = fit_line(font, sg[1], sz, maxf(0, width - excess))
			var saved := width - font.get_string_size(sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
			total -= saved
			excess -= saved
			if excess <= 0:
				break
	var x = clampf(p.x - ((total - 26.0) / 2.0 if centered else 0.0), 18, c.size.x - total + 8)
	p.y = clampf(p.y, 24, c.size.y - 24)
	if centered and not segs.is_empty():
		c.draw_rect(Rect2(x - 16, p.y - 23, total + 6, 46), Color(0.016, 0.035, 0.067, 0.92))
		c.draw_rect(Rect2(x - 16, p.y - 23, 4, 46), CYAN)
	for sg in segs:
		for k in String(sg[0]).split("+"):
			if k == "":
				continue
			x += badge(c, Vector2(x, p.y), k) + 6.0
		c.draw_string_outline(font, Vector2(x, p.y + 7), sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz, 6, Color(0, 0, 0, 0.85))
		c.draw_string(font, Vector2(x, p.y + 7), sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
		x += font.get_string_size(sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x + 26.0

func measure_seg(sg:Array, sz:int) -> float:
	var w := 0.0
	for k in String(sg[0]).split("+"):
		if k != "":
			w += (26.0 if k in BADGE_COL else maxf(26.0, font_b.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 14.0)) + 6.0
	return w + font.get_string_size(sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x

func draw_prompts(c:Control) -> void:
	var vs = c.size
	if prompt_show != "":
		if prompt_small_show:
			draw_hint_line(c, prompt_show, Vector2(vs.x / 2.0, vs.y - 154.0), true, Color(1.0, 0.76, 0.29, 0.8), 16)
		else:
			draw_hint_line(c, prompt_show, Vector2(vs.x / 2.0, vs.y - 120.0), true, GOLD, 24)
	if main.mode != "title":
		draw_hint_line(c, "H / D-pad↑: Controls · M / Back: Maps · Esc / Start: Menu", Vector2(16, vs.y - 22.0), false, Color(1.0, 0.76, 0.29, 0.75), 16)
## Keep only the half of "keyboard / controller" hints that matches the device in use.
func ctl(t:String, glyphs:bool = false) -> String:
	if t == "" or not " / " in t:
		return t
	if _ctl_re == null:
		_ctl_re = RegEx.new()
		_ctl_re.compile("([^·:()]+?) / ([^·:()]+?)(?=[:)])")
	var out := ""
	var last := 0
	for m in _ctl_re.search_all(t):
		out += t.substr(last, m.get_start() - last)
		var kb = m.get_string(1)
		var lead = kb.length() - kb.strip_edges(true, false).length()
		var padk = m.get_string(2).strip_edges()
		if main.use_pad and pad_style() == "ps":
			var mapped := []
			for tok in padk.split(" "):
				mapped.append(PS_MAP.get(tok, tok))
			padk = " ".join(mapped)
		out += kb.substr(0, lead) + (padk if main.use_pad else kb.strip_edges())
		last = m.get_end()
	return out + t.substr(last)

func toggle_help() -> void:
	if kind == "help":
		close_all()
		return
	var m: String = main.mode
	var key = m if HELP.has(m) else ("land" if m == "lift" else "foot")
	var b = func():
		var pad_on: bool = main.use_pad
		note("Showing %s controls. This list changes with what you're doing." % ("controller" if pad_on else "keyboard and mouse"))
		var g := GridContainer.new()
		g.columns = 2
		g.add_theme_constant_override("h_separation", 40)
		g.add_theme_constant_override("v_separation", 6)
		g.add_child(lbl("ACTION", 14, DIM, false))
		g.add_child(lbl("CONTROLLER" if pad_on else "KEYBOARD & MOUSE", 14, DIM, false))
		for row in HELP[key]:
			var keyt: String = row[2] if pad_on else row[1]
			if keyt == "":
				continue
			g.add_child(lbl(row[0], 17, Color(0.85, 0.88, 0.95), false))
			g.add_child(lbl(keyt, 17, GOLD, false))
		content.add_child(g)
		if pad_on:
			note("Move with the D-pad or left stick. Scroll with the right stick. The shoulder buttons page through lists and switch map tabs.")
	open("help", "Controls · " + {"space": "Flying in space", "surf": "Flying over a planet", "pad": "Landed", "foot": "On foot", "car": "Hover skimmer", "land": "Landing"}.get(key, ""), b)

func choice(title:String, text:String, opts:Array, after:Callable = Callable()) -> void:
	var b = func():
		content.add_child(lbl(text, 19))
		for o in opts:
			if o.has("note"):
				note(o.note)
				continue
			var oo: Dictionary = o
			var _cb12 = func():
				close_all()
				oo.fn.call()
				Game.save()
				Game.changed.emit()
				if after.is_valid() and oo.get("keep", false):
					after.call()
			var bb = btn(o.t + (("\n" + o.sub) if o.has("sub") else ""), _cb12, o.get("ok", true), false)
			bb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			content.add_child(bb)
	open("choice", title, b)

# ------------------------------------------------------------------ maps
func toggle_maps() -> void:
	if kind == "maps":
		close_all()
	else:
		open_maps("city" if main.on_planet() else "system")

func open_maps(tab:String) -> void:
	if tab == "city" and not main.on_planet():
		tab = "system"
	map_tab = tab
	star_cursor = tab == "galaxy"
	trigger_latch.clear()
	var tabs := []
	for t in (["city", "system", "galaxy"] if main.on_planet() else ["system", "galaxy"]):
		var tt: String = t
		var _ln13 = func(): open_maps(tt)
		var b = btn(t.capitalize() + (" ●" if t == tab else ""), _ln13)
		tabs.append(b)
	var builder_cb: Callable
	match tab:
		"city": builder_cb = build_city_map
		"system": builder_cb = build_system_map
		_: builder_cb = build_galaxy_map
	open("maps", {"city": "City map", "system": "System", "galaxy": "Galaxy map"}[tab], builder_cb, tabs)

func build_galaxy_map() -> void:
	if gal_sel < 0:
		gal_sel = int(Game.s.sys)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var map := DrawBox.new()
	map.custom_minimum_size = Vector2(550, 460)
	map.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	map.fn = draw_galaxy
	map.mouse_filter = Control.MOUSE_FILTER_STOP
	var _cb13 = func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			var best := -1
			var bd := 30.0
			for sy in Game.gal:
				var p = gal_px(sy, map.size)
				if p.distance_to(e.position) < bd:
					bd = p.distance_to(e.position)
					best = sy.i
			if best >= 0:
				pick_star(best)
	map.gui_input.connect(_cb13)
	h.add_child(map)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var details := ScrollContainer.new()
	details.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.custom_minimum_size.y = 460
	details.add_child(v)
	h.add_child(details)
	content.add_child(h)
	var controls := "L2/R2 · Cycle   Cross · Options" if pad_style()=="ps" else "LT/RT · Cycle   A · Options"
	v.add_child(lbl("D-pad / stick · Select star\n"+controls,15,DIM))
	var sy: Dictionary = Game.gal[gal_sel]
	var here: bool = gal_sel == int(Game.s.sys)
	var d = Game.dist_ly(int(Game.s.sys), gal_sel)
	v.add_child(lbl(sy.name, 24, GOLD, false))
	v.add_child(lbl("%s · %s%s" % [D.STARS[sy.star].n, D.DANGER[sy.danger], "" if here else " · %.1f ly" % d], 16, DIM))
	var t := ""
	for pl in sy.planets:
		t += "[b]%s[/b] [color=#9aa3b5](%s)[/color]\n" % [pl.name, D.PT[pl.type].n]
		for id in pl.st:
			var s2: Dictionary = Game.st[id]
			t += "   • %s [color=#9aa3b5]%s%s[/color]\n" % [s2.name, s2.kind, (" · " + D.FAC[s2.hub].n) if s2.hub != "" else ""]
	v.add_child(rtl(t))
	if not here:
		var why: String = main.space.can_jump(gal_sel) if main.mode == "space" else "Take off to jump."
		var r = Game.route_to(gal_sel)
		if r.size() > 1:
			var names := []
			for i in r:
				names.append(Game.gal[i].name)
			v.add_child(rtl("[color=#ffd23f]Route:[/color] " + " → ".join(names)))
		var cost = int(ceil(d / 5.0))
		var _ln14 = func(): main.space.jump(gal_sel)
		v.add_child(btn("Jump here · %d fuel" % cost, _ln14, why == "", true))
		if why != "":
			v.add_child(lbl(why, 15, BAD))
		if r.size() > 2 and main.mode == "space":
			var nxt: int = r[1]
			var _ln15 = func(): main.space.jump(nxt)
			v.add_child(btn("Jump to next hop: " + Game.gal[nxt].name, _ln15, main.space.can_jump(nxt) == ""))
	v.add_child(lbl("Fuel %d · range %.0f ly. Click a star, or LT/RT on a controller." % [int(Game.s.fuel), Game.jump_range()], 14, DIM))

func cycle_gal(dir:int) -> void:
	var cur: Dictionary = Game.gal[int(Game.s.sys)]
	var list := []
	for sy in Game.gal:
		list.append(sy.i)
	var _ln16 = func(a, b): return Game.dist_ly(cur.i, a) < Game.dist_ly(cur.i, b)
	list.sort_custom(_ln16)
	var i = list.find(gal_sel)
	pick_star(list[(i + dir + list.size()) % list.size()])

func gal_px(sy:Dictionary, sz:Vector2) -> Vector2:
	return Vector2(sy.x / 100.0 * (sz.x - 30) + 15, sy.y / 70.0 * (sz.y - 30) + 15)

func draw_galaxy(c:Control) -> void:
	var sz = c.size
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.03, 0.06))
	var here: Dictionary = Game.gal[int(Game.s.sys)]
	var hp = gal_px(here, sz)
	var rr = Game.jump_range() / 100.0 * (sz.x - 30)
	c.draw_arc(hp, rr, 0, TAU, 64, Color(0.4, 0.8, 1.0, 0.35), 1.5)
	var objs: Array = Game.objectives()
	for o in objs:
		var r = Game.route_to(int(o.sys))
		for k in range(1, r.size()):
			c.draw_dashed_line(gal_px(Game.gal[r[k - 1]], sz), gal_px(Game.gal[r[k]], sz), GOLD, 2.0, 6.0)
	var rs = Game.route_to(gal_sel)
	for k in range(1, rs.size()):
		c.draw_line(gal_px(Game.gal[rs[k - 1]], sz), gal_px(Game.gal[rs[k]], sz), Color(0.4, 0.9, 1.0, 0.8), 2)
	for sy in Game.gal:
		var p = gal_px(sy, sz)
		var col = [Color(0.5, 0.9, 0.6), Color(0.85, 0.9, 0.6), Color(1.0, 0.65, 0.35), Color(1.0, 0.35, 0.35)][int(sy.danger)]
		c.draw_circle(p, 5, D.col(D.STARS[sy.star].c))
		if sy.i == Game.honk_id:
			c.draw_circle(p, 7, Color("ff87c5"))
			for side in [-1,1]:
				c.draw_circle(p+Vector2(side*2,-2),1.15,Color.BLACK)
			c.draw_arc(p,3.8,0.35,PI-0.35,10,Color.BLACK,1.6)
		c.draw_arc(p, 8, 0, TAU, 16, col, 1.5)
		var fac := ""
		for pl in sy.planets:
			for id in pl.st:
				if Game.st[id].cap:
					fac = Game.st[id].hub
		if fac != "":
			c.draw_arc(p, 12, 0, TAU, 16, D.col(D.FAC[fac].col), 2)
		# territory tint: a faint ring in the colour of whoever holds the system
		var tf: String = str(sy.get("fac", ""))
		if tf != "":
			c.draw_arc(p, 15, 0, TAU, 16, Color(D.col(D.FAC[tf].col), 0.35), 1.0)
		# names only where they matter, so 42 systems don't turn into soup
		var named: bool = sy.i == int(Game.s.sys) or sy.i == gal_sel or fac != "" or sy.i == 0
		for o in objs:
			if int(o.sys) == sy.i:
				named = true
		if named:
			var width := font.get_string_size(sy.name,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x*0.5+4
			var label_pos := Vector2(clampf(p.x,width,sz.x-width),p.y-17 if p.y>37 else p.y+30)
			draw_text(c,label_pos,sy.name,GOLD if sy.i==gal_sel else Color(0.85,0.88,0.95),16,true)
		for o in objs:
			if int(o.sys) == sy.i:
				draw_text(c, p + Vector2(0, 22), "◆ JOB", GOLD, 12, true)
		if sy.i == gal_sel:
			bracket(c, p, 15, GOLD)
	c.draw_arc(hp, 11, 0, TAU, 24, Color(1, 1, 1), 2)
	draw_text(c, hp + Vector2(0, 34), "YOU", Color(1, 1, 1), 12, true)

func build_system_map() -> void:
	var sy: Dictionary = Game.gal[int(Game.s.sys)]
	note("%s system · %s · %s" % [sy.name, D.STARS[sy.star].n, D.DANGER[sy.danger]])
	if main.mode != "space":
		note("You're on a planet. To fly to another planet, take off and climb above the clouds first.")
	if str(sy.get("station", "")) != "" and Game.st.has(sy.station):
		var stn: Dictionary = Game.st[sy.station]
		var bs := []
		if main.mode == "space":
			var _gost = func():
				main.space.set_nav(-2)
				close_all()
			bs.append(btn("Set course (autopilot)", _gost, true, true))
		card(stn.name + " · space station", ("%.1f km" % (main.space.pos.distance_to(main.space.station.pos) / 1000.0)) if (main.mode == "space" and main.space.station != null) else "",
			"Dock to walk the promenade: market, cantina, armory, tailor, bounty office, ship terminal.", bs)
	for k in sy.planets.size():
		var pl: Dictionary = sy.planets[k]
		var t := ""
		for id in pl.st:
			var s2: Dictionary = Game.st[id]
			var shops := []
			for kk in s2.shops:
				if s2.shops[kk]:
					shops.append({"market": "Market", "service": "Fuel", "yard": "Spaceport", "armory": "Armory", "tailor": "Tailor", "cantina": "Cantina", "hub": "Faction hub",
						"dealer": "Skimmers", "bounty": "Bounties", "sage": "Sage", "relic": "Relics"}.get(kk, str(kk).capitalize()))
			t += "%s (%s): %s\n" % [s2.name, s2.kind, ", ".join(shops)]
		if t == "":
			t = "No settlements."
		var buttons := []
		if main.mode == "space" and pl.st.size() > 0:
			var kk2: int = k
			var _cb14 = func():
				main.space.set_nav(kk2)
				close_all()
			buttons.append(btn("Orbit", _cb14, true, true))
			for destination in pl.st:
				var city_id: String = destination
				var route = func():
					main.space.set_nav(kk2,city_id)
					close_all()
				buttons.append(btn("Fly to "+Game.st[city_id].name, route))
		var dist := ""
		if main.mode == "space":
			dist = D.fd((main.space.pos.distance_to(Game.pvec(pl)) - pl.R) * 4.0)
		card("%s · %s" % [pl.name, D.PT[pl.type].n], dist, t.strip_edges(), buttons)

func build_city_map() -> void:
	var sf = main.surf
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var map := DrawBox.new()
	map.custom_minimum_size = Vector2(470, 470)
	map.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	map.fn = draw_city
	map.mouse_filter = Control.MOUSE_FILTER_STOP
	var _cb15 = func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			var w = city_world(e.position, map.size)
			sf.waypoint = Vector3(w.x, 0, w.y)
			toast("Marker placed. It shows on your screen and radar.", "g")
			map.queue_redraw()
	map.gui_input.connect(_cb15)
	h.add_child(map)
	var v := VBoxContainer.new()
	var details := ScrollContainer.new()
	details.custom_minimum_size.y = 470
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_child(v)
	h.add_child(details)
	content.add_child(h)
	var me: Vector3 = sf.me_pos()
	var marks_l: Array = sf.city_marks()
	v.add_child(lbl("Shops", 16, GOLD, false))
	for mk in marks_l:
		if mk.k == "door":
			var mm: Dictionary = mk
			var _cb16 = func():
				sf.waypoint = Vector3(mm.x, 0, mm.z)
				close_all()
			var b = btn("%s  %s · %s" % [mk.l, mk.t, D.fd(Vector2(mk.x - me.x, mk.z - me.z).length())], _cb16)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(b)
	v.add_child(lbl("People with work (☀ good / ☾ bad)", 16, GOLD, false))
	for mk in marks_l:
		if mk.k == "giver":
			var mm2: Dictionary = mk
			var _cb17 = func():
				sf.waypoint = Vector3(mm2.x, 0, mm2.z)
				close_all()
			var b2 = btn("%s %s\n%s" % ["☀" if mk.good else "☾", mk.t, mk.sub], _cb17)
			b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b2.add_theme_font_size_override("font_size", px(14))
			b2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(b2)
	v.add_child(lbl("Landing pads", 16, GOLD, false))
	for mk in marks_l:
		if mk.k == "pad":
			var pi: int = mk.i
			if main.mode == "surf" and not mk.occ:
				var _cb18 = func():
					close_all()
					sf.home_i = pi
					sf.try_land(true)
				v.add_child(btn(mk.t + " · Auto-land", _cb18))
			else:
				v.add_child(lbl(mk.t, 15, DIM, false))
	note("Green · You    Gold diamond · Job    Numbers · Pads    Click to mark")

func city_px(x:float, z:float, sz:Vector2) -> Vector2:
	var sf = main.surf
	var ext: float = sf.half + 90.0
	return Vector2((x + ext) / (ext * 2.0) * sz.x, (z + ext - 40.0) / (ext * 2.0) * sz.y)

func city_world(p:Vector2, sz:Vector2) -> Vector2:
	var sf = main.surf
	var ext: float = sf.half + 90.0
	return Vector2(p.x / sz.x * ext * 2.0 - ext, p.y / sz.y * ext * 2.0 - ext + 40.0)

func draw_city(c:Control) -> void:
	var sf = main.surf
	var sz = c.size
	c.draw_rect(Rect2(Vector2.ZERO, sz), D.col(D.shade(sf.pt.g, 0.6)))
	if sf.map_tex != null:
		c.draw_texture_rect(sf.map_tex, Rect2(Vector2.ZERO, sz), false)
	var me: Vector3 = sf.me_pos()
	var mp := city_px(me.x, me.z, sz).clamp(Vector2.ONE*10,sz-Vector2.ONE*10)
	var used: Array[Vector2] = [mp]
	var marks := []
	for mk in sf.city_marks():
		var origin := city_px(mk.x, mk.z, sz)
		var p := origin
		for i in 97:
			var radius := ceili(i/12.0)*17
			p = (origin + Vector2.from_angle(i*2.4)*radius).round().clamp(Vector2.ONE*16,sz-Vector2.ONE*16)
			var clear := true
			for other in used:
				if p.distance_to(other) < 31:
					clear = false
					break
			if clear: break
		used.append(p)
		if p.distance_to(origin) > 13:
			c.draw_line(origin,p,Color("dce9f7"),2)
			c.draw_circle(origin,3,Color.WHITE)
		marks.append([p,mk])
	for entry in marks:
		var p: Vector2 = entry[0]
		var mk: Dictionary = entry[1]
		var col := GOLD
		var label := "!"
		if mk.k == "door":
			col = D.col(mk.c).lightened(0.22)
			label = mk.l
		elif mk.k == "giver":
			if not mk.good: col = BAD
		else:
			col = DIM if mk.occ else GOLD
			label = str(mk.i+1)
		var frame := Rect2(p-Vector2(13,13),Vector2(26,26))
		c.draw_rect(frame.grow(2),Color("050e18"))
		c.draw_rect(frame,Color("101b2b"))
		c.draw_rect(frame,col,false,2)
		draw_text(c,p+Vector2(0,6),label,col,16,true,font_b)
	var wp = sf.quest_waypoint()
	if wp != null:
		var q = city_px(wp.p.x, wp.p.z, sz)
		c.draw_colored_polygon(PackedVector2Array([q + Vector2(0, -10), q + Vector2(10, 0), q + Vector2(0, 10), q + Vector2(-10, 0)]), GOLD)
	if sf.waypoint != null:
		var q2 = city_px(sf.waypoint.x, sf.waypoint.z, sz)
		c.draw_arc(q2, 8, 0, TAU, 16, Color(1, 1, 1), 2)
	c.draw_circle(mp,10,Color("051422"))
	c.draw_circle(mp,6,Color("41ffab"))
	bracket(c,mp,10,Color("41ffab"))
	c.draw_rect(Rect2(Vector2.ZERO,sz),Color("53859a"),false,2)

# ------------------------------------------------------------------ talking to a job giver
func open_talk(n:Dictionary, sf) -> void:
	var q: Dictionary = n.quest
	var b = func():
		var good: bool = q.good
		var badge = "[color=%s][b]%s · KARMA %s%d[/b][/color]  [color=#b8c0cc]%s[/color]" % ["#ffd23f" if good else "#ff6b7a", "☀ GOOD DEED" if good else "☾ BAD DEED", "+" if q.karma > 0 else "", int(q.karma), "People will like you more" if good else "Pays more, but people turn on you"]
		content.add_child(rtl(badge))
		if q.fac != "":
			content.add_child(rtl("[color=%s]A job for the %s[/color]" % [D.hexs(D.FAC[q.fac].col), D.FAC[q.fac].n]))
		content.add_child(lbl("\"" + q.text + "\"", 20))
		var pay: String = ("Reward: " + D.cr(q.reward)) if q.reward > 0 else ("Costs " + D.cr(q.get("cost", 0)))
		content.add_child(lbl(pay + " · " + q.obj, 18, GOLD))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var has_job: bool = Game.s.quest != null
		var _cb19 = func():
			close_all()
			sf.accept_quest(n)
		row.add_child(btn("Accept" if q.t != "donate" else "Donate", _cb19, not has_job, true))
		row.add_child(btn("Not now", close_all))
		content.add_child(row)
		if has_job:
			note("You already have a job (%s). Drop it from the pause menu first." % Game.s.quest.obj)
	open("talk", n.name, b)

# ------------------------------------------------------------------ shops
func open_shop(k:String, se:Dictionary, outfit:String = "") -> void:
	var titles = {"market": "Market", "armory": "Armory", "ship": "Pad terminal", "service": "Fuel & repair", "cantina": "Cantina", "tailor": "Tailor", "hub": "Faction hub",
		"dealer": "Skimmer dealer", "bounty": "Bounty office", "sage": "Hermit sage", "relic": "Relic stall"}
	var b: Callable
	match k:
		"market": b = func(): shop_market(se)
		"armory": b = func(): shop_armory()
		"ship": b = func(): shop_ship(se)
		"service": b = func(): shop_service(se)
		"cantina": b = func(): shop_cantina(se)
		"tailor": b = func(): shop_tailor()
		"hub": b = func(): shop_hub(se)
		"dealer": b = func(): shop_dealer()
		"bounty": b = func(): shop_bounty(se)
		"sage": b = func(): shop_sage()
		"relic": b = func(): shop_relic()
	preview_look = Game.s.look.duplicate()
	if k == "tailor" and Vox.OUTFITS.has(outfit):
		preview_look.b = outfit
	open(k, titles.get(k, k) + " · " + se.name, b)

func shop_market(se:Dictionary) -> void:
	var s: Dictionary = Game.s
	var room: int = Game.stats().cargo - Game.cargo_used()
	note("Cargo %d / %d · Credits %s. Prices change over time and between planet types." % [Game.cargo_used(), Game.stats().cargo, D.cr(s.credits)])
	if Game.haggle_result(se) > 0:
		note("Haggled prices · 10% off purchases today")
	for g in D.GOODS:
		var p = Game.price(se, g.id)
		var buy = Game.market_buy_price(se, g.id)
		var sell = int(floor(p * 0.95))
		var have = int(s.cargo.get(g.id, 0))
		var gid: String = g.id
		var buy1 = func():
			s.credits -= buy
			s.cargo[gid] = int(s.cargo.get(gid, 0)) + 1
			Sfx.play("coin")
			render()
		var buy5 = func():
			s.credits -= buy * 5
			s.cargo[gid] = int(s.cargo.get(gid, 0)) + 5
			Sfx.play("coin")
			render()
		var sell1 = func():
			s.credits += sell
			s.cargo[gid] = int(s.cargo[gid]) - 1
			Sfx.play("coin")
			render()
		var sellall = func():
			s.credits += sell * int(s.cargo[gid])
			s.cargo[gid] = 0
			Sfx.play("coin")
			render()
		var bb = [btn("Buy 1", buy1, s.credits >= buy and room >= 1), btn("Buy 5", buy5, s.credits >= buy * 5 and room >= 5),
			btn("Sell 1", sell1, have >= 1), btn("Sell all", sellall, have >= 1)]
		var tag := ""
		if D.PT[se.pt].prod.has(gid):
			tag = " · [color=#8cff9a]cheap here[/color]"
		elif D.PT[se.pt].need.has(gid):
			tag = " · [color=#ffb347]in demand[/color]"
		card("[color=%s]■[/color] %s%s" % [D.hexs(g.c), g.n, tag], "buy %d · sell %d" % [buy, sell], "You have %d" % have, bb)

func shop_armory() -> void:
	var s: Dictionary = Game.s
	for k in D.WEAP:
		var w: Dictionary = D.WEAP[k]
		var kk: String = k
		var owned: bool = s.weap.get(k, false)
		var p = int(w.p * Game.price_mul())
		var bb := []
		if owned:
			var _cb20 = func():
				s.eq = kk
				if main.surf.me:
					main.surf.equip(kk)
				render()
			bb.append(btn("Equip" if s.get("eq", "") != k else "Equipped", _cb20, s.get("eq", "") != k))
		else:
			var _cb21 = func():
				s.credits -= p
				s.weap[kk] = true
				s.eq = kk
				if main.surf.me:
					main.surf.equip(kk)
				Sfx.play("coin")
				render()
			bb.append(btn("Buy · " + D.cr(p), _cb21, s.credits >= p, true))
		card(w.n, "Owned" if owned else D.cr(p), w.d, bb)
	sec("Gear")
	var bp = int(6500 * Game.price_mul())
	var _boots = func():
		s.credits -= bp
		s.boots = true
		s.boots_fuel = 1.0
		Sfx.play("coin")
		toast("Rocket boots! Jump, then press jump again in the air to fly.", "g")
		render()
	card("Rocket boots", "Owned" if s.get("boots", false) else D.cr(bp), "Jump, then jump again in mid-air to fly like a tiny ship. Long but limited fuel that refills on the ground.",
		[] if s.get("boots", false) else [btn("Buy · " + D.cr(bp), _boots, s.credits >= bp, true)])
	var gp = int(300 * Game.price_mul())
	var _gren = func():
		s.credits -= gp
		s.gren = int(s.get("gren", 0)) + 5
		Sfx.play("coin")
		render()
	card("Thermal grenades x5", "You have %d" % int(s.get("gren", 0)), "Throw from the weapon wheel. Big boom, short fuse.", [btn("Buy · " + D.cr(gp), _gren, s.credits >= gp)])
	if s.weap.get("blade", false):
		sec("Blade colour")
		var row := HBoxContainer.new()
		for c in D.BLADEC:
			var cc: int = c
			var _cb22 = func():
				s.blade_col = cc
				if main.surf.me and s.get("eq", "") == "blade":
					main.surf.equip("blade")
				render()
			var b = btn("■" + (" ✓" if int(s.blade_col) == c else ""), _cb22)
			b.add_theme_color_override("font_color", D.col(c))
			row.add_child(b)
		content.add_child(row)

func shop_ship(se:Dictionary) -> void:
	var s: Dictionary = Game.s
	var st: Dictionary = Game.stats()
	var cur = Game.ship()
	sec("Your ship")
	card(cur.n, "trade-in " + D.cr(Game.ship_value(cur.id)), "Speed %d · Hull %d · Shield %d · Cargo %d · Fuel %d · Guns %d" % [int(st.spd), int(st.hull), int(st.shield), int(st.cargo), int(st.fuel), int(st.guns)], [])
	shop_service_rows(se)
	sec("Upgrades")
	for k in D.UPG:
		var u: Dictionary = D.UPG[k]
		var lv = int(s.up[k])
		var kk: String = k
		if lv >= 3:
			card(u.n, "MAX", u.d, [])
			continue
		var p = int(u.p[lv] * Game.price_mul())
		var _cb23 = func():
			s.credits -= p
			s.up[kk] = lv + 1
			if kk == "rack":
				s.mis = int(s.mis) + 2
				s.flr = int(s.flr) + 2
			Sfx.play("coin")
			render()
		card("%s (level %d/3)" % [u.n, lv], D.cr(p), u.d, [btn("Install", _cb23, s.credits >= p, true)])
	sec("Ships for sale here")
	for id in se.ships:
		var sh = D.ship_by_id(id)
		if sh.id == cur.id:
			continue
		var cost = int(sh.p * Game.price_mul()) - Game.ship_value(cur.id)
		var sid: String = sh.id
		var _cb24 = func():
			if Game.cargo_used() > sh.cargo:
				toast("Sell some cargo first: it won't fit in the new hold.", "w")
				return
			s.credits -= cost
			s.ship = sid
			s.hull = Game.stats().hull
			s.fuel = mini(int(s.fuel), int(Game.stats().fuel))
			main.space.refresh_ship_model()
			main.surf.ship.queue_free()
			main.surf.ship = null
			main.surf.start_on_pad(main.surf.home_i)
			Sfx.play("quest")
			toast("Enjoy your new %s!" % sh.n, "g")
			render()
		card(sh.n, D.cr(cost) + " after trade-in", "%s\nSpeed %d · Hull %d · Cargo %d · Fuel %d · Guns %d" % [sh.d, sh.spd, sh.hull, sh.cargo, sh.fuel, sh.guns], [btn("Buy", _cb24, s.credits >= cost, true)])

func shop_service(se:Dictionary) -> void:
	shop_service_rows(se)
	var s: Dictionary = Game.s
	var w = Game.wanted_here()
	var fk = "fac:" + Game.sys_fac(int(s.sys))
	sec("Law office")
	if w > 0:
		var fine = w * 250 * (2 if s.wanted.has(fk) else 1)
		var _cb25 = func():
			s.credits -= fine
			s.wanted.erase("sys:%d" % int(s.sys))
			s.wanted.erase(fk)
			for n in main.surf.npcs:
				if n.kind == "guard":
					n.hostile = false
			Sfx.play("coin")
			render()
		card("Pay your fine", D.cr(fine), "Clears your bounty in this system%s. Guards stop chasing you." % (" and across faction space" if s.wanted.has(fk) else ""), [btn("Pay", _cb25, s.credits >= fine, true)])
	else:
		note("You're not wanted here.")
	var tot = Game.bounty_total()
	if tot > 0:
		note("Total bounty across the galaxy: %s (police ships will hunt you)." % D.cr(tot))

func shop_service_rows(se:Dictionary) -> void:
	var s: Dictionary = Game.s
	var st: Dictionary = Game.stats()
	sec("Services")
	var fp = int(60 * Game.price_mul())
	var need_f = int(st.fuel) - int(s.fuel)
	var _cb26 = func():
		var n = mini(need_f, int(s.credits / fp))
		s.fuel = int(s.fuel) + n
		s.credits -= n * fp
		Sfx.play("coin")
		render()
	card("Refuel", "%d/%d" % [int(s.fuel), int(st.fuel)], "%s per unit. 1 fuel = 5 light years of jump range." % D.cr(fp), [btn("Fill up · " + D.cr(need_f * fp), _cb26, need_f > 0 and s.credits >= fp, true)])
	var hp = int(6 * Game.price_mul())
	var need_h = int(st.hull - float(s.hull))
	var _cb27 = func():
		var n = mini(need_h, int(s.credits / hp))
		s.hull = float(s.hull) + n
		s.credits -= n * hp
		Sfx.play("coin")
		render()
	card("Repair hull", "%d/%d" % [int(s.hull), int(st.hull)], "%s per point." % D.cr(hp), [btn("Repair · " + D.cr(need_h * hp), _cb27, need_h > 0 and s.credits >= hp, true)])
	var mpr = int(120 * Game.price_mul())
	var need_m = int(st.mis) - int(s.mis)
	var _cb28 = func():
		var n = mini(need_m, int(s.credits / mpr))
		s.mis = int(s.mis) + n
		s.credits -= n * mpr
		Sfx.play("coin")
		render()
	card("Missiles", "%d/%d" % [int(s.mis), int(st.mis)], "Lock-on missiles, %s each." % D.cr(mpr), [btn("Restock · " + D.cr(need_m * mpr), _cb28, need_m > 0 and s.credits >= mpr)])
	var fl = int(40 * Game.price_mul())
	var need_fl = int(st.flr) - int(s.flr)
	var _cb29 = func():
		var n = mini(need_fl, int(s.credits / fl))
		s.flr = int(s.flr) + n
		s.credits -= n * fl
		Sfx.play("coin")
		render()
	card("Flares", "%d/%d" % [int(s.flr), int(st.flr)], "%s per burst. Each burst pulls most incoming missiles off you." % D.cr(fl), [btn("Restock · " + D.cr(need_fl * fl), _cb29, need_fl > 0 and s.credits >= fl)])

const JOBK = ["Sealed crates", "Medical supplies", "Passengers", "Machine parts", "Diplomatic pouch", "Seed stock"]

func shop_cantina(se:Dictionary) -> void:
	var s: Dictionary = Game.s
	var r = D.rng(int(se.seed) + int(s.visits.get(se.id, 0)) * 7 + 3)
	content.add_child(rtl("[i][color=#b8c0cc]Rumour at the bar: \"%s\"[/color][/i]" % D.pick(r, D.RUMORS)))
	sec("Delivery board (neutral: no karma change)")
	for i in 4:
		var dest = Game.random_other_st(r, se)
		var qty = r.randi_range(2, 8)
		var dist = Game.dist_ly(se.sys, dest.sys)
		var pay = int((400 + dist * 120 + qty * 40) * (1.0 + r.randf() * 0.3))
		var kind_s: String = JOBK[r.randi_range(0, JOBK.size() - 1)]
		var taken := false
		for m in s.missions:
			if m.to == dest.id and m.kind == kind_s:
				taken = true
		var room: int = Game.stats().cargo - Game.cargo_used()
		var mission = {"kind": kind_s, "to": dest.id, "toName": dest.name, "sys": dest.sys, "pay": pay, "qty": qty, "good": "tex"}
		var _cb30 = func():
			s.missions.append(mission)
			s.cargo["tex"] = int(s.cargo.get("tex", 0)) + qty
			toast("Delivery accepted. It's in your job list.", "g")
			render()
		card("%s × %d → %s" % [kind_s, qty, dest.name], D.cr(pay), "%s system · %.1f ly away · uses %d cargo space" % [Game.gal[dest.sys].name, dist, qty], [btn("Taken" if taken else "Accept", _cb30, not taken and room >= qty and s.missions.size() < 4)])
	if s.missions.size() > 0:
		sec("Your deliveries")
		for m in s.missions:
			note("%s × %d → %s (%s)" % [m.kind, int(m.qty), m.toName, D.cr(m.pay)])

func shop_hub(se:Dictionary) -> void:
	var s: Dictionary = Game.s
	var f: Dictionary = D.FAC[se.hub]
	content.add_child(lbl(f.n, 26, D.col(f.col), false))
	content.add_child(lbl(f.lore, 18, DIM))
	var fid: String = se.hub
	var member: bool = s.fac == fid
	var allowed: bool = s.karma >= f.need if fid=="lumen" else s.karma <= f.need
	if not member and s.fac != "":
		note("You serve the "+D.FAC[s.fac].n+". Leave that faction before taking a new oath.")
		return
	var q = s.quest
	# a duty is reported at any of its faction's hubs, wherever in the galaxy you finished it
	var trial: bool = q != null and q.get("temple",false) and (str(q.fac) == fid and (member or q.st == se.id))
	if member:
		sec(Game.rank_name()+"   ·   "+str(int(s.facjobs))+(" duty" if int(s.facjobs) == 1 else " duties")+" completed")
		if Game.rank_i()<3:
			note("%d more for %s. Each duty takes you to a new star system, further out every rank." % [3-int(s.facjobs)%3,f.ranks[Game.rank_i()+1]])
	else:
		note("Karma %+d   ·   Need %s%d to join" % [int(s.karma),"at least +" if fid=="lumen" else "at most ",int(f.need)])
	if trial and q.state == "return":
		var claim = func():
			if s.quest == null or s.quest.state!="return": return
			close_all()
			main.surf.objective = null
			Game.finish_quest()
			if not cs_box.visible:
				var line := "Your oath awaits. Speak to me again to join." if not member and (s.karma>=f.need if fid=="lumen" else s.karma<=f.need) else "Your work is recorded. Return when you are ready for the next duty."
				cutscene([{"who":"Aveline" if fid=="lumen" else "Vharruk","col":f.col,"text":line}],fid)
		content.add_child(btn("Report · "+q.title+"   +"+D.cr(q.reward),claim,true,true))
	elif not member and allowed:
		var join_order = func():
			s.fac = fid
			s.facjobs = int(s.get("order_progress",{}).get(fid,0))
			s.pow_sel = "ward" if fid=="lumen" else "grip"
			s.weap.blade = true
			s.blade_col = f.col
			s.eq = "blade"
			if main.surf.me: main.surf.equip("blade")
			Game.save()
			Sfx.play("quest")
			close_all()
			cutscene_join(fid)
		content.add_child(btn("Join the "+f.n,join_order,true,true))
	elif (member and Game.rank_i()<3) or (not member and se.kind=="capital"):
		if q==null:
			var duty := Game.temple_task(se)
			var take = func():
				close_all()
				main.surf.start_trial(duty)
			var where_s: String = Game.where(Game.obj_of(duty))
			card(duty.title,"%s · %+d karma" % [D.cr(int(duty.reward)), int(duty.karma)],"Where: %s\n%s" % [where_s, duty.text],[btn("Accept duty",take,true,true)])
		else:
			note(("Active duty · " if trial else "Finish or drop your current job first · ")+q.obj)
	elif not member:
		note("Visit "+f.cap+" in the capital for initiation duties.")
	sec("Powers   ·   Hold Q or RB to choose")
	for tier in 4:
		var known := member and tier<=Game.rank_i()
		content.add_child(lbl(f.ranks[tier]+"   ·   "+", ".join(Game.temple_powers(fid,tier)),16,GOOD if known else DIM))
	if member:
		var leave = func():
			var confirm = func():
				if not s.has("order_progress"): s.order_progress = {}
				s.order_progress[fid] = int(s.facjobs)
				s.fac = ""
				s.facjobs = 0
				s.pow_sel = ""
				Game.save()
				toast("You left the "+f.n,"w")
			choice("Leave "+f.n+"?","You keep your rank here, but lose access to its powers until you rejoin.",[{"t":"Stay","fn":func(): open_shop("hub",se)},{"t":"Leave","fn":confirm}])
		content.add_child(btn("Leave the faction",leave,not trial))

## Speaking to a faction's leaders at the top of its sanctuary.
func leader_talk(fac:String, who:String) -> void:
	var s: Dictionary = Game.s
	var f: Dictionary = D.FAC[fac]
	var say = func(text:String): cutscene([{"who": who, "col": f.col, "text": text}], fac)
	var lumen := fac == "lumen"
	if s.get("leader", "") == fac:
		choice(who, ("The council stands with you, First Luminary." if lumen else "...") + " Where shall the %s march next?" % f.n,
			[{"t": "Open the war table", "fn": func(): open_war()}, {"t": "Not yet", "fn": func(): pass}])
		return
	if s.get("leader", "") != "":
		say.call("You lead the %s. You have no business on this floor, and few friends in this building." % D.FAC[s.leader].n)
		return
	if s.fac != fac:
		say.call("The council does not receive outsiders. Serve the light first." if lumen else "Kneel to the Covenant, or leave my sight.")
		return
	var done := int(s.get("facjobs", 0))
	if Game.rank_i() < 3:
		var need := 9 - done
		say.call(("Serve the light, %s. %d more duties and the council will hear your name." if lumen else "Prove your hunger, %s. %d more duties, and perhaps I will notice you.") % [Game.rank_name(), need])
		return
	var trial_text := ("You have served faithfully. One trial remains: best the Warden of Trials in single combat, here, before the council. Win, and you will lead the Order and its war against the Covenant."
		if lumen else "You have done well. Too well. There is one way to lead the Covenant: take it from me. Draw your blade, and we'll see whose ambition is greater.")
	choice("Trial of Ascension", trial_text, [
		{"t": "Accept the trial", "sub": "A hard duel. Heal up first.", "fn": func(): main.surf.start_ascension(fac)},
		{"t": "Not yet", "fn": func(): pass}])

## The war table: pick an enemy system and run its three-stage campaign.
func cheat_job_done() -> void:
	var q = Game.s.quest
	if q == null or q.get("state", "") != "go":
		toast("No job objective to complete.", "w")
		return
	if q.has("campaign"):
		cheat_campaign_step()
		return
	main.surf.drop_objective_only()
	q.state = "return"
	toast(main.surf.done_msg(q, "Objective done. Return to the job giver."), "g")
	Game.changed.emit()

func cheat_lead() -> void:
	var f := str(Game.s.get("fac", ""))
	if f == "":
		toast("Join a faction first.", "w")
		return
	Game.ascend(f)

func cheat_campaign_step() -> void:
	var q = Game.s.quest
	if q == null or not q.has("campaign"):
		toast("No campaign running.", "w")
		return
	if main.surf != null:
		main.surf.objective = null
	Game.campaign_step_done(q)

func open_war() -> void:
	var b = func():
		var s: Dictionary = Game.s
		var me: String = s.get("leader", "")
		if me == "":
			note("Only the leader of a faction can direct its war.")
			return
		var foe := Game.enemy_of(me)
		var held := 0
		var theirs := 0
		for sy in Game.gal:
			if str(sy.get("fac", "")) == me: held += 1
			elif str(sy.get("fac", "")) == foe: theirs += 1
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 28)
		for pair in [[me, held], [foe, theirs]]:
			var l2 = lbl("%s: %d systems" % [D.FAC[pair[0]].n, pair[1]], 19, D.col(D.FAC[pair[0]].col))
			l2.autowrap_mode = TextServer.AUTOWRAP_OFF
			hb.add_child(l2)
		content.add_child(hb)
		note("Each campaign has three stages: sink their flagship in orbit, storm the garrison on the ground, then defeat the system's governor. Win all three and the system is yours.")
		var q = s.quest
		if q != null and q.has("campaign"):
			sec("Current campaign")
			card(str(q.title), "", str(q.obj) + "   ·   " + Game.where(Game.obj_of(q)), [])
			return
		if q != null:
			note("You still have a job on: %s. Drop it to start a campaign." % str(q.get("title", "a job")))
			var drop = func():
				main.surf.drop_quest()
				render()
			content.add_child(btn("Drop that job", drop, true))
			return
		var targets: Array = Game.war_targets()
		if targets.is_empty():
			note("There is nothing left to conquer. The galaxy answers to you.")
			return
		sec("Enemy systems")
		for sy2 in targets.slice(0, 10):
			var i: int = sy2.i
			var site: Dictionary = Game.campaign_site(i)
			var r2 = Game.route_to(i)
			var jumps := "out of range" if r2.is_empty() else ("here" if r2.size() <= 1 else ("1 jump" if r2.size() == 2 else "%d jumps" % (r2.size() - 1)))
			var go = func():
				close_all()
				Game.start_campaign(i)
			card(sy2.name, jumps, "Held by the %s. Seat of power: %s (%s)." % [D.FAC[foe].n, site.name, site.kind], [btn("Begin the campaign", go, true, true)])
	open("war", "War table", b)

## The pad terminal: everything for your ship in one place.
func open_terminal(se:Dictionary) -> void:
	open_shop("ship", se)

func shop_dealer() -> void:
	var s: Dictionary = Game.s
	note("Your skimmer spawns beside your ship whenever you land. Owned rides can be swapped here for free.")
	for id in D.SKIMS:
		var k: Dictionary = D.SKIMS[id]
		var kid: String = id
		var owned: bool = s.get("skims", {}).get(id, false)
		var bb := []
		if owned:
			var _use = func():
				s.skim = kid
				main.surf.spawn_car()
				Game.save()
				Sfx.play("door")
				render()
			bb.append(btn("Ride this" if s.get("skim", "drifter") != id else "Riding", _use, s.get("skim", "drifter") != id, true))
		else:
			var pr = int(int(k.p) * Game.price_mul())
			var _buy = func():
				if s.get("skims", {}).get(kid, false) or s.credits < pr:
					return
				s.credits -= pr
				if not s.has("skims"):
					s.skims = {}
				s.skims[kid] = true
				s.skim = kid
				main.surf.spawn_car()
				Game.save()
				Sfx.play("quest")
				toast("The %s is yours. It's waiting by your ship." % k.n, "g")
				render()
			bb.append(btn("Buy · " + D.cr(pr), _buy, s.credits >= pr, true))
		card(k.n, "Owned" if owned else D.cr(int(int(k.p) * Game.price_mul())), "%s\nTop speed %d · Boost %d · Handling %.1f" % [k.d, int(float(k.spd) * 3.6), int(float(k.boost) * 3.6), float(k.turn)], bb)

func shop_bounty(se:Dictionary) -> void:
	var s: Dictionary = Game.s
	note("Wanted outlaws hiding in nearby systems. Find them, bring them down (or not), collect.")
	var rr = D.rng(int(se.seed) + int(Game.s.time / 600.0))
	for i in 3:
		var q: Dictionary = Game.make_hunt(se, rr)
		var qq = q
		var _take = func():
			if s.quest != null:
				toast("Finish or drop your current job first.", "w")
				return
			s.quest = qq
			Sfx.play("quest")
			toast("Bounty accepted: %s." % qq.target, "g")
			close_all()
		card("%s · %s" % [q.target, q.crime], D.cr(q.reward), "Last seen at %s. %s" % [Game.where({"st": q.at, "sys": Game.st[q.at].sys}), q.hint], [btn("Take the contract", _take, s.quest == null, true)])
	var tot = Game.bounty_total()
	if tot > 0:
		sec("Your own bounty")
		note("There is %s on your head across the galaxy. Pay fines at any law office (Fuel & repair)." % D.cr(tot))

func shop_sage() -> void:
	var s: Dictionary = Game.s
	note("\"Not every gift needs a robe and an oath.\" The sage teaches anyone patient enough to listen.")
	for id in ["push", "dash", "still", "pull"]:
		var pw: Dictionary = D.POWERS[id]
		var pid: String = id
		var known: bool = Game.powers_owned().has(id)
		var pr = int({"push": 3000, "dash": 2500, "still": 6000, "pull": 3500}[id] * Game.price_mul())
		var _learn = func():
			s.credits -= pr
			if not s.has("powers"):
				s.powers = []
			s.powers.append(pid)
			s.pow_sel = pid
			Sfx.play("good")
			toast("You learned %s. Hold Q (RB) for the power wheel." % pw.n, "g")
			render()
		card(pw.n, "Known" if known else D.cr(pr), "%s\nFocus cost %d." % [pw.d, int(pw.cost)], [] if known else [btn("Learn · " + D.cr(pr), _learn, s.credits >= pr, true)])

func shop_relic() -> void:
	var s: Dictionary = Game.s
	note("Odd little charms you won't find in any city. One of each, and they work forever.")
	for id in D.RELICS:
		var rl: Dictionary = D.RELICS[id]
		var rid: String = id
		var have: bool = Game.relic(id)
		var pr = int(int(rl.p) * Game.price_mul())
		var _buy = func():
			s.credits -= pr
			if not s.has("relics"):
				s.relics = {}
			s.relics[rid] = true
			Sfx.play("coin")
			render()
		card(rl.n, "Owned" if have else D.cr(pr), rl.d, [] if have else [btn("Buy · " + D.cr(pr), _buy, s.credits >= pr, true)])

# ------------------------------------------------------------------ tailor with a live 3D preview
func make_preview() -> void:
	preview_vp = SubViewport.new()
	preview_vp.size = Vector2i(260, 380)
	preview_vp.own_world_3d = true
	preview_vp.transparent_bg = true
	preview_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(preview_vp)
	var c := Camera3D.new()
	c.position = Vector3(0, 1.0, 3.4)
	c.fov = 34
	preview_vp.add_child(c)
	c.look_at_from_position(Vector3(0, 1.05, 3.4), Vector3(0, 0.95, 0), Vector3.UP)
	var l := DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-30, 35, 0)
	preview_vp.add_child(l)
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.65, 0.75)
	e.ambient_light_energy = 0.8
	we.environment = e
	preview_vp.add_child(we)

func set_preview(look:Dictionary) -> void:
	preview_look = look.duplicate()
	if preview_hero and is_instance_valid(preview_hero):
		preview_hero.queue_free()
	preview_hero = Vox.hero(preview_look)
	preview_vp.add_child(preview_hero)

func shop_tailor() -> void:
	var s: Dictionary = Game.s
	if preview_look.is_empty():
		preview_look = s.look.duplicate()
	set_preview(preview_look)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var trect := TextureRect.new()
	trect.texture = preview_vp.get_texture()
	trect.custom_minimum_size = Vector2(260, 380)
	trect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	trect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(trect)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	content.add_child(h)
	v.add_child(lbl("Preview shows %s with %s." % [Vox.OUTFITS[preview_look.b].n, Vox.HELMS[preview_look.h].n.to_lower()], 16, DIM))
	v.add_child(lbl("Press Preview on anything to try it on. Clothes you own swap for free.", 16, DIM))
	var dirty: bool = preview_look.b != s.look.b or preview_look.h != s.look.h
	var cost := 0
	if not s.ward.get(preview_look.b, false):
		cost += int(Vox.OUTFITS[preview_look.b].p * Game.price_mul())
	if not s.ward.get(preview_look.h, false):
		cost += int(Vox.HELMS[preview_look.h].p * Game.price_mul())
	var _cb33 = func():
		s.credits -= cost
		s.ward[preview_look.b] = true
		s.ward[preview_look.h] = true
		s.look = preview_look.duplicate()
		if main.surf.me:
			Vox.apply_look(main.surf.me, s.look)
			main.surf.equip(s.get("eq", "none"))
		Sfx.play("coin" if cost > 0 else "ui")
		toast("New look!", "g")
		render()
	v.add_child(btn(("Wear this look" if cost == 0 else "Buy and wear · " + D.cr(cost)) if dirty else "You're wearing this", _cb33, dirty and s.credits >= cost, true))
	sec("Outfits")
	for k in Vox.OUTFITS:
		var o: Dictionary = Vox.OUTFITS[k]
		var kk: String = k
		var owned: bool = s.ward.get(k, false)
		var _cb34 = func():
			preview_look.b = kk
			render()
			focus_idx = 0
			scroll.scroll_vertical = 0
		card(o.n + (" ✓" if s.look.b == k else ""), "Owned" if owned else D.cr(int(o.p * Game.price_mul())), o.d, [btn("Preview", _cb34)])
	sec("Helmets and hats")
	for k in Vox.HELMS:
		var o2: Dictionary = Vox.HELMS[k]
		var kk2: String = k
		var owned2: bool = s.ward.get(k, false)
		var _cb35 = func():
			preview_look.h = kk2
			render()
			focus_idx = 0
			scroll.scroll_vertical = 0
		card(o2.n + (" ✓" if s.look.h == k else ""), "Owned" if owned2 else D.cr(int(o2.p * Game.price_mul())), o2.d, [btn("Preview", _cb35)])
