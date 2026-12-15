extends CanvasLayer
## Every screen and HUD element. Menus are plain Godot controls, so mouse, keyboard and controller
## (D-pad / stick + A, B to go back) all work, and the focused button is highlighted in gold.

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
	marks.fn = draw_marks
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
	var cl = btn("Close ✕", back)
	cl.name = "CloseBtn"
	head.add_child(cl)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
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
	draw_text(c, Vector2(w - 150, h + 22), "◢ BLOCKSTAR · NET ◣", Color(1.0, 0.76, 0.29, 0.55), 12, false, font_b)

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
	b.skew = Vector2(0.22, 0)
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
	bf.set_border_width_all(1)
	bf.border_width_bottom = 2
	bf.bg_color = Color(0.2, 0.15, 0.04, 1)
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
	th.set_color("font_focus_color", "Button", GOLD)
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
	b.disabled = not enabled
	var _cb1 = func():
		Sfx.play("ui")
		cb.call()
	b.pressed.connect(_cb1)
	if primary:
		var s := StyleBoxFlat.new()
		s.bg_color = Color(0.85, 0.66, 0.12, 1)
		s.set_corner_radius_all(3)
		s.content_margin_left = 12
		s.content_margin_right = 12
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		b.add_theme_stylebox_override("normal", s)
		b.add_theme_color_override("font_color", Color(0.05, 0.04, 0.0))
	return b

func lbl(t:String, sz:int = 18, c:Color = Color(0.92, 0.94, 1.0), wrap:bool = true) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", px(sz))
	l.add_theme_color_override("font_color", c)
	if wrap:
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
	st.bg_color = Color(0.045, 0.07, 0.115, 0.96)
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
		var rl = lbl(right, 17, GOLD, false)
		h.add_child(rl)
	if desc != "":
		v.add_child(rtl("[color=#b8c0cc]%s[/color]" % desc))
	if buttons.size() > 0:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		for b in buttons:
			row.add_child(b)
		v.add_child(row)
	(parent if parent else content).add_child(pc)
	return pc

# ------------------------------------------------------------------ overlay system
func open(k:String, title:String, b:Callable, tabs:Array = []) -> void:
	# menus need a free mouse pointer
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not ov.visible:
		focus_idx = 0
	if k != kind:
		scroll.scroll_vertical = 0
	kind = k
	builder = b
	title_l.text = title.to_upper()
	for c in tabs_box.get_children():
		c.queue_free()
	for t in tabs:
		tabs_box.add_child(t)
	ov.visible = true
	# small menus get a compact window, everything else the full one
	var hw = 300 if k in ["pause", "dead"] else 490
	var hh = 190 if k in ["pause", "dead"] else 340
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
	if f != null and buttons.has(f):
		focus_idx = buttons.find(f)
	for c in content.get_children():
		content.remove_child(c)
		c.queue_free()
	if builder.is_valid():
		builder.call()
	call_deferred("_focus")

func all_buttons() -> Array:
	var out := []
	_collect(content, out)
	_collect(tabs_box, out)
	return out

func _collect(n:Node, out:Array) -> void:
	for c in n.get_children():
		if c is Button and c.visible and not c.disabled:
			out.append(c)
		_collect(c, out)

func _focus() -> void:
	if not ov.visible:
		return
	var b = all_buttons()
	if b.is_empty():
		var cb: Button = panel.find_child("CloseBtn", true, false)
		if cb:
			cb.grab_focus()
		return
	b[clampi(focus_idx, 0, b.size() - 1)].grab_focus()

func close_all() -> void:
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
	if kind == "settings" and main.mode != "title":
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
func pad_nav(dir:Vector2) -> void:
	var bs = all_buttons()
	if bs.is_empty():
		return
	var cur = get_viewport().gui_get_focus_owner()
	if not (cur is Button) or not bs.has(cur):
		bs[0].grab_focus()
		return
	var c0: Vector2 = cur.get_global_rect().get_center()
	var best = null
	var best_s := INF
	for b in bs:
		if b == cur:
			continue
		var d: Vector2 = b.get_global_rect().get_center() - c0
		var along = d.dot(dir)
		if along <= 4.0:
			continue
		var side = absf(d.dot(Vector2(-dir.y, dir.x)))
		var sc = along + side * 2.5
		if sc < best_s:
			best_s = sc
			best = b
	if best == null:
		# wrap around in lists
		var i = bs.find(cur)
		best = bs[(i + (1 if dir.x + dir.y > 0 else -1) + bs.size()) % bs.size()] if absf(dir.y) > 0.5 else null
	if best != null:
		best.grab_focus()
		focus_idx = bs.find(best)
		if scroll and scroll.is_ancestor_of(best):
			scroll.ensure_control_visible(best)
		Sfx.play("tick", 0.3)

