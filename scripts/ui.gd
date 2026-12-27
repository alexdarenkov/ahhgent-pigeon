extends CanvasLayer

const INK := Color("121b30")
const GOLD := Color("ffca47")
const PAPER := Color("fff7e7")
const LIGHT := Color("b9c9dd")
const RED := Color("ff796a")
var game
var graphics_buttons: Array[Button] = []
var quality_notice: Label
var notice_left := 0.0
var menu: Control
var hud: Control
var pause_panel: Control
var help: Control
var host: Button
var join: Button
var address: LineEdit
var port: LineEdit
var note: Label
var table: Label
var status: Label
var sidearm: Label
var hint: Label
var result: Label
var feedback_time := 0.0
var bold := SystemFont.new()
var title_font := SystemFont.new()

func setup(main: Node) -> void:
	game = main
	bold.font_names = PackedStringArray(["Arial", "DejaVu Sans", "Liberation Sans"])
	bold.font_weight = 700
	title_font.font_names = PackedStringArray(["Arial Black", "DejaVu Sans", "Arial"])
	title_font.font_weight = 900
	title_font.font_stretch = 95
	menu = layer()
	build_menu()
	hud = layer()
	build_hud()
	pause_panel = layer()
	build_pause()
	help = layer()
	build_help()
	reset("")

func layer() -> Control:
	var root := Control.new()
	root.size = Vector2(1280, 720)
	add_child(root)
	return root

func style(bg: Color, border := Color.TRANSPARENT, radius := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(2)
	s.content_margin_left = 16
	s.content_margin_right = 16
	return s

func panel(parent: Control, rect: Rect2, color: Color) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", style(color))
	parent.add_child(p)
	return p

func label(parent: Node, txt: String, x: int, y: int, size: int, color := PAPER, width := 0) -> Label:
	var l := Label.new()
	l.position = Vector2(x, y)
	l.text = txt
	l.add_theme_font_override("font", bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if width:
		l.size.x = width
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l

func button(parent: Control, txt: String, rect: Rect2, primary := false) -> Button:
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.text = txt
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", bold)
	b.add_theme_font_size_override("font_size", 21)
	var bg := GOLD if primary else Color("2c3d59")
	var fg := INK if primary else PAPER
	for state in ["normal", "hover", "pressed", "disabled"]:
		var fill := bg
		if state == "hover":
			fill = bg.lightened(0.14)
		if state == "pressed" or state == "disabled":
			fill = bg.darkened(0.23)
		b.add_theme_stylebox_override(state, style(fill))
		b.add_theme_color_override("font_" + state + "_color", fg)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	parent.add_child(b)
	return b

func field(txt: String, x: int, width: int) -> LineEdit:
	var f := LineEdit.new()
	f.position = Vector2(x, 405)
	f.size = Vector2(width, 54)
	f.text = txt
	f.max_length = 5 if width < 150 else 45
	f.add_theme_font_size_override("font_size", 20)
	f.add_theme_color_override("font_color", PAPER)
	f.add_theme_stylebox_override("normal", style(Color("1b2941"), Color("394964")))
	f.add_theme_stylebox_override("focus", style(Color("1b2941"), GOLD))
	f.text_submitted.connect(func(_s): connect_game(false))
	menu.add_child(f)
	return f

func quality_button(parent: Control, rect: Rect2) -> void:
	var b := button(parent, "", rect)
	b.add_theme_font_size_override("font_size", 17)
	b.pressed.connect(game.cycle_quality)
	graphics_buttons.append(b)

func graphics_text(mode: String) -> void:
	for b in graphics_buttons:
		b.text = "Графика   ·   " + mode + "   F3"
	quality_notice.text = "Графика   ·   " + mode
	notice_left = 1.6 if game.active and not game.paused_input else 0.0
	quality_notice.visible = notice_left > 0

func build_menu() -> void:
	menu.draw.connect(draw_menu)
	label(menu, "СЕТЕВАЯ ИГРА     /     2–8 ИГРОКОВ     /     v%s" % ProjectSettings.get_setting("application/config/version"), 106, 72, 15, GOLD)
	var wordmark := Node2D.new()
	wordmark.position = Vector2(81, 94)
	wordmark.skew = 0.117
	menu.add_child(wordmark)
	for i in 2:
		var logo := label(wordmark, ["АГЕНТ","КЛЮВ"][i], 0, i * 88, 98, [PAPER, GOLD][i])
		logo.add_theme_font_override("font", title_font)
		logo.add_theme_color_override("font_outline_color", [PAPER, GOLD][i])
		logo.add_theme_constant_override("outline_size", 4)
	label(menu, "Затеряйся в стае. Вычисли агентов.", 70, 312, 19, LIGHT)
	label(menu, "IP ХОСТА", 70, 378, 15, LIGHT)
	label(menu, "ПОРТ", 337, 378, 15, LIGHT)
	address = field("127.0.0.1", 70, 251)
	port = field("7777", 337, 105)
	host = button(menu, "Host", Rect2(70, 480, 178, 58), true)
	join = button(menu, "Join", Rect2(264, 480, 178, 58))
	host.pressed.connect(connect_game.bind(true))
	join.pressed.connect(connect_game.bind(false))
	note = label(menu, "", 70, 556, 16, RED)
	note.size.x = 380
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var guide := button(menu, "Как играть", Rect2(44, 620, 145, 48))
	guide.flat = true
	quality_button(menu, Rect2(202,622,240,44))
	guide.add_theme_font_size_override("font_size", 17)
	guide.add_theme_color_override("font_color", LIGHT)
	guide.add_theme_color_override("font_hover_color", GOLD)
	guide.pressed.connect(func(): help.show())
	var rec := label(menu, "REC", 1171, 51, 16)
	rec.add_theme_color_override("font_shadow_color", Color("684035"))
	rec.add_theme_constant_override("shadow_offset_y", 1)

func draw_menu() -> void:
	menu.draw_colored_polygon(PackedVector2Array([Vector2.ZERO,Vector2(565,0),Vector2(503,720),Vector2(0,720)]),INK)
	menu.draw_line(Vector2(565,0),Vector2(503,720),GOLD,5,true)
	menu.draw_line(Vector2(70,599),Vector2(442,599),Color("30405a"),1)
	cross(menu, Vector2(83,81), 12, GOLD)
	menu.draw_rect(Rect2(1136,45,88,33),Color("141d36df"))
	menu.draw_circle(Vector2(1156,61),6,Color("fc5045"))
	for x in [-1,1]:
		for y in [-1,1]:
			var corner := Vector2(911 + 331*x, 360 + 322*y)
			if x < 0:
				corner.x += 26
			menu.draw_polyline(PackedVector2Array([corner-Vector2(0,34*y),corner,corner-Vector2(34*x,0)]),PAPER,3,true)

func cross(parent: Control, at: Vector2, radius: float, color: Color) -> void:
	parent.draw_arc(at,radius,0,TAU,40,color,2,true)
	for i in 4:
		var dir := Vector2.RIGHT.rotated(i * PI/2)
		parent.draw_line(at+dir*(radius-4),at+dir*(radius+5),color,2,true)
	parent.draw_circle(at,2,color)

func build_hud() -> void:
	hud.draw.connect(func():
		cross(hud, Vector2(640,360), 11, Color("172239a0"))
		cross(hud, Vector2(640,360), 9, PAPER))
	var board := panel(hud, Rect2(24,24,218,92), Color("131b30e6"))
	label(board, "СЧЁТ", 18, 12, 15, GOLD)
	table = label(board, "", 18, 37, 17)
	hint = label(panel(hud, Rect2(190,647,900,48), Color("131b30df")), "", 0, 13, 17, PAPER, 900)
	sidearm = label(panel(hud, Rect2(1006,24,250,46), Color("131b30e6")), "", 0, 12, 17, GOLD, 250)
	status = label(hud, "", 320, 56, 25, GOLD, 640)
	result = label(hud, "", 400, 394, 23, GOLD, 480)
	quality_notice = label(hud, "", 320, 95, 19, GOLD, 640)
	for item in [result, status, quality_notice]:
		item.add_theme_color_override("font_outline_color", INK)
		item.add_theme_constant_override("outline_size", 7)

func build_pause() -> void:
	panel(pause_panel,Rect2(-12,-12,1304,744), Color("0b152896"))
	var p := panel(pause_panel,Rect2(418,158,444,404),INK)
	label(p,"Меню",0,35,32,PAPER,444)
	label(p,"Матч продолжается",0,84,17,LIGHT,444)
	button(p,"Продолжить",Rect2(42,137,360,52),true).pressed.connect(game.set_pause.bind(false))
	button(p,"Как играть",Rect2(42,201,360,46)).pressed.connect(func(): help.show())
	quality_button(p, Rect2(42,260,360,46))
	button(p,"Выйти в лобби",Rect2(42,319,360,46)).pressed.connect(game.leave)

func build_help() -> void:
	panel(help,Rect2(-12,-12,1304,744),Color("091125b4"))
	var box := panel(help,Rect2(297,100,686,520),INK)
	label(box,"Как играть",40,30,32,GOLD)
	label(box,"Host создаёт матч. Join подключается по IP хоста.\nСреди 20 обычных голубей прячутся другие игроки.",41,91,19)
	for i in 5:
		var y := 150 + 30 * i
		label(box, ["WASD", "E", "ПКМ", "C / Ctrl", "1"][i], 41, y, 19, GOLD)
		label(box, ["Движение", "Клевать", "Взять / убрать", "Перекат", "Glock 18"][i], 132, y, 19, LIGHT)
		label(box, ["Мышь", "Space", "ЛКМ", "Q", "2"][i], 353, y, 19, GOLD)
		label(box, ["Обзор", "Полёт при удержании", "Выстрел", "К стене / от стены", "USP-S"][i], 444, y, 19, LIGHT)
	label(box,"Убей агента и получи очко. Он вернётся через 3 с.\nЗа попадание в бота — красный контур и замедление на 3 с.\nТолько агенты делают перекат и прижимаются к стене.",41,313,18)
	button(box,"Понятно",Rect2(40,418,606,58),true).pressed.connect(help.hide)

func connect_game(server: bool) -> void:
	if not port.text.is_valid_int():
		message("Введите номер порта")
		return
	game.start(server, address.text.strip_edges(), port.text.to_int())

func message(msg: String) -> void:
	note.text = msg
	note.add_theme_color_override("font_color", RED)

func wait_for_host() -> void:
	host.disabled = true
	join.disabled = true
	note.add_theme_color_override("font_color", GOLD)
	note.text = "Подключение…   Esc — отмена"

func reset(msg: String) -> void:
	host.disabled = false
	join.disabled = false
	menu.show()
	help.hide()
	hud.hide()
	pause_panel.hide()
	message(msg)

func enter() -> void:
	menu.hide()
	help.hide()
	hud.show()
	feedback_time = 0
	result.text = ""
	status.text = ""

func feedback(hit: int) -> void:
	result.text = "АГЕНТ  +1" if hit == 1 else ("ЭТО БОТ!" if hit == -1 else "ПРОМАХ")
	feedback_time = 0.8
	result.show()

func update_hud(bird: Node, actors: Node, elapsed: float) -> void:
	var scores := []
	for other in actors.get_children():
		if other.is_player:
			scores.append("Агент %02d     %02d%s" % [other.slot, other.score, "   · вы" if other == bird else ""])
	scores.sort()
	table.text = "\n".join(scores)
	table.get_parent().size.y = 57 + 24 * scores.size()
	var secs := "%.1f с" % (bird.state_time if bird.is_pecking else bird.status_time)
	status.text = ""
	if bird.dead:
		status.text = "Возвращение через " + secs
	elif bird.is_exposed:
		status.text = "Вас раскрыли!  −65% скорости    " + secs
	elif bird.is_pecking:
		status.text = "Клевание  " + secs
	sidearm.text = ("[1]  Glock 18      2   USP-S" if bird.weapon_id == 0 else "1   Glock 18      [2]  USP-S")
	sidearm.modulate = GOLD if bird.has_weapon else LIGHT
	if bird.state == bird.State.COVER:
		hint.text = "A / D    Вдоль стены       S / Q    Отойти       ПКМ    Оружие       ЛКМ    Выстрел       Esc    Меню"
	elif bird.has_weapon:
		hint.text = "ЛКМ   Выстрел        ПКМ   Спрятать        C   Перекат        Q   Укрытие        Space   Полёт        Esc   Меню"
	else:
		hint.text = "WASD   Ходьба      E   Клевать      C   Перекат      Q   Укрытие      Space   Полёт      ПКМ   Оружие      Esc   Меню"
	feedback_time -= elapsed
	notice_left -= elapsed
	quality_notice.visible = notice_left > 0
	result.visible = feedback_time > 0.0