var _nav_t := 0.0
func _process(dt:float) -> void:
	hyper_box.visible = hyper_k > 0.01
	if hyper_box.visible:
		hyper_box.queue_redraw()
	if cs_box.visible:
		cs_t += dt
		if crawl_t >= 0.0:
			crawl_t += dt
			if crawl_t > 46.0:
				cs_next()
		cs_box.queue_redraw()
	if not ov.visible or not main.pad.on:
		return
	_nav_t -= dt
	var v := Vector2(main.pad.lx, main.pad.ly)
	if v.length() < 0.55:
		_nav_t = 0.0
		return
	if _nav_t <= 0.0:
		_nav_t = 0.22
		pad_nav(Vector2(signf(v.x), 0) if absf(v.x) > absf(v.y) else Vector2(0, signf(v.y)))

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
	if e is InputEventJoypadButton and e.pressed:
		var dirs = {JOY_BUTTON_DPAD_UP: Vector2.UP, JOY_BUTTON_DPAD_DOWN: Vector2.DOWN, JOY_BUTTON_DPAD_LEFT: Vector2.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2.RIGHT}
		if dirs.has(e.button_index):
			pad_nav(dirs[e.button_index])
			get_viewport().set_input_as_handled()
			return
		if e.button_index == JOY_BUTTON_A:
			var fo = get_viewport().gui_get_focus_owner()
			if fo is Button and fo.visible and not fo.disabled:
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
	if e is InputEventJoypadMotion and kind == "maps" and map_tab == "galaxy":
		if (e.axis == JOY_AXIS_TRIGGER_LEFT or e.axis == JOY_AXIS_TRIGGER_RIGHT) and e.axis_value > 0.6 and not _trig_held:
			_trig_held = true
			cycle_gal(1 if e.axis == JOY_AXIS_TRIGGER_RIGHT else -1)
		elif (e.axis == JOY_AXIS_TRIGGER_LEFT or e.axis == JOY_AXIS_TRIGGER_RIGHT) and e.axis_value < 0.3:
			_trig_held = false
var _trig_held := false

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
		Anim.locomotion(ip, 0.0, 0.0, 0.0, main.game_t)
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
		draw_text(c, Vector2(14, y + 2), "WANTED " + "★".repeat(wn) + "  GUARDS ATTACK ON SIGHT", Color(1.0, 0.35, 0.4), 13, false, font_b)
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
	while toasts.get_child_count() > 5:
		toasts.get_child(0).queue_free()
		toasts.remove_child(toasts.get_child(0))
	var tw = create_tween()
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
func draw_marks(c:Control) -> void:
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
			if cam.is_position_behind(p.pos):
				continue
			var sp2 = cam.unproject_position(p.pos)
			var col = GOLD if k == spc.nav else Color(0.6, 0.8, 1.0)
			var sub: String = "%d settlement%s" % [p.d.st.size(), "" if p.d.st.size() == 1 else "s"] if p.d.st.size() > 0 else D.PT[p.d.type].n
			draw_text(c, sp2 + Vector2(0, -12), "%s · %s" % [p.d.name, D.fd(d * 4.0)], col, 15, true)
			draw_text(c, sp2 + Vector2(0, 6), sub, DIM, 13, true)
		if spc.station != null and not cam.is_position_behind(spc.station.pos):
			var ss = cam.unproject_position(spc.station.pos)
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
			if ms.owner == "e" and ms.decoy == null:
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
		var _ln2 = func(x): return x.owner == "e" and x.decoy == null
		if spc.missiles.any(_ln2):
			draw_text(c, Vector2(ctr.x, vs.y * 0.28), ctl("⚠ MISSILE LOCK · POP FLARES (Q / RB)"), BAD, 22, true)
	elif m in ["foot", "car", "surf"]:
		var sf = main.surf
		var wp = sf.quest_waypoint()
		if wp != null:
			edge_or_mark(c, wp.p + Vector3(0, 2, 0), GOLD, "◆ %s · %s" % [wp.t, D.fd(sf.me_pos().distance_to(wp.p))])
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

func draw_text(c:Control, p:Vector2, t:String, col:Color, sz:int = 15, center:bool = false, f:Font = null) -> void:
	sz = px(sz)
	var ff: Font = f if f != null else font
	var w = ff.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	var pos = p - Vector2(w / 2.0 if center else 0.0, 0)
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
		for ms in spc.missiles:
			if ms.owner == "e" and ms.decoy == null and int(main.game_t * 8) % 2 == 0:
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
		if sf.waypoint != null:
			rmark(c, C, R, prj2.call(sf.waypoint.x, sf.waypoint.z), Color(1, 1, 1), 6, "d", true)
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
func show_title() -> void:
	var b = func():
		content.add_child(lbl("BLOCKSTAR TRADER", 48, GOLD, false))
		content.add_child(lbl("Trade, fight, do good (or very bad) deeds across a voxel galaxy.", 18, DIM))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		if Game.has_save():
			var _ln3 = func(): main.start_game(true)
			row.add_child(btn("Continue", _ln3, true, true))
		var _ln4 = func():
			close_all()
			var go = func(): main.start_game(false)
			intro_crawl(go)
		row.add_child(btn("New game", _ln4, true, not Game.has_save()))
		row.add_child(btn("Settings", open_settings))
		var _ln5 = func(): get_tree().quit()
		row.add_child(btn("Quit", _ln5))
		content.add_child(row)
		sec("How to play")
		content.add_child(rtl("""[color=#d0d4dc]• Press [b]H[/b] (or [b]D-pad up[/b]) any time to see every control for what you're doing.
• Fly between planets, land in cities and explore on foot or in your hover skimmer.
• Buy low, sell high at markets. Ice worlds want food; deserts want water.
• Job givers wear a gold [b]GOOD DEED[/b] or red [b]BAD DEED[/b] sign. Bad deeds pay more, but people (and guards) turn on you.
• Your jobs appear under your status: click one (or select it) to plot a route there.
• Join the Order of the Lumen (good karma) or the Umbral Covenant (bad karma) for a beam-blade power.
• Pirates fire missiles: pop flares with Q / RB. Gold diamonds in space are random events.
• Tailors sell outfits and helmets. Settings has difficulty, volume and look sensitivity.[/color]"""))
	open("title", "", b)
	ov.get_child(0).color = Color(0, 0.01, 0.03, 0.35)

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
				toast("Job dropped.", "w")
				close_all()
			v.add_child(btn("Drop current job", _cb5))
		var _cb6 = func():
			Game.save()
			get_tree().quit()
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
	var R := 190.0
	c.draw_circle(C, R + 30, Color(0.02, 0.03, 0.06, 0.75))
	c.draw_arc(C, R + 30, 0, TAU, 48, Color(1, 0.76, 0.29, 0.8), 2.0)
	for i in n:
		var it: Dictionary = wheel_items[i]
		var a = -PI / 2 + i * TAU / n
		var p = C + Vector2.from_angle(a) * R * 0.72
		var sel = i == wheel_sel
		var col: Color = D.col(it.col)
		if not it.ok:
			col = col.darkened(0.6)
		var box := Rect2(p - Vector2(64, 30), Vector2(128, 60))
		c.draw_rect(box, Color(0.08, 0.12, 0.2, 0.95) if sel else Color(0.04, 0.05, 0.09, 0.9))
		c.draw_rect(box, col if sel else Color(col, 0.5), false, 3.0 if sel else 1.5)
		var words = wrap_text(String(it.n).to_upper(), 12)
		for k in words.size():
			var tw = font.get_string_size(words[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			c.draw_string(font, Vector2(p.x - tw / 2.0, p.y - 6 + k * 18 - (words.size() - 1) * 9), words[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
		if it.has("cost"):
			var ct = "%d" % int(it.cost)
			c.draw_string(font, Vector2(p.x + 40, p.y + 26), ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.6, 0.8, 1.0))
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
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.01, 0.02, 0.06, k * 0.92))
	var t = main.game_t
	var rr := RandomNumberGenerator.new()
	rr.seed = 9
	for i in 220:
		var a = rr.randf() * TAU
		var spd = rr.randf_range(0.5, 1.6)
		var ph = fposmod(rr.randf() + t * spd * 0.9, 1.0)
		var r0 = pow(ph, 2.2) * sz.length() * 0.6
		var r1 = r0 + 30.0 + ph * 260.0 * k
		var d = Vector2.from_angle(a + sin(t * 0.7) * 0.05)
		var col = Color(0.55, 0.85, 1.0, k * ph) if i % 5 else Color(1.0, 1.0, 1.0, k * ph)
		c.draw_line(C + d * r0, C + d * r1, col, 2.0 + ph * 3.0)
	# the tunnel throat
	for i in 6:
		var rad = 30.0 + i * 26.0 + sin(t * 4.0 + i) * 6.0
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
	var lines = wrap_text(shown, int((sz.x - tx - 60) / 12.0))
	for i in lines.size():
		c.draw_string(font, Vector2(tx, pr.position.y + 80 + i * 26), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.92, 0.94, 1.0))
	draw_hint_line(c, "E / A: Continue", Vector2(sz.x - 240, sz.y - bar / 2.0), false, GOLD)

func wrap_text(t:String, cols:int) -> Array:
	var out := []
	var cur := ""
	for w in t.split(" "):
		if (cur + " " + w).length() > cols and cur != "":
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
	cs_port.set_meta("npc", npc_n)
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
	var x = p.x - (total - 26.0) / 2.0 if centered else p.x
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
			w += maxf(26.0, font_b.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 14.0) + 6.0
	return w + font.get_string_size(sg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x

func draw_prompts(c:Control) -> void:
	var vs = c.size
	if prompt_show != "":
		if prompt_small_show:
			draw_hint_line(c, prompt_show, Vector2(vs.x / 2.0, vs.y - 96.0), true, Color(1.0, 0.76, 0.29, 0.8), 16)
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
			note("In menus: D-pad or left stick to move, A to select, B to go back, LB/RB to switch map tabs.")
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
	map.custom_minimum_size = Vector2(600, 460)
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
				gal_sel = best
				render()
	map.gui_input.connect(_cb13)
	h.add_child(map)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(320, 0)
	h.add_child(v)
	content.add_child(h)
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
	gal_sel = list[(i + dir + list.size()) % list.size()]
	render()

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
			draw_text(c, p + Vector2(0, -14), sy.name, Color(0.85, 0.88, 0.95), 12, true)
		for o in objs:
			if int(o.sys) == sy.i:
				draw_text(c, p + Vector2(0, 22), "◆ JOB", GOLD, 12, true)
		if sy.i == gal_sel:
			c.draw_arc(p, 16, 0, TAU, 24, GOLD, 2)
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
			buttons.append(btn("Set course (autopilot)", _cb14, true, true))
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
	v.custom_minimum_size = Vector2(360, 0)
	h.add_child(v)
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
			var b = btn("%s  %s · %s" % [mk.l, mk.t, D.fd(Vector2(mk.x - me.x, mk.z - me.y if false else mk.z - me.z).length())], _cb16)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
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
	note("Click the map to drop your own marker. Gold diamond = your job.")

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
	for mk in sf.city_marks():
		var p = city_px(mk.x, mk.z, sz)
		if mk.k == "door":
			c.draw_circle(p, 10, D.col(mk.c))
			draw_text(c, p + Vector2(0, 5), mk.l, Color(0.05, 0.05, 0.05), 13, true)
		elif mk.k == "giver":
			c.draw_circle(p, 6, GOLD if mk.good else BAD)
			draw_text(c, p + Vector2(0, 4), "!", Color(0.05, 0.05, 0.05), 11, true)
		elif mk.k == "pad":
			c.draw_rect(Rect2(p - Vector2(8, 8), Vector2(16, 16)), Color(1, 0.76, 0.23) if not mk.occ else Color(0.5, 0.45, 0.35))
	var wp = sf.quest_waypoint()
	if wp != null:
		var q = city_px(wp.p.x, wp.p.z, sz)
		c.draw_colored_polygon(PackedVector2Array([q + Vector2(0, -10), q + Vector2(10, 0), q + Vector2(0, 10), q + Vector2(-10, 0)]), GOLD)
	if sf.waypoint != null:
		var q2 = city_px(sf.waypoint.x, sf.waypoint.z, sz)
		c.draw_arc(q2, 8, 0, TAU, 16, Color(1, 1, 1), 2)
	var me: Vector3 = sf.me_pos()
	var mp = city_px(me.x, me.z, sz)
	c.draw_circle(mp, 7, Color(0.4, 1, 0.5))
	draw_text(c, mp + Vector2(0, -12), "YOU", Color(0.4, 1, 0.5), 12, true)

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
func open_shop(k:String, se:Dictionary) -> void:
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
	open(k, titles.get(k, k) + " · " + se.name, b)

func shop_market(se:Dictionary) -> void:
	var s: Dictionary = Game.s
	var room: int = Game.stats().cargo - Game.cargo_used()
	note("Cargo %d / %d · Credits %s. Prices change over time and between planet types." % [Game.cargo_used(), Game.stats().cargo, D.cr(s.credits)])
	for g in D.GOODS:
		var p = Game.price(se, g.id)
		var buy = int(ceil(p * 1.05 * Game.price_mul()))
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
	if s.get("fac", "") == fid:
		content.add_child(lbl("You are a %s of the %s. Jobs done for them: %d." % [Game.rank_name(), f.n, int(s.facjobs)], 18, GOOD))
		note("Power (Q / RB): %s: %s" % [f.power, f.pd])
		note("Job givers in faction cities sometimes offer faction jobs that pay 60% more and raise your rank.")
		var _cb31 = func():
			s.fac = ""
			toast("You left the " + f.n, "w")
			render()
		content.add_child(btn("Leave the faction", _cb31))
	elif s.get("fac", "") != "":
		content.add_child(lbl("You already serve the %s. They will not have you here." % D.FAC[s.fac].n, 18, BAD))
	else:
		var need: int = f.need
		var ok: bool = (s.karma >= need) if need > 0 else (s.karma <= need)
		content.add_child(lbl("To join you need karma %s%d (yours: %+d)." % [">= " if need > 0 else "<= ", need, int(s.karma)], 18, GOLD))
		var _cb32 = func():
			s.fac = fid
			s.weap.blade = true
			s.blade_col = f.col
			s.eq = "blade"
			if main.surf.me:
				main.surf.equip("blade")
			Sfx.play("quest")
			close_all()
			cutscene_join(fid)
		content.add_child(btn("Join the " + f.n, _cb32, ok, true))
		note("Joining gives you a %s beam blade and a faction power: %s." % ["cyan" if fid == "lumen" else "red", f.pd])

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
				main.surf.respawn_car()
				Sfx.play("door")
				render()
			bb.append(btn("Ride this" if s.get("skim", "drifter") != id else "Riding", _use, s.get("skim", "drifter") != id, true))
		else:
			var pr = int(int(k.p) * Game.price_mul())
			var _buy = func():
				s.credits -= pr
				if not s.has("skims"):
					s.skims = {}
				s.skims[kid] = true
				s.skim = kid
				main.surf.respawn_car()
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
	preview_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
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
	var tr := TextureRect.new()
	tr.texture = preview_vp.get_texture()
	tr.custom_minimum_size = Vector2(260, 380)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(tr)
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
		card(o.n + (" ✓" if s.look.b == k else ""), "Owned" if owned else D.cr(int(o.p * Game.price_mul())), o.d, [btn("Preview", _cb34)])
	sec("Helmets and hats")
	for k in Vox.HELMS:
		var o2: Dictionary = Vox.HELMS[k]
		var kk2: String = k
		var owned2: bool = s.ward.get(k, false)
		var _cb35 = func():
			preview_look.h = kk2
			render()
		card(o2.n + (" ✓" if s.look.h == k else ""), "Owned" if owned2 else D.cr(int(o2.p * Game.price_mul())), o2.d, [btn("Preview", _cb35)])
