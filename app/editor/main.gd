## 척추뼈 (Chuckchu) main window: owns the rig data, history, selection and all panels.
extends Control

const Chuckchu = preload("res://core/chuckchu.gd")
const Builder = preload("res://core/chuckchu_builder.gd")
const RigEdit = preload("res://editor/rig_edit.gd")
const MeshTools = preload("res://editor/mesh_tools.gd")
const Overlay = preload("res://editor/canvas_overlay.gd")
const Timeline = preload("res://editor/timeline.gd")
const OrderList = preload("res://editor/order_list.gd")
const Inspector = preload("res://editor/inspector.gd")
const Baker = preload("res://editor/baker.gd")
const Ui = preload("res://editor/ui_theme.gd")
const Cli = preload("res://editor/cli.gd")
const AsepriteReader = preload("res://editor/aseprite.gd")
const AsepritePicker = preload("res://editor/aseprite_picker.gd")
const EngineExport = preload("res://editor/engine_export.gd")
const Jiggle = preload("res://editor/jiggle.gd")
const Lighting = preload("res://editor/lighting.gd")

enum Tool { ROTATE, MOVE, SCALE, BONE, IK, WEIGHT }
const TOOL_INFO := [
	["회전", "본을 클릭해 고르고 드래그해 회전합니다. Shift: 15도 단위"],
	["이동", "드래그해서 옮깁니다 (1px 단위). Shift: 자유 이동"],
	["크기", "드래그해서 크기를 바꿉니다. Ctrl+드래그: 끄는 방향의 한 축만 (본 방향 X / 수직 Y)"],
	["본 만들기", "드래그해서 본을 만듭니다. 고른 본의 자식이 되고, 만든 뒤 바로 이어 그리면 사슬처럼 연결됩니다"],
	["IK", "본을 드래그하면 부모 본과 함께 따라옵니다 (팔·다리 포즈 잡기)"],
	["웨이트", "메시 슬롯을 고른 뒤 칠합니다. Shift: 빼기. 오른쪽에서 칠할 본을 고르세요"],
]
const TOOL_KEYS := ["R", "G", "S", "B", "K", "W"]
const TOOL_ICONS := ["rotate", "move", "scale", "bone", "ik", "weight"]
## Project files: saved as .chuckchu; older .pxb files still open (same JSON format).
const EXT := "chuckchu"
const ZOOMS := [1.0, 2.0, 3.0, 4.0, 6.0, 8.0, 12.0, 16.0, 24.0, 32.0]

# ---- data
var rig: Dictionary = Chuckchu.new_rig()
var project_path := ""
var images := {}       # image name -> Image
var textures := {}     # image name -> ImageTexture
var dirty := false
var history: Array = []
var hist_index := -1

# ---- editor state
var mode := "setup"
var tool: int = Tool.ROTATE
var sel_type := ""     # "", "bone", "slot"
var sel_name := ""
var mirror_axis := "center"  # 좌우 대칭 line: "center" (X = 0) or "parent" (through the parent bone)
var anim_name := ""
var time := 0.0
var playing := false
var onion := false
var show_grid := true
var jiggle_preview := true  # 흔들림 bones move by themselves while playing (not baked yet)
var anim_jiggle: CheckBox
var _jsim = null            # Jiggle.Sim while playing
var _jsim_acc := 0.0
var show_axis := true        # 격자 right-click: X·Y lines through the origin
var show_light_icon := true  # 격자 right-click: light gizmo outside 빛 mode
var grid_menu: PopupMenu
var show_bones := true
var new_key_interp := "linear"
var paint_bone := ""
var brush_radius := 6.0
var brush_strength := 0.3
var mesh_grid := 4
var key_clip: Array = []  # copied keys: [{kind, item, prop, df (frames from the first), key}]

# ---- evaluated each refresh
var pose: Dictionary = {}
var pose_g: Dictionary = {}
var rest_g: Dictionary = {}

# ---- nodes
var viewport: SubViewport
var camera: Camera2D
var rig_holder: Node2D
var builder
var ghosts: Array = []
var overlay
var timeline
var inspector
var tree: Tree
var order_list
var anim_option: OptionButton
var anim_len: SpinBox
var anim_loop: CheckBox
var anim_stepped: CheckBox
var interp_option: OptionButton
var play_button: Button
var frame_label: Label
var status_label: Label
var zoom_label: Label
var mode_buttons := {}
var tool_buttons := {}
var anim_bar: Control
var tl_box: Control
var empty_hint: Control
var onion_check: Button
var hint_label: Label
var left_tab_buttons := {}
var tree_page: Control
var order_page: Control
var active_picker  # open Aseprite layer picker (for tests)
var lighting
var light_check: Button
var file_label: Label
var dirty_dot: Label
var count_label: Label
var view_menu: MenuButton
var color_menu: PopupMenu
var tree_bg: Control
var order_hint: Label
const ORDER_HINT_SETUP := "위에 있을수록 앞에 그려져요. 끌어서 옮길 수 있어요."
const ORDER_HINT_ANIM := "움직이기: 순서를 바꾸면 이 프레임에 '그리기 순서' 키가 생겨요. 다음 순서 키까지 유지돼요."
var preview_check: CheckBox
var tree_preview := false  # outline shows a small picture of each part (settings.cfg [ui] outline_preview)
var _thumb_cache := {}  # image name -> [source Image, thumbnail texture]
const THUMB := 20
var recent_box: VBoxContainer
var recent_menu: PopupMenu
var _no_recent := "--script" in OS.get_cmdline_args()  # tests leave the user's list alone
var hidden_items := {}  # "bone:name" / "slot:name" -> true; editor-only, not in undo history
var locked_items := {}  # same keys; locked items ignore canvas clicks/drags in setup mode (editor-only)
var _commit_timer: Timer
var grid_chip: Button
var snap_chip: Button
## Moving with the mouse lands on whole pixels (parts on half pixels, so odd-sized pictures still
## sit on the grid). Shift flips it for one drag. settings.cfg [ui] pixel_snap.
var pixel_snap := true
var bones_chip: Button
var _ui_lock := false


func _ready() -> void:
	var cli_args := OS.get_cmdline_user_args()
	if cli_args.size() > 0 and cli_args[0] in Cli.COMMANDS:
		_run_cli.call_deferred(cli_args)
		return
	Ui.load_saved()
	_reset_recent_if_new_build()
	theme = _make_theme()
	get_tree().set_auto_accept_quit(false)
	get_window().files_dropped.connect(_on_files_dropped)
	lighting = Lighting.new()
	lighting.main = self
	add_child(lighting)
	_build_ui()
	new_project()
	var watch := Timer.new()
	watch.wait_time = 1.0
	watch.autostart = true
	watch.timeout.connect(check_sources)
	add_child(watch)
	var args := OS.get_cmdline_user_args()
	var idx := args.find("--autotest")
	var aidx := args.find("--asetest")
	var lidx := args.find("--lighttest")
	if lidx >= 0 and lidx + 2 < args.size():
		_lighttest.call_deferred(args[lidx + 1], args[lidx + 2])
		return
	var ridx := args.find("--reloadtest")
	if ridx >= 0 and ridx + 4 < args.size():
		_reloadtest.call_deferred(args[ridx + 1], args[ridx + 2], args[ridx + 3], args[ridx + 4])
	elif aidx >= 0 and aidx + 2 < args.size():
		_asetest.call_deferred(args[aidx + 1], args[aidx + 2])
	elif idx >= 0 and idx + 1 < args.size():
		_autotest.call_deferred(args[idx + 1], args[idx + 2] if idx + 2 < args.size() else "")
	elif args.size() > 0 and is_project_file(args[0]):
		open_path(args[0])


func _run_cli(args: PackedStringArray) -> void:
	OS.low_processor_usage_mode = false  # otherwise nothing is drawn and render would wait forever
	var cli = Cli.new()
	add_child(cli)
	var code: int = await cli.run(self, args)
	get_tree().quit(code)


func _make_theme() -> Theme:
	return Ui.make()


## Switches the colour theme (보기 > 색 테마) and remembers it for next time.
func set_ui_theme(n: String) -> void:
	Ui.use(n)
	Ui.save_choice()
	theme = Ui.make()
	_sync_theme_menu()
	rebuild()


func _sync_theme_menu() -> void:
	if view_menu == null:
		return
	var pm := view_menu.get_popup()
	for i in Ui.ORDER.size():
		var idx := pm.get_item_index(100 + i)
		if idx >= 0:
			pm.set_item_checked(idx, Ui.ORDER[i] == Ui.current)


# ================================================================ UI

func _btn(text: String, cb: Callable, tip: String = "", variation: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	if variation != "":
		b.theme_type_variation = variation
	b.pressed.connect(cb)
	return b


func _icon_btn(icon_name: String, cb: Callable, tip: String, variation: String = "IconButton") -> Button:
	var b := _btn("", cb, tip, variation)
	b.icon = Ui.ico(icon_name, 16)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(28, 28)
	return b


func _chip(text: String, icon_name: String, on: bool, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = Ui.ico(icon_name, 14)
	b.toggle_mode = true
	b.button_pressed = on
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.theme_type_variation = "ChipButton"
	b.toggled.connect(cb)
	return b


func _label(text: String, variation: String = "") -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	return l


func _card() -> PanelContainer:
	var c := PanelContainer.new()
	c.theme_type_variation = "Card"
	return c


func _panel(variation: String = "PanelBox") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	return p


## A panel's top strip (tabs, tool toggles). Returns the row to fill.
func _header(parent: Control, height: float = 34.0) -> HBoxContainer:
	var bar := _panel("HeaderBar")
	bar.custom_minimum_size = Vector2(0, height)
	parent.add_child(bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 2)
	bar.add_child(hb)
	return hb


func _margin(child: Control, px: int, py: int = -1) -> MarginContainer:
	var m := MarginContainer.new()
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, px)
	for side in ["top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, px if py < 0 else py)
	m.add_child(child)
	return m


func _spacer() -> Control:
	var s := Control.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s


func _vsep() -> VSeparator:
	return VSeparator.new()


func _check(text: String, on: bool, tip: String, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_NONE
	c.tooltip_text = tip
	c.toggled.connect(cb)
	return c


func _segmented(items: Array, group: ButtonGroup, store: Dictionary, variation: String = "SegButton") -> Control:
	## items: [[key, text, tooltip, callable], ...]
	var track := PanelContainer.new()
	track.theme_type_variation = "SegTrack" if variation == "SegButton" else ""
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 2)
	track.add_child(hb)
	for it in items:
		var b := _btn(it[1], it[3], it[2], variation)
		b.toggle_mode = true
		b.button_group = group
		store[it[0]] = b
		hb.add_child(b)
	return track


## Menu-bar style button. items: [text, id, accelerator] or [] for a separator.
func _menu(text: String, items: Array, cb: Callable) -> MenuButton:
	var mb := MenuButton.new()
	mb.text = text
	mb.flat = false
	mb.switch_on_hover = true
	mb.focus_mode = Control.FOCUS_NONE
	mb.theme_type_variation = "MenuItem"
	mb.set_disable_shortcuts(true)  # shortcuts are handled in _unhandled_key_input; accelerators are only shown
	var pm := mb.get_popup()
	for it in items:
		if it.is_empty():
			pm.add_separator()
		else:
			pm.add_item(it[0], it[1], it[2] if it.size() > 2 else 0)
	pm.id_pressed.connect(cb)
	return mb


func _set_left_tab(tab: String) -> void:
	tree_page.visible = tab == "tree"
	order_page.visible = tab == "order"
	if preview_check != null:
		preview_check.visible = tab == "tree"
	for k in left_tab_buttons:
		left_tab_buttons[k].set_pressed_no_signal(k == tab)


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := _panel("AppBg")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	bg.add_child(vb)

	# ---- top bar: menus · file · mode switch · actions
	var top_bar := _panel("TopBar")
	top_bar.custom_minimum_size = Vector2(0, 42)
	vb.add_child(top_bar)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	top_bar.add_child(top)
	var ctrl := KEY_MASK_CTRL
	var file_menu := _menu("파일", [["새로 만들기", 0, ctrl | KEY_N], ["열기...", 1, ctrl | KEY_O]], _on_file_menu)
	var file_pm := file_menu.get_popup()
	recent_menu = PopupMenu.new()
	recent_menu.id_pressed.connect(_on_recent_menu)
	file_pm.add_submenu_node_item("최근 파일", recent_menu)
	for it in [["저장", 2, ctrl | KEY_S], ["다른 이름으로 저장...", 3], [],
			["이미지 불러오기 (PNG / SVG / Aseprite)...", 4], ["폴더째 불러오기...", 5], [],
			["Unity / Godot 프로젝트로 내보내기...", 6], ["스프라이트시트 PNG로 굽기...", 7]]:
		if it.is_empty():
			file_pm.add_separator()
		else:
			file_pm.add_item(it[0], it[1], it[2] if it.size() > 2 else 0)
	file_pm.about_to_popup.connect(_refresh_recent)
	top.add_child(file_menu)
	top.add_child(_menu("편집", [
		["되돌리기", 20, ctrl | KEY_Z], ["다시 하기", 21, ctrl | KEY_Y], [],
		["키 복사 (선택한 키, 없으면 이 프레임)", 22, ctrl | KEY_C], ["붙여넣기 (재생 위치에)", 23, ctrl | KEY_V], [],
		["고른 것 지우기", 24, KEY_DELETE], ["선택 해제", 25, KEY_ESCAPE],
	], _on_file_menu))
	view_menu = _menu("보기", [["화면 맞춤", 30, KEY_F], ["본 보이기 / 숨기기", 31, KEY_H], ["어니언 스킨", 32, KEY_O]], _on_file_menu)
	var vpm := view_menu.get_popup()
	vpm.add_separator("색 테마")
	for i in Ui.ORDER.size():
		vpm.add_radio_check_item(Ui.NAMES[Ui.ORDER[i]], 100 + i)
	top.add_child(view_menu)
	_sync_theme_menu()
	top.add_child(_menu("도움말", [["설명서 열기 (웹 브라우저)", 40, KEY_F1]], _on_file_menu))
	top.add_child(_vsep())
	file_label = _label("", "SubLabel")
	top.add_child(file_label)
	dirty_dot = _label("●", "KeyLabel")
	dirty_dot.tooltip_text = "저장하지 않은 변경이 있어요"
	dirty_dot.mouse_filter = Control.MOUSE_FILTER_STOP
	top.add_child(dirty_dot)
	top.add_child(_spacer())
	top.add_child(_segmented([
		["setup", "조립", "이미지와 뼈대를 배치합니다 (Tab)", set_mode.bind("setup")],
		["animate", "움직이기", "프레임마다 포즈를 잡아 애니메이션을 만듭니다 (Tab)", set_mode.bind("animate")],
		["light", "빛", "노멀맵을 만들고 조명을 비춰 봅니다 (Tab)", set_mode.bind("light")],
	], ButtonGroup.new(), mode_buttons))
	top.add_child(_spacer())
	top.add_child(_icon_btn("undo", undo, "되돌리기 (Ctrl+Z)"))
	top.add_child(_icon_btn("redo", redo, "다시 하기 (Ctrl+Y)"))
	top.add_child(_vsep())
	var add_img := _btn("이미지 추가", func(): _ask_import_images(""), "PNG·SVG 파츠나 Aseprite 파일을 불러옵니다. 창에 끌어다 놓아도 됩니다.")
	add_img.icon = Ui.ico("plus", 14)
	top.add_child(add_img)
	var export_menu := MenuButton.new()
	export_menu.text = "내보내기"
	export_menu.icon = Ui.ico("export", 14)
	export_menu.flat = false
	export_menu.focus_mode = Control.FOCUS_NONE
	export_menu.theme_type_variation = "Button"
	var em := export_menu.get_popup()
	em.add_item("Unity / Godot 프로젝트로 내보내기...", 6)
	em.add_item("스프라이트시트 PNG로 굽기...", 7)
	em.id_pressed.connect(_on_file_menu)
	top.add_child(export_menu)
	var save_btn := _btn("저장", save, "Ctrl+S", "PrimaryButton")
	save_btn.custom_minimum_size = Vector2(64, 0)
	top.add_child(save_btn)

	# ---- body: tool rail | outline | canvas + timeline | properties
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 1)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(body)

	var rail_panel := _panel()
	rail_panel.custom_minimum_size = Vector2(44, 0)
	body.add_child(rail_panel)
	var rail := VBoxContainer.new()
	rail.add_theme_constant_override("separation", 2)
	rail_panel.add_child(_margin(rail, 6, 8))
	var tool_group := ButtonGroup.new()
	for i in TOOL_INFO.size():
		var b := _btn("", set_tool.bind(i), "%s  (%s)\n%s" % [TOOL_INFO[i][0], TOOL_KEYS[i], TOOL_INFO[i][1]], "ToolButton")
		b.icon = Ui.ico(TOOL_ICONS[i], 18)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(32, 32)
		b.toggle_mode = true
		b.button_group = tool_group
		tool_buttons[i] = b
		rail.add_child(b)
		if i == 2:
			rail.add_child(HSeparator.new())

	var hs := HSplitContainer.new()
	hs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(hs)

	# outline (bones and images)
	var left_card := _panel()
	left_card.custom_minimum_size = Vector2(220, 0)
	hs.add_child(left_card)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left_card.add_child(left)
	var tabs_row := _header(left)
	tabs_row.add_child(_segmented([
		["tree", "구성", "본과 이미지의 부모-자식 구조", _set_left_tab.bind("tree")],
		["order", "그리기 순서", "이미지가 겹치는 앞뒤 순서", _set_left_tab.bind("order")],
	], ButtonGroup.new(), left_tab_buttons, "TabButton"))
	var tabs_gap := Control.new()
	tabs_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs_row.add_child(tabs_gap)
	var pcf := ConfigFile.new()
	pcf.load(Ui.SETTINGS_PATH)
	tree_preview = bool(pcf.get_value("ui", "outline_preview", false))
	preview_check = _check("미리보기", tree_preview, "이름 옆에 파츠 그림을 작게 보여줘요", set_tree_preview)
	preview_check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tabs_row.add_child(preview_check)

	tree = Tree.new()
	tree.hide_root = true
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.item_selected.connect(_on_tree_selected)
	tree.tooltip_text = "우클릭: 이름 바꾸기 · 지우기 · 색 넣기\n더블클릭 또는 F2: 이름 바꾸기\n끌어다 놓기: 다른 본 아래로 옮기기 (조립 모드)"
	tree.gui_input.connect(_on_tree_input)
	tree.button_clicked.connect(_on_tree_button)
	tree.item_activated.connect(func():
		var sel := tree.get_selected()
		if sel != null:
			var smd: Dictionary = sel.get_metadata(0)
			begin_rename.call_deferred(smd["type"], smd["name"]))
	tree.item_edited.connect(_on_tree_edited)
	tree.set_drag_forwarding(_tree_get_drag, _tree_can_drop, _tree_drop)
	# the folding arrows are drawn by tree_bg (white on coloured rows); keep the theme's slot empty
	var no_arrow := Ui.icon(12, [])
	for nm in ["arrow", "arrow_collapsed", "arrow_collapsed_mirrored"]:
		tree.add_theme_icon_override(nm, no_arrow)
	color_menu = PopupMenu.new()
	color_menu.id_pressed.connect(_on_color_menu)
	add_child(color_menu)
	# layer behind the tree: row colours, colour stripes, row lines and arrows
	tree_bg = Control.new()
	tree_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tree_bg.draw.connect(_draw_tree_rows)
	tree.draw.connect(tree_bg.queue_redraw)
	_apply_preview_style()
	tree_page = _margin(tree_bg, 4)
	tree_page.add_child(tree)
	tree_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(tree_page)

	var order_box := VBoxContainer.new()
	order_box.add_theme_constant_override("separation", 8)
	order_page = _margin(order_box, 8)
	order_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(order_page)
	order_hint = _label(ORDER_HINT_SETUP, "SubLabel")
	order_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	order_hint.custom_minimum_size = Vector2(80, 0)
	order_box.add_child(order_hint)
	var order_scroll := ScrollContainer.new()
	order_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	order_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	order_box.add_child(order_scroll)
	order_list = OrderList.new()
	order_list.main = self
	order_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	order_scroll.add_child(order_list)
	var ob := HBoxContainer.new()
	var up := _btn("앞으로", func(): _move_selected_slot(1))
	up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var dn := _btn("뒤로", func(): _move_selected_slot(-1))
	dn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.add_child(up)
	ob.add_child(dn)
	order_box.add_child(ob)
	_set_left_tab("tree")

	var hs2 := HSplitContainer.new()
	hs2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hs.add_child(hs2)
	var center := VSplitContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hs2.add_child(center)

	# canvas
	var stage_panel := _panel()
	stage_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(stage_panel)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 0)
	stage_panel.add_child(sv)
	var stage_bar := _header(sv)
	grid_chip = _chip("격자", "grid", true, "픽셀 격자 (확대했을 때)
우클릭: X·Y 축선 / 빛 아이콘 표시", func(v): show_grid = v; overlay.queue_redraw())
	var vcf := ConfigFile.new()
	vcf.load(Ui.SETTINGS_PATH)
	show_axis = bool(vcf.get_value("view", "axis", true))
	show_light_icon = bool(vcf.get_value("view", "light_icon", true))
	grid_menu = PopupMenu.new()
	grid_menu.add_check_item("X·Y 축선 (원점 십자선)", 0)
	grid_menu.add_check_item("빛 아이콘 (빛 모드에선 항상 보여요)", 1)
	grid_menu.id_pressed.connect(_on_grid_menu)
	add_child(grid_menu)
	grid_chip.gui_input.connect(func(e):
		var mb := e as InputEventMouseButton
		if mb != null and mb.button_index == MOUSE_BUTTON_RIGHT and not mb.pressed:
			grid_menu.set_item_checked(0, show_axis)
			grid_menu.set_item_checked(1, show_light_icon)
			grid_menu.position = Vector2i(grid_chip.get_screen_position() + Vector2(0, grid_chip.size.y))
			grid_menu.reset_size()
			grid_menu.popup()
			grid_chip.accept_event())
	stage_bar.add_child(grid_chip)
	bones_chip = _chip("본", "bone", true, "본 표시/숨기기 (H)", func(v): show_bones = v; overlay.queue_redraw())
	stage_bar.add_child(bones_chip)
	light_check = _chip("빛 보기", "sun", false, "노멀맵 조명을 켠 채로 조립·애니메이션 하기 (빛 모드에서 노멀맵을 켠 경우)", func(v):
		lighting.preview = v
		rebuild())
	stage_bar.add_child(light_check)
	onion_check = _chip("어니언 스킨", "onion", false, "앞(초록)·뒤(빨강) 프레임을 반투명으로 겹쳐 보기 (O)", func(v): onion = v; rebuild())
	stage_bar.add_child(onion_check)
	var scf := ConfigFile.new()
	scf.load(Ui.SETTINGS_PATH)
	pixel_snap = bool(scf.get_value("ui", "pixel_snap", true))
	snap_chip = _chip("픽셀 스냅", "snap", pixel_snap, "켜면 움직이기(G)가 픽셀 단위로 딱딱 맞춰져요. 끄면 자유롭게 움직여요.\n드래그 중 Shift: 잠깐 반대로", set_pixel_snap)
	stage_bar.add_child(snap_chip)
	stage_bar.add_child(_spacer())
	zoom_label = _label("", "MuteLabel")
	zoom_label.tooltip_text = "휠: 확대/축소"
	zoom_label.mouse_filter = Control.MOUSE_FILTER_STOP
	stage_bar.add_child(zoom_label)
	var fit_btn := _btn("화면 맞춤", fit_view, "캐릭터가 화면에 꽉 차게 (F)", "GhostButton")
	fit_btn.icon = Ui.ico("fit", 14)
	stage_bar.add_child(fit_btn)

	var canvas_box := Control.new()
	canvas_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_box.custom_minimum_size = Vector2(300, 240)
	canvas_box.clip_contents = true
	sv.add_child(canvas_box)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas_box.add_child(svc)
	viewport = SubViewport.new()
	viewport.disable_3d = true
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	svc.add_child(viewport)
	camera = Camera2D.new()
	camera.zoom = Vector2(6, 6)
	viewport.add_child(camera)
	rig_holder = Node2D.new()
	viewport.add_child(rig_holder)
	overlay = Overlay.new()
	overlay.main = self
	overlay.z_index = 4000
	viewport.add_child(overlay)

	# empty state
	var center_box := CenterContainer.new()
	center_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_box.add_child(center_box)
	empty_hint = center_box
	# start card: new work on the left, recent files on the right (like Aseprite's home)
	var ec := _card()
	center_box.add_child(ec)
	var eh := HBoxContainer.new()
	eh.add_theme_constant_override("separation", 22)
	ec.add_child(eh)
	var ev := VBoxContainer.new()
	ev.add_theme_constant_override("separation", 10)
	ev.custom_minimum_size = Vector2(300, 0)
	eh.add_child(ev)
	ev.add_child(_label("PNG나 Aseprite 파일을\n끌어다 놓아 주세요", "TitleLabel"))
	var e2 := _label("Aseprite 파일은 가져올 레이어를 고를 수 있어요. 레이어별로 저장한 PNG도 원래 그림 모양 그대로 겹쳐 놓여요.", "SubLabel")
	e2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ev.add_child(e2)
	var eb := _btn("이미지 불러오기", func(): _ask_import_images(""), "", "PrimaryButton")
	eb.custom_minimum_size = Vector2(0, 34)
	ev.add_child(eb)
	ev.add_child(_btn("파일 열기...", _ask_open, "Ctrl+O"))
	eh.add_child(VSeparator.new())
	var recent_col := VBoxContainer.new()
	recent_col.add_theme_constant_override("separation", 6)
	recent_col.custom_minimum_size = Vector2(320, 0)
	eh.add_child(recent_col)
	recent_col.add_child(_label("최근 파일", "SectionLabel"))
	recent_box = VBoxContainer.new()
	recent_box.add_theme_constant_override("separation", 2)
	recent_col.add_child(recent_box)
	_refresh_recent()

	# timeline
	var tl_card := _panel()
	tl_card.custom_minimum_size = Vector2(0, 240)
	center.add_child(tl_card)
	tl_box = tl_card
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tl_card.add_child(tv)
	anim_bar = _header(tv, 40)
	anim_bar.add_theme_constant_override("separation", 4)

	anim_option = OptionButton.new()
	anim_option.focus_mode = Control.FOCUS_NONE
	anim_option.custom_minimum_size = Vector2(130, 0)
	anim_option.tooltip_text = "편집할 애니메이션"
	anim_option.item_selected.connect(func(i): set_animation(anim_option.get_item_text(i)))
	anim_bar.add_child(anim_option)
	var anim_menu := MenuButton.new()
	anim_menu.icon = Ui.ico("more", 16)
	anim_menu.flat = false
	anim_menu.focus_mode = Control.FOCUS_NONE
	anim_menu.theme_type_variation = "IconButton"
	anim_menu.tooltip_text = "애니메이션 추가·복제·이름 바꾸기·삭제"
	var amp := anim_menu.get_popup()
	amp.add_item("새 애니메이션", 0)
	amp.add_item("지금 애니메이션 복제", 1)
	amp.add_item("이름 바꾸기...", 2)
	amp.add_separator()
	amp.add_item("흔들림 키로 굽기", 4)
	amp.add_item("흔들림 굽기 되돌리기", 5)
	amp.add_separator()
	amp.add_item("삭제", 3)
	amp.id_pressed.connect(_on_anim_menu)
	anim_bar.add_child(anim_menu)
	anim_bar.add_child(_vsep())
	anim_bar.add_child(_icon_btn("first", func(): set_frame(0), "처음 프레임 (Home)"))
	anim_bar.add_child(_icon_btn("prev", func(): set_frame(frame() - 1), "이전 프레임 (←)"))
	play_button = _icon_btn("play", toggle_play, "재생/정지 (Space)", "PrimaryButton")
	play_button.custom_minimum_size = Vector2(36, 28)
	anim_bar.add_child(play_button)
	anim_bar.add_child(_icon_btn("next", _next_frame, "다음 프레임 (→)"))
	anim_bar.add_child(_icon_btn("last", _last_frame, "마지막 프레임 (End)"))
	frame_label = _label("")
	frame_label.custom_minimum_size = Vector2(150, 0)
	anim_bar.add_child(frame_label)
	anim_bar.add_child(_spacer())
	anim_bar.add_child(_label("길이", "SubLabel"))
	anim_len = SpinBox.new()
	anim_len.min_value = 1
	anim_len.max_value = 2000
	anim_len.suffix = "프레임"
	anim_len.custom_minimum_size = Vector2(104, 0)
	anim_len.tooltip_text = "애니메이션 길이. 12fps라면 12프레임 = 1초"
	anim_len.value_changed.connect(_on_anim_len)
	anim_bar.add_child(anim_len)
	anim_loop = _check("반복", true, "걷기·대기처럼 계속 반복되는 애니메이션", func(v): _set_anim_flag("loop", v))
	anim_bar.add_child(anim_loop)
	anim_stepped = _check("끊어서 재생", false, "프레임 단위로 뚝뚝 끊어서 재생 (도트 애니메이션 느낌)", func(v): _set_anim_flag("stepped", v))
	anim_bar.add_child(anim_stepped)
	anim_jiggle = _check("흔들림", true, "흔들림을 켠 본이 재생할 때 저절로 흔들려요 (미리보기).\n게임에 넣으려면 ⋯ > 흔들림 키로 굽기", func(v):
		jiggle_preview = v
		_jsim = null
		refresh_pose())
	anim_bar.add_child(anim_jiggle)
	anim_bar.add_child(_vsep())
	anim_bar.add_child(_label("새 키", "SubLabel"))
	interp_option = OptionButton.new()
	interp_option.focus_mode = Control.FOCUS_NONE
	interp_option.tooltip_text = "새로 만드는 키에서 다음 키까지 어떻게 움직일지\n직선: 일정한 속도 / 부드럽게: 천천히 출발·도착 / 계단: 다음 키까지 멈춤"
	for it in [["linear", "직선"], ["ease", "부드럽게"], ["step", "계단"]]:
		interp_option.add_item(it[1])
		interp_option.set_item_metadata(interp_option.item_count - 1, it[0])
	interp_option.item_selected.connect(func(i): new_key_interp = interp_option.get_item_metadata(i))
	anim_bar.add_child(interp_option)
	timeline = Timeline.new()
	timeline.main = self
	timeline.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tv.add_child(timeline)

	# properties
	var right_card := _panel()
	right_card.custom_minimum_size = Vector2(292, 0)
	hs2.add_child(right_card)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 0)
	right_card.add_child(rv)
	var rh := _header(rv)
	var rt := _label("속성", "SectionLabel")
	rh.add_child(_margin(rt, 4, 0))
	var right := ScrollContainer.new()
	right.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(right)
	inspector = Inspector.new()
	inspector.main = self
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector.add_theme_constant_override("separation", 8)
	var im := _margin(inspector, 12)
	im.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(im)

	# ---- status bar: next step · tool help · counts
	var status_bar := _panel("StatusBar")
	status_bar.custom_minimum_size = Vector2(0, 26)
	vb.add_child(status_bar)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 0)
	status_bar.add_child(bottom)
	hint_label = _label("", "HintLabel")
	bottom.add_child(hint_label)
	status_label = _label("", "SubLabel")
	status_label.clip_text = true
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(status_label)
	bottom.add_child(_vsep())
	count_label = _label("", "MuteLabel")
	bottom.add_child(count_label)
	# bars: keep controls at their natural height, centred
	for row in [top, stage_bar, tabs_row, anim_bar, rh]:
		for ch in row.get_children():
			if ch is Control:
				ch.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _on_anim_menu(id: int) -> void:
	match id:
		0:
			add_animation()
		1:
			duplicate_animation()
		2:
			_ask_rename_animation()
		3:
			delete_animation()
		4:
			bake_jiggle()
		5:
			unbake_jiggle()


# ---------------------------------------------------------------- 흔들림 (jiggle bones)

## 흔들림 키로 굽기: the spring simulation becomes rotation keys (one per frame) on every 흔들림 bone.
func bake_jiggle() -> void:
	var anim := current_anim()
	if anim.is_empty():
		return
	var done: Array = Jiggle.bake(rig, anim)
	if done.is_empty():
		show_message("흔들림을 켠 본이 없어요.\n조립 모드에서 본을 고르고 오른쪽 '흔들림 켜기'를 체크하세요.")
		return
	_jsim = null
	commit()
	refresh_pose()
	timeline.queue_redraw()
	inspector.rebuild()
	toast("흔들림을 키로 구웠어요: %s. 되돌리려면 ⋯ > 흔들림 굽기 되돌리기" % ", ".join(done))


func unbake_jiggle() -> void:
	var anim := current_anim()
	if anim.is_empty() or not Jiggle.unbake(anim):
		toast("이 애니메이션에는 구운 흔들림이 없어요.")
		return
	_jsim = null
	commit()
	refresh_pose()
	timeline.queue_redraw()
	inspector.rebuild()
	toast("흔들림을 굽기 전 키로 되돌렸어요.")


## 흔들림 켜기 / 끄기 on a bone (setup data).
func set_bone_jiggle(bone: String, on: bool) -> void:
	var b := Chuckchu.find_bone(rig, bone)
	if b.is_empty():
		return
	if on:
		b["jiggle"] = Jiggle.DEFAULT.duplicate()
	else:
		b.erase("jiggle")
	_jsim = null
	commit()
	inspector.rebuild()
	timeline.queue_redraw()


func set_jiggle_value(bone: String, key: String, v: float) -> void:
	var b := Chuckchu.find_bone(rig, bone)
	if b.has("jiggle"):
		b["jiggle"][key] = v
		_jsim = null
		commit_soon()


func _ask_rename_animation() -> void:
	if not rig["animations"].has(anim_name):
		return
	var d := ConfirmationDialog.new()
	d.title = "애니메이션 이름 바꾸기"
	d.ok_button_text = "바꾸기"
	d.cancel_button_text = "취소"
	_style_dialog_buttons(d, d.get_ok_button())
	var le := LineEdit.new()
	le.text = anim_name
	le.custom_minimum_size = Vector2(280, 0)
	d.add_child(le)
	d.register_text_enter(le)
	add_child(d)
	d.confirmed.connect(func():
		rename_animation(le.text)
		d.queue_free())
	d.canceled.connect(d.queue_free)
	d.popup_centered()
	le.grab_focus()
	le.select_all()


# ================================================================ data access

func tex_for(image: String) -> Texture2D:
	if not textures.has(image):
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color.MAGENTA)
		textures[image] = ImageTexture.create_from_image(img)
	return textures[image]


func fps() -> float:
	return float(rig["fps"])


func current_anim() -> Dictionary:
	if mode != "animate" or not rig["animations"].has(anim_name):
		return {}
	return rig["animations"][anim_name]


func frame() -> int:
	return int(floor(time * fps() + 0.001))


func key_time() -> float:
	return float(frame()) / fps()


func selected_slot() -> Dictionary:
	return Chuckchu.find_slot(rig, sel_name) if sel_type == "slot" else {}


func selected_bone() -> Dictionary:
	return Chuckchu.find_bone(rig, sel_name) if sel_type == "bone" else {}


func active_attachment(slot: Dictionary) -> Dictionary:
	if slot.is_empty():
		return {}
	var an: String = slot["attachment"]
	if mode == "animate" and pose.has("slots") and pose["slots"].has(slot["name"]):
		an = pose["slots"][slot["name"]]["attachment"]
	return slot["attachments"].get(an, {})


# ================================================================ refresh

## Structure changed: rebuild preview nodes and every panel.
func rebuild() -> void:
	for c in rig_holder.get_children():
		c.queue_free()
	ghosts.clear()
	if mode == "animate" and onion:
		for tint in [Color(1.0, 0.45, 0.45, 0.35), Color(0.45, 1.0, 0.55, 0.35)]:
			var gb = Builder.new()
			var gr: Node2D = gb.build(rig, tex_for)
			gr.modulate = tint
			gr.z_index = -2000
			rig_holder.add_child(gr)
			ghosts.append(gb)
	builder = Builder.new()
	rig_holder.add_child(builder.build(rig, tex_for))
	lighting.apply(builder)
	refresh_pose()
	refresh_panels()


## Pose changed: re-sample and move the preview.
func refresh_pose() -> void:
	var anim := current_anim()
	rest_g = Chuckchu.compute_globals(rig)
	pose = Chuckchu.sample_pose(rig, anim, time)
	if playing and _jsim != null and jiggle_preview:  # 흔들림 preview while playing
		for bn in _jsim.last_rot:
			if pose["bones"].has(bn):
				pose["bones"][bn]["rot"] = _jsim.last_rot[bn]
	pose_g = Chuckchu.compute_globals(rig, pose["bones"])
	if builder:
		builder.apply_pose(pose, mode == "setup")
		_apply_hidden(builder)
	if order_list != null and mode == "animate":
		order_list.refresh()  # draw order can be keyed: the list shows this frame's order
	if ghosts.size() == 2 and not anim.is_empty():
		var step := 1.0 / fps()
		ghosts[0].apply_pose(Chuckchu.sample_pose(rig, anim, maxf(0.0, time - step)))
		ghosts[1].apply_pose(Chuckchu.sample_pose(rig, anim, time + step))
		_apply_hidden(ghosts[0])
		_apply_hidden(ghosts[1])
	overlay.queue_redraw()
	timeline.queue_redraw()
	_update_frame_label()


func refresh_panels() -> void:
	_ui_lock = true
	_refresh_tree()
	_refresh_order()
	_refresh_anim_bar()
	for m in mode_buttons:
		mode_buttons[m].set_pressed_no_signal(m == mode)
	for t in tool_buttons:
		tool_buttons[t].set_pressed_no_signal(t == tool)
		tool_buttons[t].disabled = (mode == "animate" and t in [Tool.BONE, Tool.WEIGHT]) or mode == "light"
	_ui_lock = false
	inspector.rebuild()
	_update_status()
	_update_title()


func _refresh_tree() -> void:
	tree.clear()
	var root_item := tree.create_item()
	var items := {}
	for b in rig["bones"]:
		var parent_item: TreeItem = items.get(b["parent"], root_item)
		var it := tree.create_item(parent_item)
		it.set_text(0, b["name"])
		it.set_icon(0, _padded_icon("bone_item") if tree_preview else Ui.ico("bone_item", 10))
		it.set_metadata(0, {"type": "bone", "name": b["name"]})
		_paint_tree_item(it, b.get("color", ""), Ui.c("bone_text"), Ui.c("bone_text"))
		_add_eye(it, "bone", b["name"], b.get("color", ""))
		_add_lock(it, "bone", b["name"], b.get("color", ""))
		items[b["name"]] = it
		if sel_type == "bone" and sel_name == b["name"]:
			it.select(0)
	for s in rig["slots"]:
		var parent_item: TreeItem = items.get(s["bone"], root_item)
		var it := tree.create_item(parent_item)
		var att: Dictionary = s["attachments"].get(s["attachment"], {})
		var suffix := "  (메시)" if att.get("type", "") == "mesh" else ""
		it.set_text(0, s["name"] + suffix)
		var thumb: Texture2D = _thumb(str(att.get("image", ""))) if tree_preview else null
		it.set_icon(0, thumb if thumb != null else (_padded_icon("image_item") if tree_preview else Ui.ico("image_item", 10)))
		it.set_metadata(0, {"type": "slot", "name": s["name"]})
		_paint_tree_item(it, s.get("color", ""), Ui.c("slot_text"), Ui.c("slot_text"))
		_add_eye(it, "slot", s["name"], s.get("color", ""))
		_add_lock(it, "slot", s["name"], s.get("color", ""))
		if thumb != null:  # the picture keeps its own colours
			it.set_icon_modulate(0, Color(1, 1, 1, 0.4) if is_hidden("slot", s["name"]) else Color.WHITE)
		if sel_type == "slot" and sel_name == s["name"]:
			it.select(0)
	tree.queue_redraw()
	tree_bg.queue_redraw()


func _on_grid_menu(id: int) -> void:
	if id == 0:
		set_view_option("axis", not show_axis)
	else:
		set_view_option("light_icon", not show_light_icon)


## 격자 right-click options, remembered in settings.cfg [view].
func set_view_option(key: String, on: bool) -> void:
	if key == "axis":
		show_axis = on
	else:
		show_light_icon = on
	if not _no_recent:
		var cf := ConfigFile.new()
		cf.load(Ui.SETTINGS_PATH)
		cf.set_value("view", key, on)
		cf.save(Ui.SETTINGS_PATH)
	overlay.queue_redraw()


func set_pixel_snap(on: bool) -> void:
	pixel_snap = on
	if snap_chip != null:
		snap_chip.set_pressed_no_signal(on)
	if not _no_recent:  # tests leave the user's settings alone
		var cf := ConfigFile.new()
		cf.load(Ui.SETTINGS_PATH)
		cf.set_value("ui", "pixel_snap", on)
		cf.save(Ui.SETTINGS_PATH)


## 미리보기 on/off: a small picture beside each part's name, rows a little taller. Remembered.
func set_tree_preview(on: bool) -> void:
	tree_preview = on
	if preview_check != null:
		preview_check.set_pressed_no_signal(on)
	_apply_preview_style()
	if not _no_recent:  # tests leave the user's settings alone
		var cf := ConfigFile.new()
		cf.load(Ui.SETTINGS_PATH)
		cf.set_value("ui", "outline_preview", on)
		cf.save(Ui.SETTINGS_PATH)
	_refresh_tree()


func _apply_preview_style() -> void:
	if tree_preview:
		tree.add_theme_constant_override("icon_max_width", THUMB)
		tree.add_theme_constant_override("inner_item_margin_top", 4)
		tree.add_theme_constant_override("inner_item_margin_bottom", 4)
	else:
		for k in ["icon_max_width", "inner_item_margin_top", "inner_item_margin_bottom"]:
			tree.remove_theme_constant_override(k)


## Part picture fitted into a THUMB x THUMB square: whole-pixel scaling, centred, no smoothing.
func _thumb(iname: String) -> Texture2D:
	var img: Image = images.get(iname)
	if img == null or img.is_empty():
		return null
	var c: Array = _thumb_cache.get(iname, [])
	if not c.is_empty() and c[0] == img:
		return c[1]
	var src := img
	var used := src.get_used_rect()
	if used.size.x > 0 and used.size.y > 0:
		src = src.get_region(used)
	var w := src.get_width()
	var h := src.get_height()
	var k := float(THUMB) / maxf(w, h)
	if k >= 1.0:
		k = floorf(k)
	var tw := maxi(1, roundi(w * k))
	var th := maxi(1, roundi(h * k))
	var scaled := src.duplicate() as Image
	scaled.convert(Image.FORMAT_RGBA8)
	scaled.resize(tw, th, Image.INTERPOLATE_NEAREST)
	var sq := Image.create(THUMB, THUMB, false, Image.FORMAT_RGBA8)
	sq.blit_rect(scaled, Rect2i(0, 0, tw, th), Vector2i((THUMB - tw) / 2, (THUMB - th) / 2))
	var tex := ImageTexture.create_from_image(sq)
	_thumb_cache[iname] = [img, tex]
	return tex


## The small bone / image glyph centred in a THUMB-wide box, so names line up with the pictures.
func _padded_icon(icon_name: String) -> Texture2D:
	var key := "_glyph_" + icon_name + Ui.current
	if _thumb_cache.has(key):
		return _thumb_cache[key][1]
	var g := Ui.ico(icon_name, 10).get_image()
	g.convert(Image.FORMAT_RGBA8)
	var sq := Image.create(THUMB, THUMB, false, Image.FORMAT_RGBA8)
	sq.blit_rect(g, Rect2i(Vector2i.ZERO, g.get_size()), Vector2i((THUMB - g.get_width()) / 2, (THUMB - g.get_height()) / 2))
	var tex := ImageTexture.create_from_image(sq)
	_thumb_cache[key] = [null, tex]
	return tex


## A coloured item gets a filled row (text picks black or white for contrast); others use theme colours.
func _paint_tree_item(it: TreeItem, hex: String, icon_col: Color, text_col: Color) -> void:
	if hex != "":
		var col := Color(hex)
		var on := Color.WHITE
		it.set_custom_color(0, on)
		it.set_icon_modulate(0, on)
	else:
		it.set_icon_modulate(0, icon_col)
		it.set_custom_color(0, text_col)


## Drawn behind the tree (tree_bg). Each depth has a 14px column holding that item's fold arrow.
## Eye button at the right of an outline row. A hidden row (or one inside a hidden bone) is dimmed.
func _add_eye(it: TreeItem, type: String, item: String, hex: String) -> void:
	var own: bool = hidden_items.has(type + ":" + item)
	var dim := is_hidden(type, item)
	it.add_button(0, Ui.ico("eye_off" if own else "eye", 14), 0, false, "보이기" if own else "숨기기 (캔버스에서만, 내보내기에는 그대로 들어가요)")
	var base := Color.WHITE if hex != "" else Ui.c("sub")
	it.set_button_color(0, 0, Color(base, 0.55) if own else base)
	if dim:
		var tc := Color.WHITE if hex != "" else (Ui.c("bone_text") if type == "bone" else Ui.c("slot_text"))
		it.set_custom_color(0, Color(tc, 0.4))
		it.set_icon_modulate(0, Color(tc, 0.4))


## Lock button next to the eye: faint when open, solid when locked (dimmer when only a bone above is locked).
func _add_lock(it: TreeItem, type: String, item: String, hex: String) -> void:
	var own: bool = locked_items.has(type + ":" + item)
	var inherited := not own and is_locked(type, item)
	it.add_button(0, Ui.ico("lock" if own or inherited else "lock_open", 14), 1, false,
		"잠금 풀기" if own else ("위 본이 잠겨 있어요" if inherited else "잠그기 (조립 모드에서 캔버스로 눌러지거나 움직이지 않아요)"))
	var base := Color.WHITE if hex != "" else Ui.c("sub")
	it.set_button_color(0, it.get_button_count(0) - 1, base if own else Color(base, 0.45 if inherited else 0.25))


func _on_tree_button(it: TreeItem, _col: int, id: int, mouse_button: int) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT:
		return
	var md: Dictionary = it.get_metadata(0)
	if id == 1:
		toggle_locked.call_deferred(md["type"], md["name"])
	else:
		toggle_hidden.call_deferred(md["type"], md["name"])


func toggle_locked(type: String, item: String) -> void:
	var k := type + ":" + item
	if locked_items.has(k):
		locked_items.erase(k)
	else:
		locked_items[k] = true
	dirty = true
	_update_title()
	_refresh_tree()
	overlay.queue_redraw()


## True if the item itself or any bone above it is locked.
func is_locked(type: String, item: String) -> bool:
	return _flag_up(locked_items, type, item)


func toggle_hidden(type: String, item: String) -> void:
	var k := type + ":" + item
	if hidden_items.has(k):
		hidden_items.erase(k)
	else:
		hidden_items[k] = true
	dirty = true
	_update_title()
	refresh_pose()
	_refresh_tree()
	order_list.queue_redraw()


## True if the item itself or any bone above it is hidden.
func is_hidden(type: String, item: String) -> bool:
	return _flag_up(hidden_items, type, item)


func _flag_up(flags: Dictionary, type: String, item: String) -> bool:
	if flags.is_empty():
		return false
	if flags.has(type + ":" + item):
		return true
	var bone := ""
	if type == "slot":
		bone = str(Chuckchu.find_slot(rig, item).get("bone", ""))
	else:
		bone = str(Chuckchu.find_bone(rig, item).get("parent", ""))
	var guard := 0
	while bone != "" and guard < 256:
		if flags.has("bone:" + bone):
			return true
		bone = str(Chuckchu.find_bone(rig, bone).get("parent", ""))
		guard += 1
	return false


## Keeps hidden / locked flags attached when an item is renamed.
func rename_hidden(type: String, old: String, new_name: String) -> void:
	for flags in [hidden_items, locked_items]:
		if flags.has(type + ":" + old):
			flags.erase(type + ":" + old)
			flags[type + ":" + new_name] = true


func _apply_hidden(b) -> void:
	if b == null or hidden_items.is_empty():
		return
	for sn in b.att_nodes:
		if is_hidden("slot", sn):
			for an in b.att_nodes[sn]:
				b.att_nodes[sn][an].visible = false


## A coloured item fills its row from its own column to the right; its descendants get a stripe in
## that same column, so the colour runs straight down under the arrow. Row lines start right of
## the stripes so the stripes stay unbroken.
func _draw_tree_rows() -> void:
	var root := tree.get_root()
	if root == null:
		return
	var m := float(tree.get_theme_constant("item_margin"))
	var x0 := 4.0
	var line := Ui.c("line")
	var w := tree_bg.size.x
	var it := root.get_first_child()
	while it != null:
		var r := tree.get_item_area_rect(it)
		r.position -= tree.get_scroll()
		var depth := _tree_depth(it)
		var line_from := 0.0
		var p := it.get_parent()
		while p != null and p != root:
			var hex := _item_color(p.get_metadata(0))
			if hex != "":
				var col_x := x0 + _tree_depth(p) * m
				tree_bg.draw_rect(Rect2(col_x, r.position.y, m, r.size.y), Color(hex))
				line_from = maxf(line_from, col_x + m)
			p = p.get_parent()
		var own := _item_color(it.get_metadata(0))
		var arrow_col := Ui.c("mute")
		if own != "":
			var c := Color(own)
			tree_bg.draw_rect(Rect2(x0 + depth * m, r.position.y, w - x0 - depth * m, r.size.y), c)
			arrow_col = Color.WHITE
		tree_bg.draw_line(Vector2(line_from, r.end.y - 0.5), Vector2(w, r.end.y - 0.5), line)
		if it.get_first_child() != null:
			var cx := x0 + depth * m + m * 0.5
			var cy := r.position.y + r.size.y * 0.5
			var pts: PackedVector2Array
			if it.collapsed:
				pts = PackedVector2Array([Vector2(cx - 1.5, cy - 3.5), Vector2(cx + 2, cy), Vector2(cx - 1.5, cy + 3.5)])
			else:
				pts = PackedVector2Array([Vector2(cx - 3.5, cy - 1.5), Vector2(cx, cy + 2), Vector2(cx + 3.5, cy - 1.5)])
			tree_bg.draw_polyline(pts, arrow_col, 1.5, true)
		it = it.get_next_visible()


func _tree_depth(it: TreeItem) -> int:
	var d := 0
	var p := it.get_parent()
	var root := tree.get_root()
	while p != null and p != root:
		d += 1
		p = p.get_parent()
	return d


func _item_color(md: Dictionary) -> String:
	var d := Chuckchu.find_bone(rig, md["name"]) if md["type"] == "bone" else Chuckchu.find_slot(rig, md["name"])
	return str(d.get("color", ""))


## Sets (or clears with "") the outline colour of a bone or image.
func set_item_color(type: String, item: String, hex: String) -> void:
	var d := Chuckchu.find_bone(rig, item) if type == "bone" else Chuckchu.find_slot(rig, item)
	if d.is_empty():
		return
	if hex == "":
		d.erase("color")
	else:
		d["color"] = hex
	commit()
	refresh_panels()
	timeline.queue_redraw()


## Right-click on an outline item: select it and open the colour menu (on release, so the
## release does not land on the freshly opened menu).
func _on_tree_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F2 and tree.get_selected() != null:
		var kmd: Dictionary = tree.get_selected().get_metadata(0)
		tree.accept_event()
		begin_rename.call_deferred(kmd["type"], kmd["name"])
		return
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_RIGHT:
		return
	tree.accept_event()
	if mb.pressed:
		return
	var pos := mb.position
	var it := tree.get_item_at_position(pos)
	if it == null:
		return
	var md: Dictionary = it.get_metadata(0)
	select.call_deferred(md["type"], md["name"])
	color_menu.clear()
	color_menu.add_item("이름 바꾸기", MENU_RENAME)
	color_menu.set_item_shortcut(0, _shortcut(KEY_F2), true)
	color_menu.add_item("지우기", MENU_DELETE)
	color_menu.set_item_shortcut(1, _shortcut(KEY_DELETE), true)
	if md["type"] == "bone" and mode == "setup":
		color_menu.add_separator("좌우 대칭 (%s)" % mirror_axis_label())
		color_menu.add_item("좌우 대칭 복사", MENU_MIRROR)
		var pairs := RigEdit.opposite_bones(rig, md["name"])
		if not pairs.is_empty():
			color_menu.add_item("반대쪽에 셋업 값 맞추기 → " + ", ".join(pairs.values().slice(0, 2)) + ("…" if pairs.size() > 2 else ""), MENU_MATCH)
	color_menu.add_separator("색")
	color_menu.add_item("색 없음", 0)
	for i in Ui.ITEM_COLORS.size():
		color_menu.add_icon_item(Ui.swatch(Ui.ITEM_COLORS[i][1]), Ui.ITEM_COLORS[i][0], i + 1)
	color_menu.set_meta("target", md)
	color_menu.position = Vector2i(tree.get_screen_position() + pos)
	color_menu.reset_size()
	color_menu.popup()


func _on_color_menu(id: int) -> void:
	var md: Dictionary = color_menu.get_meta("target", {})
	if md.is_empty():
		return
	if id == MENU_RENAME:
		begin_rename.call_deferred(md["type"], md["name"])
		return
	if id == MENU_DELETE:
		delete_item(md["type"], md["name"])
		return
	if id == MENU_MIRROR:
		mirror_bone(md["name"])
		return
	if id == MENU_MATCH:
		match_opposite(md["name"])
		return
	set_item_color(md["type"], md["name"], "" if id == 0 else Ui.ITEM_COLORS[id - 1][1])


const MENU_RENAME := 100
const MENU_DELETE := 101
const MENU_MIRROR := 102
const MENU_MATCH := 103
const TREE_DRAG_FLAGS := Tree.DROP_MODE_ON_ITEM | Tree.DROP_MODE_INBETWEEN


func _shortcut(key: Key) -> Shortcut:
	var sc := Shortcut.new()
	var ev := InputEventKey.new()
	ev.keycode = key
	sc.events = [ev]
	return sc


func _tree_item_of(type: String, item: String) -> TreeItem:
	var it := tree.get_root().get_first_child() if tree.get_root() != null else null
	while it != null:
		var md: Dictionary = it.get_metadata(0)
		if md["type"] == type and md["name"] == item:
			return it
		it = it.get_next_in_tree()
	return null


## Starts typing a new name right in the outline row (Enter keeps it, Esc cancels).
func begin_rename(type: String, item: String) -> void:
	select(type, item)
	var it := _tree_item_of(type, item)
	if it == null:
		return
	_ui_lock = true
	it.select(0)
	_ui_lock = false
	it.set_text(0, item)
	it.set_editable(0, true)
	tree.scroll_to_item(it)
	tree.edit_selected(true)


func _on_tree_edited() -> void:
	var it := tree.get_edited()
	if it == null:
		return
	it.set_editable(0, false)
	var md: Dictionary = it.get_metadata(0)
	rename_item.call_deferred(md["type"], md["name"], it.get_text(0))


## Renames a bone or image (keeps animations, weights and hidden flags attached).
func rename_item(type: String, old: String, new_name: String) -> void:
	new_name = new_name.strip_edges()
	if new_name == "" or new_name == old:
		_refresh_tree()
		return
	var nn := RigEdit.rename_bone(rig, old, new_name) if type == "bone" else RigEdit.rename_slot(rig, old, new_name)
	if nn != old:
		rename_hidden(type, old, nn)
		if sel_type == type and sel_name == old:
			sel_name = nn
		if type == "bone" and paint_bone == old:
			paint_bone = nn
		commit()
	rebuild()


## Deletes a bone (children and images go to its parent) or an image. Works in any mode.
func delete_item(type: String, item: String) -> void:
	if type == "bone":
		var err := RigEdit.delete_bone(rig, item)
		if err != "":
			show_message(err)
			return
		if paint_bone == item:
			paint_bone = ""
	elif type == "slot":
		RigEdit.delete_slot(rig, item)
	else:
		return
	hidden_items.erase(type + ":" + item)
	locked_items.erase(type + ":" + item)
	commit()
	if sel_type == type and sel_name == item:
		sel_type = ""
		sel_name = ""
	rebuild()


# ---- 좌우 대칭 (mirror, setup mode): RigEdit.mirror_copy / match_opposite, one undo step each

var mirror_dialog: AcceptDialog


func mirror_axis_label() -> String:
	return "부모 본 기준" if mirror_axis == "parent" else "중심선 X=0"


func set_mirror_axis(a: String) -> void:
	mirror_axis = "parent" if a == "parent" else "center"
	inspector.rebuild()


## 좌우 대칭 복사 of a bone, its children and their images. Asks first when other-side names
## already exist: 덮어쓰기 / 새 이름으로 / 취소.
func mirror_bone(bone: String) -> void:
	if mode != "setup" or Chuckchu.find_bone(rig, bone).is_empty():
		return
	var plan := RigEdit.mirror_plan(rig, bone)
	if plan["clash"].is_empty():
		mirror_now(bone, false)
		return
	if mirror_dialog != null and is_instance_valid(mirror_dialog):
		mirror_dialog.queue_free()
	var d := AcceptDialog.new()
	mirror_dialog = d
	d.title = "좌우 대칭 복사"
	var names: Array = plan["clash"].slice(0, 6)
	d.dialog_text = "반대쪽 이름이 이미 있어요:
%s%s

덮어쓰기: 그 본·이미지를 거울상으로 바꿔요. 애니메이션 키는 그대로예요.
새 이름으로: 그대로 두고 %s 같은 새 이름으로 만들어요." % [
		", ".join(names), " …" if plan["clash"].size() > 6 else "", RigEdit.mirror_plan(rig, bone)["bones"][bone]]
	d.ok_button_text = "덮어쓰기"
	d.add_button("새 이름으로", true, "rename")
	var cancel := d.add_cancel_button("취소")
	d.get_ok_button().get_parent().move_child(cancel, -1)
	_style_dialog_buttons(d, d.get_ok_button())
	add_child(d)
	d.confirmed.connect(func():
		d.queue_free()
		mirror_now(bone, true))
	d.custom_action.connect(func(action):
		if action == "rename":
			d.hide()
			d.queue_free()
			mirror_now(bone, false))
	d.canceled.connect(d.queue_free)
	d.popup_centered()


func mirror_now(bone: String, overwrite: bool) -> void:
	var plan := RigEdit.mirror_copy(rig, bone, mirror_axis, overwrite)
	if plan.is_empty():
		return
	commit()
	sel_type = "bone"
	sel_name = plan["bones"][bone]
	paint_bone = sel_name
	rebuild()
	toast("좌우 대칭 복사: %s (본 %d개, 이미지 %d개)" % [sel_name, plan["bones"].size(), plan["slots"].size()])


## 반대쪽에 셋업 값 맞추기: other-side bones that exist move to the mirrored setup position / angle.
func match_opposite(bone: String) -> void:
	if mode != "setup":
		return
	var done := RigEdit.match_opposite(rig, bone, mirror_axis)
	if done.is_empty():
		show_message("반대쪽 본을 찾지 못했어요.
이름이 arm_l ↔ arm_r, left ↔ right, 왼 ↔ 오른, arm_1 ↔ arm_2처럼 짝이어야 해요.")
		return
	commit()
	rebuild()
	toast("반대쪽에 셋업 값 맞춤: " + ", ".join(done))


# ---- outline drag: drop ON a bone = put inside it, drop between rows = next to that row,
# drop on the empty space below = top level (bones only). Setup mode only.

func _tree_get_drag(at: Vector2):
	if mode != "setup":
		return null
	var it := tree.get_item_at_position(at)
	if it == null:
		return null
	var md: Dictionary = it.get_metadata(0)
	tree.drop_mode_flags = TREE_DRAG_FLAGS
	var l := _label(md["name"])
	l.add_theme_color_override("font_color", Ui.c("bone_text") if md["type"] == "bone" else Ui.c("slot_text"))
	var pv := PanelContainer.new()
	pv.theme_type_variation = "Card"
	pv.add_child(l)
	pv.modulate = Color(1, 1, 1, 0.85)
	tree.set_drag_preview(pv)
	return {"chuckchu_outline": md}


## Section of a row like Tree computes it: -1 above, 0 on, 1 below.
func _tree_section(it: TreeItem, at: Vector2) -> int:
	var r := tree.get_item_area_rect(it)
	r.position -= tree.get_scroll()
	var f := (at.y - r.position.y) / maxf(1.0, r.size.y)
	return -1 if f < 0.25 else (1 if f > 0.75 else 0)


## The bone the dragged item would hang from, or null when the drop is not allowed.
func tree_drop_parent(md: Dictionary, at: Vector2):
	var it := tree.get_item_at_position(at)
	var parent := ""
	if it != null:
		var tmd: Dictionary = it.get_metadata(0)
		var sec := _tree_section(it, at)
		if tmd["type"] == "bone":
			parent = tmd["name"] if sec == 0 else str(Chuckchu.find_bone(rig, tmd["name"])["parent"])
		else:
			parent = str(Chuckchu.find_slot(rig, tmd["name"])["bone"])
	if md["type"] == "bone":
		if parent == md["name"] or (parent != "" and RigEdit.is_descendant(rig, parent, md["name"])):
			return null
		if str(Chuckchu.find_bone(rig, md["name"]).get("parent", "")) == parent:
			return null
	else:
		if parent == "" or str(Chuckchu.find_slot(rig, md["name"]).get("bone", "")) == parent:
			return null
	return parent


func _tree_can_drop(at: Vector2, data) -> bool:
	if not (data is Dictionary and data.has("chuckchu_outline")) or mode != "setup":
		return false
	var ok = tree_drop_parent(data["chuckchu_outline"], at) != null
	# no line / highlight on spots where it can't go
	tree.drop_mode_flags = TREE_DRAG_FLAGS if ok else 0
	return ok


func _tree_drop(at: Vector2, data) -> void:
	tree.drop_mode_flags = TREE_DRAG_FLAGS
	var md: Dictionary = data["chuckchu_outline"]
	var parent = tree_drop_parent(md, at)
	tree.drop_mode_flags = 0
	if parent == null:
		return
	move_in_outline(md["type"], md["name"], parent)


## Hangs a bone or image under another bone (bone "" = top level), keeping it where it is on screen.
func move_in_outline(type: String, item: String, parent: String) -> void:
	if type == "bone":
		if not RigEdit.reparent_bone(rig, item, parent):
			return
	else:
		if parent == "":
			return
		RigEdit.set_slot_bone(rig, item, parent)
	commit()
	sel_type = type
	sel_name = item
	rebuild()


func _refresh_order() -> void:
	order_list.refresh()


func _refresh_anim_bar() -> void:
	anim_bar.visible = true
	anim_option.clear()
	var names: Array = rig["animations"].keys()
	for n in names:
		anim_option.add_item(n)
	var i := names.find(anim_name)
	if i >= 0:
		anim_option.select(i)
	var anim: Dictionary = rig["animations"].get(anim_name, {})
	var enabled := mode == "animate" and not anim.is_empty()
	for c in anim_bar.get_children():
		if c is BaseButton or c is SpinBox:
			if c is SpinBox:
				c.editable = enabled
			else:
				c.disabled = not enabled and c != anim_option
	anim_option.disabled = mode != "animate"
	if not anim.is_empty():
		anim_len.set_value_no_signal(Chuckchu.frame_count(rig, anim))
		anim_loop.set_pressed_no_signal(anim["loop"])
		anim_stepped.set_pressed_no_signal(anim["stepped"])


func _update_frame_label() -> void:
	var anim := current_anim()
	if anim.is_empty():
		frame_label.text = "  셋업 포즈" if mode == "setup" else "  애니메이션 없음"
	else:
		frame_label.text = "  %d / %d 프레임    %d fps" % [frame(), Chuckchu.frame_count(rig, anim), int(fps())]
	play_button.icon = Ui.ico("pause" if playing else "play", 16)


func _update_status() -> void:
	var t: String = TOOL_INFO[tool][1]
	status_label.text = "%s     휠: 확대   우클릭 드래그: 화면 이동   " % t
	zoom_label.text = "%d%%  " % int(camera.zoom.x * 100)
	if Time.get_ticks_msec() < _toast_until:
		hint_label.text = _toast_text
	else:
		hint_label.text = _next_hint()
	count_label.text = "   본 %d   이미지 %d" % [rig["bones"].size(), rig["slots"].size()]
	empty_hint.visible = rig["slots"].is_empty()
	tl_box.visible = mode == "animate"


## Plain-language "what to do next" for beginners.
func _next_hint() -> String:
	if rig["slots"].is_empty():
		return "1단계: PNG나 Aseprite 파일을 끌어다 놓으세요"
	if mode == "setup":
		if rig["bones"].size() <= 1:
			return "2단계: 본(B) 도구로 몸통→팔·다리 순서로 드래그해 뼈대를 그리세요"
		var on_root := 0
		for s in rig["slots"]:
			if s["bone"] == rig["bones"][0]["name"]:
				on_root += 1
		if on_root == rig["slots"].size():
			return "3단계: 오른쪽 '모든 이미지를 가까운 본에 연결'을 누르세요"
		return "다 됐으면 위의 '움직이기'를 누르세요 (Tab)"
	if mode == "light":
		if not lighting.enabled():
			return "오른쪽에서 '노멀맵 사용'을 켜면 파츠마다 노멀맵이 자동으로 만들어져요"
		if lighting.follow:
			return "빛이 마우스를 따라와요. 파츠를 클릭하면 그 파츠의 노멀맵 설정이 열려요"
		return "캔버스의 해(☀)를 끌어 빛을 옮겨 보세요. 파츠를 클릭하면 노멀맵 설정이 열려요"
	var anim := current_anim()
	var has_keys := false
	if not anim.is_empty():
		has_keys = anim["bones"].size() > 0 or anim["slots"].size() > 0
	if not has_keys:
		return "4단계: 타임라인에서 프레임을 고르고 본을 돌리면 키가 생깁니다"
	return "Space로 재생해 보세요. 완성되면 파일 > 내보내기"


func _update_title() -> void:
	var n := project_path.get_file() if project_path != "" else "제목 없음"
	get_window().title = "척추뼈 - %s%s" % [n, " *" if dirty else ""]
	file_label.text = "  " + n
	dirty_dot.visible = dirty


# ================================================================ history

func _reset_history() -> void:
	history = [rig.duplicate(true)]
	hist_index = 0
	dirty = false


## Call after every finished edit.
func commit() -> void:
	history.resize(hist_index + 1)
	history.append(rig.duplicate(true))
	if history.size() > 200:
		history.pop_front()
	hist_index = history.size() - 1
	dirty = true
	_update_title()
	_update_status()


## For continuous edits (slider drag, mouse wheel): one undo step after the value settles.
func commit_soon() -> void:
	if _commit_timer == null:
		_commit_timer = Timer.new()
		_commit_timer.one_shot = true
		_commit_timer.wait_time = 0.4
		_commit_timer.timeout.connect(commit)
		add_child(_commit_timer)
	dirty = true
	_update_title()
	_commit_timer.start()


func undo() -> void:
	if hist_index <= 0:
		return
	hist_index -= 1
	_restore_history()


func redo() -> void:
	if hist_index >= history.size() - 1:
		return
	hist_index += 1
	_restore_history()


func _restore_history() -> void:
	rig = history[hist_index].duplicate(true)
	lighting.regen_all()
	dirty = true
	if sel_type == "bone" and Chuckchu.find_bone(rig, sel_name).is_empty():
		select("", "")
	if sel_type == "slot" and Chuckchu.find_slot(rig, sel_name).is_empty():
		select("", "")
	if not rig["animations"].has(anim_name):
		anim_name = rig["animations"].keys()[0] if rig["animations"].size() > 0 else ""
	rebuild()


# ================================================================ selection / mode / tool

func select(type: String, item: String) -> void:
	if type == sel_type and item == sel_name:
		return
	sel_type = type
	sel_name = item
	if type == "bone":
		paint_bone = item
	elif type == "slot" and not Chuckchu.find_slot(rig, item).is_empty() and paint_bone == "":
		paint_bone = Chuckchu.find_slot(rig, item)["bone"]
	timeline.sel_keys.clear()
	refresh_panels()
	overlay.queue_redraw()
	timeline.queue_redraw()


func set_mode(m: String) -> void:
	if _ui_lock:
		return
	mode = m
	playing = false
	if mode == "animate":
		if rig["animations"].is_empty():
			rig["animations"]["idle"] = Chuckchu.new_animation(1.0)
			commit()
		if not rig["animations"].has(anim_name):
			anim_name = rig["animations"].keys()[0]
		if tool in [Tool.BONE, Tool.WEIGHT]:
			tool = Tool.ROTATE
		if sel_type == "slot":
			var s := selected_slot()
			select("bone", s["bone"])
	elif mode == "light":
		tool = Tool.ROTATE
		if lighting.enabled() and lighting.normal_images.is_empty():
			lighting.regen_all()
	light_check.visible = mode != "light"
	if order_hint != null:
		order_hint.text = ORDER_HINT_ANIM if mode == "animate" else ORDER_HINT_SETUP
	onion_check.visible = mode == "animate"
	rebuild()


func set_tool(t: int) -> void:
	if _ui_lock:
		return
	if (mode == "animate" and t in [Tool.BONE, Tool.WEIGHT]) or mode == "light":
		return
	tool = t
	refresh_panels()
	overlay.queue_redraw()


# ================================================================ edits

## Sets bone values. Setup mode: changes the setup pose. Animate mode: writes keys at the current frame.
func set_bone_values(bone: String, vals: Dictionary) -> void:
	playing = false
	if mode == "setup":
		var b := Chuckchu.find_bone(rig, bone)
		for k in vals:
			b[k] = vals[k]
	else:
		var anim := current_anim()
		if anim.is_empty():
			return
		var p: Dictionary = pose["bones"][bone].duplicate()
		for k in vals:
			p[k] = vals[k]
		var t := key_time()
		if vals.has("rot"):
			var tr_rot := RigEdit.track(anim, "bone", bone, "rot")
			Chuckchu.set_key(tr_rot, t, p["rot"], _new_key_interp(tr_rot, t))
		if vals.has("x") or vals.has("y"):
			var tr_pos := RigEdit.track(anim, "bone", bone, "pos")
			Chuckchu.set_key(tr_pos, t, [p["x"], p["y"]], _new_key_interp(tr_pos, t))
		if RigEdit.is_scale_split(anim, bone):  # X / Y keyed on their own
			for pr in [["sx", "scale_x"], ["sy", "scale_y"]]:
				if vals.has(pr[0]):
					var tr_s := RigEdit.track(anim, "bone", bone, pr[1])
					Chuckchu.set_key(tr_s, t, float(p[pr[0]]), _new_key_interp(tr_s, t))
		elif vals.has("sx") or vals.has("sy"):
			var tr_scale := RigEdit.track(anim, "bone", bone, "scale")
			Chuckchu.set_key(tr_scale, t, [p["sx"], p["sy"]], _new_key_interp(tr_scale, t))
	refresh_pose()


## 크기 X·Y 키 따로: splits this bone's scale keys into X and Y tracks (or joins them back) in the
## current animation, and opens the bone's rows in the timeline so the two tracks can be edited.
func set_scale_split(bone: String, on: bool) -> void:
	var anim := current_anim()
	if anim.is_empty() or RigEdit.is_scale_split(anim, bone) == on:
		return
	if on:
		RigEdit.split_scale(anim, bone)
		timeline.expanded[bone] = true
	else:
		var b := Chuckchu.find_bone(rig, bone)
		RigEdit.merge_scale(anim, bone, fps(), float(b["sx"]), float(b["sy"]))
	timeline.clear_selection()
	commit()
	refresh_pose()
	inspector.rebuild()
	timeline.queue_redraw()


## Interpolation for a key written at t: an existing key keeps its own (and its curve).
func _new_key_interp(keys: Array, t: float) -> String:
	return "" if Chuckchu.find_key(keys, t) >= 0 else new_key_interp


func set_attachment_values(slot_name: String, vals: Dictionary) -> void:
	var s := Chuckchu.find_slot(rig, slot_name)
	var a: Dictionary = s["attachments"].get(s["attachment"], {})
	for k in vals:
		a[k] = vals[k]
	rebuild_preview_only()


## Rebuilds nodes without touching panels (used while dragging attachments / painting).
func rebuild_preview_only() -> void:
	for c in rig_holder.get_children():
		c.queue_free()
	ghosts.clear()
	builder = Builder.new()
	rig_holder.add_child(builder.build(rig, tex_for))
	lighting.apply(builder)
	refresh_pose()


func set_slot_attachment(slot_name: String, att: String) -> void:
	var s := Chuckchu.find_slot(rig, slot_name)
	if mode == "setup":
		s["attachment"] = att
	else:
		var anim := current_anim()
		Chuckchu.set_key(RigEdit.track(anim, "slot", slot_name, "attachment"), key_time(), att, "step")
	commit()
	rebuild()


func set_slot_order_key(slot_name: String, order: int) -> void:
	var anim := current_anim()
	if anim.is_empty():
		return
	Chuckchu.set_key(RigEdit.track(anim, "slot", slot_name, "order"), key_time(), order, "step")
	commit()
	refresh_pose()
	timeline.queue_redraw()


## Drop from the 그리기 순서 list: display_index counts from the top (front) of the list.
## Slot names front first: this frame's order in 움직이기 (draw-order keys), else the setup order.
func draw_order_now(at_pose: Dictionary = {}) -> Array:
	if at_pose.is_empty():
		at_pose = pose
	var out: Array = []
	for i in range(rig["slots"].size() - 1, -1, -1):
		out.append(rig["slots"][i]["name"])
	if mode == "animate" and not current_anim().is_empty() and at_pose.has("slots"):
		var idx := {}
		for i in out.size():
			idx[out[i]] = i
		out.sort_custom(func(a, b):
			var oa: int = at_pose["slots"][a]["order"]
			var ob: int = at_pose["slots"][b]["order"]
			return oa > ob if oa != ob else idx[a] < idx[b])
	return out


## Spine-style draw order key: puts slot_name at display_index (0 = front) and keys the whole
## order at this frame (every slot gets an "order" key, held until the next draw-order key).
func key_draw_order(slot_name: String, display_index: int) -> void:
	var anim := current_anim()
	if anim.is_empty():
		return
	var order := draw_order_now()
	order.erase(slot_name)
	order.insert(clampi(display_index, 0, order.size()), slot_name)
	_key_order_list(order, frame())


func _key_order_list(order: Array, f: int) -> void:
	var anim := current_anim()
	var n := order.size()
	# before the first key a track holds that key's value; key the order frame 0 had so earlier
	# frames keep it (Spine: setup order until the first draw-order key)
	if f > 0:
		var o0 := draw_order_now(Chuckchu.sample_pose(rig, anim, 0.0))
		for i in n:
			var tr := RigEdit.track(anim, "slot", o0[i], "order")
			if tr.is_empty() or float(tr[0]["t"]) > f / fps() - 0.0005:  # no key on or before f yet
				Chuckchu.set_key(tr, 0.0, n - 1 - i, "step")
	for i in n:
		Chuckchu.set_key(RigEdit.track(anim, "slot", order[i], "order"), f / fps(), n - 1 - i, "step")
	commit()
	refresh_pose()
	order_list.refresh()
	timeline.queue_redraw()


## 현재 순서로 키 추가 (timeline menu on the 그리기 순서 row).
func key_draw_order_here(f: int) -> void:
	set_frame(f)
	_key_order_list(draw_order_now(), f)


func move_slot_to(slot_name: String, display_index: int) -> void:
	if mode == "animate":
		key_draw_order(slot_name, display_index)
		return
	var new_i: int = rig["slots"].size() - 1 - display_index
	if RigEdit.move_slot_to(rig, slot_name, new_i):
		commit()
		rebuild()


func _move_selected_slot(delta: int) -> void:
	if sel_type != "slot":
		return
	if mode == "animate":  # 앞으로 (+1) moves it up the list
		var i := draw_order_now().find(sel_name)
		key_draw_order(sel_name, i - delta)
		return
	RigEdit.move_slot(rig, sel_name, delta)
	commit()
	rebuild()


func _last_frame() -> void:
	var anim := current_anim()
	if not anim.is_empty():
		set_frame(Chuckchu.frame_count(rig, anim))


func _next_frame() -> void:
	var anim := current_anim()
	if not anim.is_empty():
		set_frame((frame() + 1) % (Chuckchu.frame_count(rig, anim) + 1))


func auto_bind_all() -> void:
	var n := RigEdit.auto_bind_slots(rig)
	commit()
	rebuild()
	show_message("이미지 %d개를 가장 가까운 본에 연결했습니다.\n잘못 연결된 이미지는 고른 뒤 오른쪽 '붙을 본'에서 바꾸세요." % n)


func _open_example() -> void:
	for p in [OS.get_executable_path().get_base_dir().path_join("samples/hero/hero." + EXT),
			ProjectSettings.globalize_path("res://").path_join("../samples/hero/hero." + EXT).simplify_path()]:
		if FileAccess.file_exists(p):
			open_path(p)
			return
	show_message("예제 파일(samples/hero/hero.%s)을 찾지 못했습니다." % EXT)


## 도움말 / F1: the guide (docs/guide.html + images, built into the exe under res://embed/guide)
## is written to the user folder and opened in the web browser.
func open_guide() -> String:
	var src := "res://embed/guide/"
	var files := FileAccess.get_file_as_string(src + "files.txt").split("\n", false)
	if files.is_empty():
		show_message("이 빌드에는 설명서가 들어 있지 않아요.")
		return ""
	var dest := OS.get_user_data_dir().path_join("guide")
	for rel in files:
		rel = rel.strip_edges()
		var data := FileAccess.get_file_as_bytes(src + rel + ".bin")
		var path := dest.path_join(rel)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			show_message("설명서를 풀지 못했어요:\n" + path)
			return ""
		f.store_buffer(data)
		f.close()
	var page := dest.path_join("guide.html")
	if not _no_recent:  # tests don't open a browser
		OS.shell_open(page)
	toast("설명서를 웹 브라우저로 열었어요.")
	return page


func create_bone(from: Vector2, to: Vector2) -> void:
	var parent := sel_name if sel_type == "bone" else ""
	if parent == "" and rig["bones"].size() > 0 and not Input.is_key_pressed(KEY_ALT):
		parent = rig["bones"][0]["name"]
	var n := RigEdit.add_bone(rig, parent, from, to)
	commit()
	sel_type = "bone"
	sel_name = n
	paint_bone = n
	rebuild()


func delete_selected() -> void:
	if mode != "setup":
		return
	delete_item(sel_type, sel_name)


# ---- mesh

func convert_to_mesh(slot_name: String, cell: int) -> void:
	var s := Chuckchu.find_slot(rig, slot_name)
	var an: String = s["attachment"]
	var a: Dictionary = s["attachments"].get(an, {})
	if a.is_empty():
		return
	var sprite: Dictionary = a if a["type"] == "sprite" else a.get("from_sprite", {})
	if sprite.is_empty() or not images.has(sprite["image"]):
		show_message("원본 이미지 정보가 없어 메시를 만들 수 없습니다.")
		return
	var g := Chuckchu.compute_globals(rig)
	var sg := RigEdit.sprite_global(rig, s, sprite, g)
	var m := MeshTools.grid_mesh(images[sprite["image"]], sprite["image"], cell, sg)
	if m["verts"].is_empty():
		show_message("이미지가 비어 있습니다.")
		return
	m["from_sprite"] = sprite.duplicate(true)
	MeshTools.auto_weights(rig, m, MeshTools.default_weight_bones(rig, s["bone"]), s["bone"])
	s["attachments"][an] = m
	paint_bone = s["bone"]
	commit()
	rebuild()


func mesh_to_sprite(slot_name: String) -> void:
	var s := Chuckchu.find_slot(rig, slot_name)
	var an: String = s["attachment"]
	var a: Dictionary = s["attachments"].get(an, {})
	if a.get("type", "") != "mesh" or not a.has("from_sprite"):
		return
	s["attachments"][an] = a["from_sprite"]
	commit()
	rebuild()


func auto_weight_selected() -> void:
	var s := selected_slot()
	var a := active_attachment(s)
	if a.get("type", "") != "mesh":
		return
	MeshTools.auto_weights(rig, a, MeshTools.default_weight_bones(rig, s["bone"]), s["bone"])
	commit()
	rebuild()


func paint_at(p: Vector2, subtract: bool) -> void:
	var s := selected_slot()
	var a := active_attachment(s)
	if a.get("type", "") != "mesh" or paint_bone == "":
		return
	var amt := brush_strength * 0.25 * (-1.0 if subtract else 1.0)
	if MeshTools.paint(rig, a, paint_bone, p, brush_radius, amt, s["bone"]):
		rebuild_preview_only()


# ================================================================ animations

func set_animation(n: String) -> void:
	if _ui_lock or not rig["animations"].has(n):
		return
	anim_name = n
	time = 0.0
	timeline.sel_keys.clear()
	rebuild()


func add_animation() -> void:
	var n := RigEdit.unique_name(rig["animations"].keys(), "anim")
	rig["animations"][n] = Chuckchu.new_animation(1.0)
	anim_name = n
	time = 0.0
	commit()
	rebuild()


func duplicate_animation() -> void:
	if not rig["animations"].has(anim_name):
		return
	var n := RigEdit.unique_name(rig["animations"].keys(), anim_name + "_copy")
	rig["animations"][n] = rig["animations"][anim_name].duplicate(true)
	anim_name = n
	commit()
	rebuild()


func delete_animation() -> void:
	if not rig["animations"].has(anim_name):
		return
	var do_delete := func():
		rig["animations"].erase(anim_name)
		if rig["animations"].is_empty():
			rig["animations"]["idle"] = Chuckchu.new_animation(1.0)
		anim_name = rig["animations"].keys()[0]
		commit()
		rebuild()
	confirm("애니메이션 '%s'을(를) 지울까요?" % anim_name, do_delete)


func rename_animation(new_name: String) -> void:
	new_name = RigEdit.clean_name(new_name)
	if new_name == anim_name or not rig["animations"].has(anim_name):
		return
	new_name = RigEdit.unique_name(rig["animations"].keys(), new_name)
	var renamed := {}
	for k in rig["animations"]:
		renamed[new_name if k == anim_name else k] = rig["animations"][k]
	rig["animations"] = renamed
	anim_name = new_name
	commit()
	rebuild()


func _on_anim_len(v: float) -> void:
	var anim := current_anim()
	if _ui_lock or anim.is_empty():
		return
	anim["length"] = v / fps()
	commit()
	refresh_pose()


func _set_anim_flag(flag: String, v: bool) -> void:
	var anim := current_anim()
	if _ui_lock or anim.is_empty():
		return
	anim[flag] = v
	commit()
	refresh_pose()


func toggle_play() -> void:
	if current_anim().is_empty():
		return
	playing = not playing
	_jsim = null  # the 흔들림 preview starts from rest each time
	if not playing:
		time = key_time()
	refresh_pose()
	inspector.rebuild()


func set_frame(f: int) -> void:
	var anim := current_anim()
	if anim.is_empty():
		return
	playing = false
	time = float(clampi(f, 0, Chuckchu.frame_count(rig, anim))) / fps()
	refresh_pose()
	inspector.rebuild()


func _process(delta: float) -> void:
	if not playing:
		return
	var anim := current_anim()
	if anim.is_empty():
		playing = false
		return
	var length := float(anim["length"])
	time += delta
	if time >= length:
		if anim["loop"]:
			time = fmod(time, length)
		else:
			time = length
			playing = false
	if jiggle_preview and not Jiggle.bones_of(rig).is_empty():
		if _jsim == null:
			_jsim = Jiggle.new_sim(rig, Jiggle.target_anim(anim))
			_jsim_acc = Jiggle.STEP
		_jsim_acc += delta
		var steps := 0
		while _jsim_acc >= Jiggle.STEP and steps < 8:
			_jsim.step(time)
			_jsim_acc -= Jiggle.STEP
			steps += 1
	refresh_pose()


# ---- timeline helpers (row = {"type","name"})

func timeline_move_keys(row: Dictionary, f_from: int, f_to: int) -> void:
	var anim := current_anim()
	RigEdit.move_keys(anim, row["type"], row["name"], f_from / fps(), f_to / fps())
	commit()
	refresh_pose()


func timeline_delete_keys(row: Dictionary, f: int) -> void:
	delete_keys_sel([{"type": row["type"], "name": row["name"], "frame": f}])


func timeline_set_interp(row: Dictionary, f: int, interp: String) -> void:
	RigEdit.set_interp(current_anim(), row["type"], row["name"], f / fps(), interp)
	commit()
	refresh_pose()
	inspector.rebuild()


func timeline_insert_key(row: Dictionary, f: int) -> void:
	set_frame(f)
	RigEdit.key_all(current_anim(), row["type"], row["name"], pose, key_time(), new_key_interp)
	commit()
	refresh_pose()
	inspector.rebuild()


## Every key of frame f (all rows) goes to the clipboard.
func copy_frame(f: int) -> void:
	var sel: Array = []
	for r in timeline.rows():
		if f in RigEdit.key_frames(current_anim(), r["type"], r["name"], fps()):
			sel.append({"type": r["type"], "name": r["name"], "frame": f})
	copy_keys(sel)


func paste_frame(f: int) -> void:
	paste_keys(f)


## Ctrl+C in 움직이기: the selected keys, or the whole current frame when nothing is selected.
func copy_selection_or_frame() -> void:
	if timeline.sel_keys.is_empty():
		copy_frame(frame())
		toast("프레임 %d의 키를 복사했어요. 붙여넣을 프레임으로 가서 Ctrl+V" % frame())
	else:
		copy_keys(timeline.sel_keys)
		toast("키 %d개를 복사했어요. 붙여넣을 프레임으로 가서 Ctrl+V" % timeline.sel_keys.size())


## Every property key of the selected (row, frame) cells: [{kind, item, prop, f, key}].
func _collect_keys(sel: Array) -> Array:
	var out: Array = []
	var anim := current_anim()
	for k in sel:
		if k["type"] == "draworder":
			for sn in anim["slots"]:
				for key in anim["slots"][sn].get("order", []):
					if roundi(float(key["t"]) * fps()) == int(k["frame"]):
						out.append({"kind": "slot", "item": sn, "prop": "order", "f": int(k["frame"]), "key": key})
			continue
		var tr := RigEdit.item_tracks(anim, k["type"], k["name"])
		var only: String = k.get("prop", "")
		for prop in tr:
			if only != "" and prop != only:
				continue
			for key in tr[prop]:
				if roundi(float(key["t"]) * fps()) == int(k["frame"]):
					out.append({"kind": k["type"], "item": k["name"], "prop": prop, "f": int(k["frame"]), "key": key})
	return out


func copy_keys(sel: Array) -> void:
	var got := _collect_keys(sel)
	if got.is_empty():
		return
	var first := 1 << 30
	for g in got:
		first = mini(first, g["f"])
	key_clip.clear()
	for g in got:
		key_clip.append({"kind": g["kind"], "item": g["item"], "prop": g["prop"], "df": g["f"] - first, "key": g["key"].duplicate(true)})


## Pastes the copied keys with the first one at frame `at`. Returns the pasted keys as a selection.
func paste_keys(at: int) -> Array:
	var anim := current_anim()
	if key_clip.is_empty() or anim.is_empty():
		return []
	var sel: Array = []
	for c in key_clip:
		var f: int = at + int(c["df"])
		var k: Dictionary = c["key"]
		Chuckchu.set_key(RigEdit.track(anim, c["kind"], c["item"], c["prop"]), f / fps(), k["v"].duplicate() if k["v"] is Array else k["v"], k["i"], k.get("c", []))
		var cell := {"type": c["kind"], "name": c["item"], "frame": f}
		if not timeline.is_selected_in(sel, cell):
			sel.append(cell)
	commit()
	refresh_pose()
	inspector.rebuild()
	return sel


## Moves (or copies) the selected keys by `delta` frames. Returns the new selection.
func timeline_move_selection(sel: Array, delta: int, copy: bool) -> Array:
	var got := _collect_keys(sel)
	if got.is_empty() or delta == 0:
		return sel
	var anim := current_anim()
	if not copy:  # lift every key first so keys moving past each other don't collide
		for g in got:
			var tr: Array = RigEdit.track(anim, g["kind"], g["item"], g["prop"])
			tr.erase(g["key"])
	for g in got:
		var k: Dictionary = g["key"]
		var f: int = maxi(0, g["f"] + delta)
		Chuckchu.set_key(RigEdit.track(anim, g["kind"], g["item"], g["prop"]), f / fps(), k["v"].duplicate() if k["v"] is Array else k["v"], k["i"], k.get("c", []))
	commit()
	refresh_pose()
	inspector.rebuild()
	var out: Array = []
	for k in sel:
		var nk: Dictionary = k.duplicate()
		nk["frame"] = maxi(0, int(k["frame"]) + delta)
		out.append(nk)
	return out


## Easing presets (CSS-style cubic-bezier x1, y1, x2, y2).
const CURVE_PRESETS := {
	"ease_in": [0.55, 0.06, 0.68, 0.19],   # 천천히 시작
	"ease_out": [0.22, 0.61, 0.36, 1.0],   # 천천히 멈춤
	"back": [0.18, 0.89, 0.32, 1.28],      # 살짝 넘쳤다 돌아옴
}


## Sets how the selected keys move on to their next key. interp: linear / ease / step / curve.
## soon = true while dragging a curve handle (one undo step once it settles).
func keys_set_interp(sel: Array, interp: String, curve: Array = [], soon := false) -> void:
	var got := _collect_keys(sel)
	if got.is_empty():
		return
	for g in got:
		var k: Dictionary = g["key"]
		k["i"] = interp
		if interp == "curve" and curve.size() == 4:
			k["c"] = curve.duplicate()
		else:
			k.erase("c")
	if soon:
		commit_soon()
	else:
		commit()
	refresh_pose()
	timeline.queue_redraw()


## [interp, curve] of the first of these keys ([] when none).
func keys_interp(sel: Array) -> Array:
	var got := _collect_keys(sel)
	if got.is_empty():
		return []
	var k: Dictionary = got[0]["key"]
	return [str(k.get("i", "linear")), k.get("c", [])]


## Deletes the keys of the selected cells. Matches keys by the frame they show on (rounded), so
## keys that sit between frames (made at another fps) go too.
func delete_keys_sel(sel: Array) -> void:
	var anim := current_anim()
	var got := _collect_keys(sel)
	if got.is_empty():
		return
	for g in got:
		var group: Dictionary = anim["bones"] if g["kind"] == "bone" else anim["slots"]
		var tr: Dictionary = group.get(g["item"], {})
		if tr.has(g["prop"]):
			tr[g["prop"]].erase(g["key"])
			if tr[g["prop"]].is_empty():
				tr.erase(g["prop"])
		if group.has(g["item"]) and group[g["item"]].is_empty():
			group.erase(g["item"])
	commit()
	refresh_pose()
	inspector.rebuild()


func delete_frame(f: int) -> void:
	RigEdit.delete_frame(current_anim(), f / fps())
	commit()
	refresh_pose()


# ================================================================ view

func zoom_step(at_world: Vector2, dir: int) -> void:
	var cur := camera.zoom.x
	var i := 0
	for k in ZOOMS.size():
		if absf(ZOOMS[k] - cur) < 0.01:
			i = k
	var ni := clampi(i + dir, 0, ZOOMS.size() - 1)
	var nz: float = ZOOMS[ni]
	camera.position = at_world - (at_world - camera.position) * (cur / nz)
	camera.zoom = Vector2(nz, nz)
	_update_status()
	overlay.queue_redraw()


func fit_view() -> void:
	var r := Rect2(-16, -16, 32, 32)
	var first := true
	for s in rig["slots"]:
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			var pts: Array = []
			if a["type"] == "sprite" and images.has(a["image"]):
				var sz := Vector2(images[a["image"]].get_size())
				var sg := RigEdit.sprite_global(rig, s, a, pose_g)
				for c in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
					pts.append(sg * (c * sz))
			elif a["type"] == "mesh":
				for i in range(0, a["verts"].size() - 1, 2):
					pts.append(Vector2(a["verts"][i], a["verts"][i + 1]))
			for p in pts:
				if first:
					r = Rect2(p, Vector2.ZERO)
					first = false
				else:
					r = r.expand(p)
	var vs := Vector2(viewport.size)
	var z := 1.0
	for zz in ZOOMS:
		if r.size.x * zz < vs.x * 0.8 and r.size.y * zz < vs.y * 0.8:
			z = zz
	camera.zoom = Vector2(z, z)
	camera.position = r.get_center().round()
	_update_status()
	overlay.queue_redraw()


# ================================================================ input

## 움직이기: Space plays/stops, Z / X step one frame back / forward. Handled first so a focused
## list or button can't swallow them; text fields keep their keys.
func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or mode != "animate" or k.ctrl_pressed or k.alt_pressed or k.meta_pressed:
		return
	if not (k.keycode in [KEY_SPACE, KEY_Z, KEY_X]) or (k.echo and k.keycode == KEY_SPACE):
		return
	var f := get_viewport().gui_get_focus_owner()
	if f is LineEdit or f is TextEdit:
		return
	for w in get_viewport().get_embedded_subwindows():
		if w.visible and (w.exclusive or w is Popup):
			return
	match k.keycode:
		KEY_SPACE:
			toggle_play()
		KEY_Z:
			step_frame(-1)
		KEY_X:
			step_frame(1)
	get_viewport().set_input_as_handled()


## One frame back / forward; wraps around like playback.
func step_frame(d: int) -> void:
	var anim := current_anim()
	if anim.is_empty():
		return
	var n := Chuckchu.frame_count(rig, anim)
	set_frame(posmod(frame() + d, n + 1))


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	if k.echo and not (k.keycode in [KEY_LEFT, KEY_RIGHT, KEY_COMMA, KEY_PERIOD]):
		return
	var handled := true
	if k.ctrl_pressed:
		match k.keycode:
			KEY_Z:
				if k.shift_pressed:
					redo()
				else:
					undo()
			KEY_Y:
				redo()
			KEY_S:
				save()
			KEY_O:
				_ask_open()
			KEY_N:
				_ask_new()
			KEY_C:
				if mode == "animate":
					copy_selection_or_frame()
			KEY_V:
				if mode == "animate":
					timeline.sel_keys = paste_keys(frame())
					timeline.queue_redraw()
				elif sel_type == "slot":
					paste_swap_image(sel_name)
			_:
				handled = false
	else:
		match k.keycode:
			KEY_R:
				set_tool(Tool.ROTATE)
			KEY_G, KEY_T:
				set_tool(Tool.MOVE)
			KEY_S:
				set_tool(Tool.SCALE)
			KEY_B:
				set_tool(Tool.BONE)
			KEY_K:
				set_tool(Tool.IK)
			KEY_W:
				set_tool(Tool.WEIGHT)
			KEY_TAB:
				set_mode({"setup": "animate", "animate": "light", "light": "setup"}[mode])
			KEY_SPACE:
				toggle_play()
			KEY_LEFT, KEY_COMMA:
				set_frame(frame() - 1)
			KEY_RIGHT, KEY_PERIOD:
				var anim := current_anim()
				if not anim.is_empty():
					var n := Chuckchu.frame_count(rig, anim)
					set_frame((frame() + 1) % (n + 1))
			KEY_END:
				_last_frame()
			KEY_HOME:
				set_frame(0)
			KEY_ESCAPE:
				select("", "")
			KEY_DELETE, KEY_BACKSPACE:
				if mode == "animate" and not timeline.sel_keys.is_empty():
					delete_keys_sel(timeline.sel_keys)
					timeline.clear_selection()
				else:
					delete_selected()
			KEY_O:
				_toggle_onion()
			KEY_H:
				_toggle_bones()
			KEY_F:
				fit_view()
			KEY_F1:
				open_guide()
			_:
				handled = false
	if handled:
		get_viewport().set_input_as_handled()


func release_ui_focus() -> void:
	var f := get_viewport().gui_get_focus_owner()
	if f:
		f.release_focus()


func _on_tree_selected() -> void:
	if _ui_lock:
		return
	var it := tree.get_selected()
	if it == null:
		return
	var md: Dictionary = it.get_metadata(0)
	# Deferred: select() rebuilds the tree, which Godot refuses (and then crashes) mid-click.
	select.call_deferred(md["type"], md["name"])


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and tree != null:
		tree.drop_mode_flags = 0
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if dirty:
			_ask_save_before_quit()
		else:
			get_tree().quit()


# ================================================================ dialogs

func show_message(text: String) -> void:
	var d := AcceptDialog.new()
	d.dialog_text = text
	d.title = "척추뼈"
	_style_dialog_buttons(d, d.get_ok_button())
	add_child(d)
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	d.popup_centered()


## Square dialog buttons; the first one passed is the main action.
func _style_dialog_buttons(d: AcceptDialog, primary: Button) -> void:
	for b in d.find_children("*", "Button", true, false):
		b.theme_type_variation = "DialogPrimary" if b == primary else "DialogButton"
		b.custom_minimum_size = Vector2(72, 28)


var _quit_after_save := false
var close_dialog: AcceptDialog


## Closing with unsaved changes: 저장 / 저장하지 않고 종료 / 취소.
func _ask_save_before_quit() -> void:
	if close_dialog != null and is_instance_valid(close_dialog):
		close_dialog.popup_centered()
		return
	var d := AcceptDialog.new()
	close_dialog = d
	d.title = "척추뼈"
	var n := project_path.get_file() if project_path != "" else "제목 없음"
	d.dialog_text = "'%s'에 저장하지 않은 변경이 있어요.
저장하고 끌까요?" % n
	d.ok_button_text = "저장"
	d.add_button("저장하지 않고 종료", true, "discard")
	var cancel := d.add_cancel_button("취소")
	d.get_ok_button().get_parent().move_child(cancel, -1)
	_style_dialog_buttons(d, d.get_ok_button())
	add_child(d)
	d.confirmed.connect(func():
		d.queue_free()
		_quit_after_save = true
		save()
		if not dirty:
			get_tree().quit())
	d.custom_action.connect(func(action):
		if action == "discard":
			get_tree().quit())
	d.canceled.connect(d.queue_free)
	d.popup_centered()


func confirm(text: String, cb: Callable) -> void:
	var d := ConfirmationDialog.new()
	d.dialog_text = text
	d.title = "척추뼈"
	d.ok_button_text = "예"
	d.cancel_button_text = "아니오"
	_style_dialog_buttons(d, d.get_ok_button())
	add_child(d)
	d.confirmed.connect(func(): d.queue_free(); cb.call())
	d.canceled.connect(d.queue_free)
	d.popup_centered()


func _file_dialog(file_mode: int, filters: PackedStringArray, title: String, cb: Callable, current_file: String = "") -> void:
	var d := FileDialog.new()
	d.file_mode = file_mode
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.filters = filters
	d.title = title
	d.use_native_dialog = true
	if project_path != "":
		d.current_dir = project_path.get_base_dir()
	if current_file != "":
		d.current_file = current_file
	add_child(d)
	if file_mode == FileDialog.FILE_MODE_OPEN_FILES:
		d.files_selected.connect(func(paths): d.queue_free(); cb.call(Array(paths)))
	elif file_mode == FileDialog.FILE_MODE_OPEN_DIR:
		d.dir_selected.connect(func(p): d.queue_free(); cb.call(p))
	else:
		d.file_selected.connect(func(p): d.queue_free(); cb.call(p))
	d.canceled.connect(func():
		_quit_after_save = false  # the save picker was closed: stay open
		d.queue_free())
	d.popup_centered_ratio(0.6)


static func is_project_file(p: String) -> bool:
	var e := p.get_extension().to_lower()
	return e == EXT or e == "pxb"


# ---------------------------------------------------------------- recent files

const RECENT_MAX := 10


## Recently opened / saved project files, newest first, only ones that still exist.
## A freshly built exe starts with an empty recent list: the exe's file time is remembered and a
## different one clears [recent]. Runs from the editor / tests are left alone.
func _reset_recent_if_new_build() -> void:
	if _no_recent or not OS.has_feature("template"):
		return
	var stamp := str(FileAccess.get_modified_time(OS.get_executable_path()))
	var cf := ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	if str(cf.get_value("recent", "build", "")) == stamp:
		return
	cf.set_value("recent", "files", [])
	cf.set_value("recent", "build", stamp)
	cf.save(Ui.SETTINGS_PATH)


func recent_files() -> Array:
	var cf := ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	var out: Array = []
	for p in cf.get_value("recent", "files", []):
		if FileAccess.file_exists(str(p)):
			out.append(str(p))
	return out


func _remember_recent(path: String) -> void:
	if _no_recent or path == "":
		return
	path = path.simplify_path()
	var cf := ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	var list: Array = cf.get_value("recent", "files", [])
	list = list.filter(func(q): return str(q).to_lower() != path.to_lower())
	list.push_front(path)
	cf.set_value("recent", "files", list.slice(0, RECENT_MAX))
	cf.save(Ui.SETTINGS_PATH)
	_refresh_recent()


func _on_recent_menu(i: int) -> void:
	var files := recent_files()
	if i < files.size():
		_open_recent(files[i])


func _open_recent(path: String) -> void:
	if not FileAccess.file_exists(path):
		show_message("파일을 찾을 수 없어요:\n" + path)
		_refresh_recent()
		return
	if dirty:
		confirm("저장하지 않은 변경 사항이 있습니다. 그래도 열까요?", open_path.bind(path))
	else:
		open_path(path)


## Start card list + 파일 > 최근 파일 submenu.
func _refresh_recent() -> void:
	var files := recent_files()
	if recent_menu != null:
		recent_menu.clear()
		for i in files.size():
			recent_menu.add_item(files[i].get_file() + "    " + files[i].get_base_dir(), i)
		if files.is_empty():
			recent_menu.add_item("(아직 없어요)", 999)
			recent_menu.set_item_disabled(0, true)
	if recent_box == null:
		return
	for c in recent_box.get_children():
		c.queue_free()
	if files.is_empty():
		var l := _label("아직 연 파일이 없어요. 저장하거나 연 파일이 여기에 생겨요.", "MuteLabel")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		recent_box.add_child(l)
		return
	for p in files.slice(0, 8):
		var b := Button.new()
		b.theme_type_variation = "GhostButton"
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = p
		b.custom_minimum_size = Vector2(0, 40)
		b.pressed.connect(_open_recent.bind(p))
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		col.offset_left = 10
		col.offset_right = -10
		var n := _label(p.get_file())
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(n)
		var d := _label(p.get_base_dir(), "MuteLabel")
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(d)
		b.add_child(col)
		recent_box.add_child(b)


func _toggle_onion() -> void:
	onion = not onion
	onion_check.set_pressed_no_signal(onion)
	rebuild()


func _toggle_bones() -> void:
	show_bones = not show_bones
	bones_chip.set_pressed_no_signal(show_bones)
	overlay.queue_redraw()


func _on_file_menu(id: int) -> void:
	if id >= 100:
		set_ui_theme(Ui.ORDER[id - 100])
		return
	match id:
		20:
			undo()
		21:
			redo()
		22:
			if mode == "animate":
				copy_selection_or_frame()
		23:
			if mode == "animate":
				timeline.sel_keys = paste_keys(frame())
				timeline.queue_redraw()
			elif sel_type == "slot":
				paste_swap_image(sel_name)
		24:
			if mode == "animate" and not timeline.sel_keys.is_empty():
				delete_keys_sel(timeline.sel_keys)
				timeline.clear_selection()
			else:
				delete_selected()
		25:
			select("", "")
		30:
			fit_view()
		31:
			_toggle_bones()
		32:
			_toggle_onion()
		40:
			open_guide()
		0:
			_ask_new()
		1:
			_ask_open()
		2:
			save()
		3:
			save_as()
		4:
			_ask_import_images("")
		5:
			_file_dialog(FileDialog.FILE_MODE_OPEN_DIR, PackedStringArray(), "이미지 폴더 선택", func(p): import_images([p], ""))
		6:
			_ask_engine_export()
		8:
			_open_example()
		7:
			_file_dialog(FileDialog.FILE_MODE_OPEN_DIR, PackedStringArray(), "스프라이트시트를 저장할 폴더", bake_sheets)


func _ask_new() -> void:
	if dirty:
		confirm("저장하지 않은 변경 사항이 있습니다. 새로 만들까요?", new_project)
	else:
		new_project()


func _ask_open() -> void:
	var go := func():
		_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, PackedStringArray(["*.%s, *.pxb ; 척추뼈 캐릭터" % EXT]), "열기", open_path)
	if dirty:
		confirm("저장하지 않은 변경 사항이 있습니다. 다른 파일을 열까요?", go)
	else:
		go.call()


func _ask_import_images(into_slot: String) -> void:
	_file_dialog(FileDialog.FILE_MODE_OPEN_FILES, PackedStringArray(["*.png, *.svg, *.aseprite, *.ase ; PNG / SVG / Aseprite", "*.png ; PNG", "*.svg ; SVG (벡터, 1배율 픽셀로 변환)", "*.aseprite, *.ase ; Aseprite"]), "이미지 가져오기",
		func(paths): import_images(paths, into_slot))


func _on_files_dropped(files: PackedStringArray) -> void:
	var pngs: Array = []
	for f in files:
		if is_project_file(f):
			open_path(f)
			return
		pngs.append(f)
	var into := sel_name if (sel_type == "slot" and Input.is_key_pressed(KEY_SHIFT)) else ""
	import_images(pngs, into)


# ================================================================ files

func new_project() -> void:
	rig = Chuckchu.new_rig()
	hidden_items.clear()
	locked_items.clear()
	project_path = ""
	images.clear()
	textures.clear()
	sel_type = ""
	sel_name = ""
	anim_name = ""
	time = 0.0
	mode = "setup"
	lighting.reset()
	_reset_history()
	rebuild()


func open_path(path: String) -> void:
	var r := Chuckchu.load_file(path)
	if r.is_empty():
		show_message("파일을 열 수 없습니다:\n" + path)
		return
	hidden_items.clear()
	for k in r.get("hidden", []):
		hidden_items[k] = true
	r.erase("hidden")
	locked_items.clear()
	for k in r.get("locked", []):
		locked_items[k] = true
	r.erase("locked")
	rig = r
	project_path = path
	images.clear()
	textures.clear()
	var base := path.get_base_dir()
	for n in rig["images"]:
		var p := Chuckchu.image_path(rig, n, base)
		if p != "" and FileAccess.file_exists(p):
			var img := Image.load_from_file(p)
			if img:
				img.convert(Image.FORMAT_RGBA8)
				images[n] = img
				textures[n] = ImageTexture.create_from_image(img)
	sel_type = ""
	sel_name = ""
	anim_name = rig["animations"].keys()[0] if rig["animations"].size() > 0 else ""
	time = 0.0
	mode = "setup"
	lighting.load_maps(base)
	_reset_history()
	rebuild()
	fit_view.call_deferred()
	_remember_recent(path)
	check_sources.call_deferred()  # pick up edits made to the art while the file was closed


func save() -> void:
	if project_path == "":
		save_as()
	else:
		if _write_project(project_path, true):
			dirty = false
			_update_title()


func save_as() -> void:
	_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, PackedStringArray(["*.%s ; 척추뼈 캐릭터" % EXT]), "저장",
		_save_as_done, rig["name"] + "." + EXT)


func _save_as_done(p: String) -> void:
	if not p.to_lower().ends_with("." + EXT):
		p += "." + EXT
	if _write_project(p, true):
		project_path = p
		dirty = false
		_update_title()
		_remember_recent(p)
		if _quit_after_save:
			get_tree().quit()


## Writes <path> and its images/ folder. Returns success.
func _write_project(path: String, adopt_paths: bool) -> bool:
	var dir := path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(dir.path_join("images"))
	var out := rig.duplicate(true)
	if not hidden_items.is_empty():
		out["hidden"] = hidden_items.keys()
	if not locked_items.is_empty():
		out["locked"] = locked_items.keys()
	for n in rig["images"]:
		var rel := "images/%s.png" % n
		if images.has(n):
			var err: Error = images[n].save_png(dir.path_join(rel))
			if err != OK:
				show_message("이미지를 저장하지 못했습니다: " + rel)
				return false
		out["images"][n] = rel
	lighting.save_maps(dir, out)
	if adopt_paths:
		rig["images"] = out["images"].duplicate()
	if Chuckchu.save_file(out, path) != OK:
		show_message("저장하지 못했습니다:\n" + path)
		return false
	return true


# ---------------------------------------------------------------- export into a Unity / Godot project

var export_dialog: AcceptDialog


## Name used for the exported folder / file: the saved file's name, else the character name.
func export_name() -> String:
	var n: String = project_path.get_file().get_basename() if project_path != "" else str(rig["name"])
	return RigEdit.clean_name(n)


## Writes the character into the project and (optionally) installs / updates the importer.
## dir can be the project folder or any folder inside it. Returns "" or an error message.
func export_to_engine(engine: String, dir: String, install := true) -> String:
	var root := EngineExport.find_root(engine, dir)
	if root == "":
		return "고른 폴더에서 %s 프로젝트를 찾지 못했어요.\n%s" % [EngineExport.NAMES[engine],
			"Assets와 ProjectSettings 폴더가 있는 프로젝트 폴더(또는 그 안의 아무 폴더)를 골라 주세요." if engine == "unity"
			else "project.godot 파일이 있는 프로젝트 폴더(또는 그 안의 아무 폴더)를 골라 주세요."]
	if install:
		var err := EngineExport.install_importer(engine, root)
		if err != "":
			return err
	var folder := EngineExport.character_dir(engine, root, export_name())
	if not _write_project(folder.path_join(export_name() + "." + EXT), false):
		return "캐릭터를 쓰지 못했어요: " + folder
	if not _no_recent:
		var cf := ConfigFile.new()
		cf.load(Ui.SETTINGS_PATH)
		cf.set_value("export", "engine", engine)
		cf.set_value("export", engine + "_root", root)
		cf.save(Ui.SETTINGS_PATH)
	return ""


func _ask_engine_export() -> void:
	var cf := ConfigFile.new()
	cf.load(Ui.SETTINGS_PATH)
	var state := {"engine": str(cf.get_value("export", "engine", "unity"))}
	var d := AcceptDialog.new()
	d.title = "Unity / Godot 프로젝트로 내보내기"
	d.ok_button_text = "내보내기"
	d.add_cancel_button("취소")
	d.min_size = Vector2i(480, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	d.add_child(vb)
	vb.add_child(_label("엔진", "SectionLabel"))
	var engine_btns := {}
	var path_edit := LineEdit.new()
	var status := _label("", "SubLabel")
	status.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	status.custom_minimum_size = Vector2(460, 0)
	var install := _check("임포터도 설치 / 최신으로 업데이트", true, "프로젝트에 척추뼈 임포터를 넣어요. 이미 있으면 새 버전으로 바꿔요.", func(_v): pass)
	var refresh := func():
		var e: String = state["engine"]
		var root := EngineExport.find_root(e, path_edit.text.strip_edges())
		if path_edit.text.strip_edges() == "":
			status.text = "프로젝트 폴더를 골라 주세요. 프로젝트 안의 아무 폴더를 골라도 찾아가요."
			status.add_theme_color_override("font_color", Ui.c("sub"))
		elif root == "":
			status.text = "여기서 %s 프로젝트를 찾지 못했어요. %s" % [EngineExport.NAMES[e],
				"(Assets와 ProjectSettings 폴더가 있는 곳)" if e == "unity" else "(project.godot 파일이 있는 곳)"]
			status.add_theme_color_override("font_color", Ui.c("danger"))
		else:
			var dest := EngineExport.character_dir(e, root, export_name())
			status.text = "프로젝트: %s\n캐릭터 → %s/%s/" % [root, EngineExport.CHAR_DIR[e], export_name()]
			if e == "godot":
				status.text += "\n임포터 → addons/chuckchu/ (플러그인도 자동으로 켜요)"
			else:
				status.text += "\n임포터 → Assets/Chuckchu/Editor/"
			if DirAccess.dir_exists_absolute(dest):
				status.text += "\n같은 이름의 캐릭터가 있어서 새 내용으로 덮어써요."
			status.add_theme_color_override("font_color", Ui.c("text"))
		d.get_ok_button().disabled = root == ""
		d.reset_size.call_deferred()  # fit the window to the text
	var set_engine := func(e: String):
		state["engine"] = e
		path_edit.text = str(cf.get_value("export", e + "_root", ""))
		refresh.call()
	var seg := _segmented([
		["unity", "Unity", "Unity 프로젝트", func(): set_engine.call("unity")],
		["godot", "Godot", "Godot 4 프로젝트", func(): set_engine.call("godot")],
	], ButtonGroup.new(), engine_btns)
	seg.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	vb.add_child(seg)
	vb.add_child(_label("프로젝트 폴더", "SectionLabel"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_edit.placeholder_text = "예: C:/Games/MyGame"
	path_edit.text_changed.connect(func(_t): refresh.call())
	row.add_child(path_edit)
	row.add_child(_btn("폴더 선택...", func():
		_file_dialog(FileDialog.FILE_MODE_OPEN_DIR, PackedStringArray(), "%s 프로젝트 폴더 선택" % EngineExport.NAMES[state["engine"]], func(p):
			path_edit.text = p
			refresh.call())))
	vb.add_child(row)
	vb.add_child(status)
	vb.add_child(install)
	d.confirmed.connect(func():
		var err := export_to_engine(state["engine"], path_edit.text.strip_edges(), install.button_pressed)
		d.queue_free()
		if err != "":
			show_message(err)
		elif state["engine"] == "godot":
			show_message("Godot 프로젝트로 내보냈어요.\n%s/%s/%s.%s\n\nGodot 에디터가 열려 있었다면 프로젝트를 다시 열어 주세요. 플러그인이 켜지고 캐릭터가 씬으로 들어와요." % [EngineExport.CHAR_DIR["godot"], export_name(), export_name(), EXT])
		else:
			show_message("Unity 프로젝트로 내보냈어요.\n%s/%s/%s.%s\n\nUnity로 돌아가면 자동으로 프리팹과 애니메이션이 만들어져요." % [EngineExport.CHAR_DIR["unity"], export_name(), export_name(), EXT]))
	d.canceled.connect(d.queue_free)
	add_child(d)
	_style_dialog_buttons(d, d.get_ok_button())
	export_dialog = d
	engine_btns[state["engine"]].button_pressed = true
	set_engine.call(state["engine"])
	d.popup_centered()


## Plain folder copy (still used by tests / scripts).
func export_copy(dir: String) -> void:
	var folder := dir.path_join(RigEdit.clean_name(rig["name"]))
	var path := folder.path_join(RigEdit.clean_name(rig["name"]) + "." + EXT)
	if _write_project(path, false):
		show_message("내보냈습니다:\n" + path + "\n\nUnity: 이 폴더를 Assets 안에 두면 자동으로 프리팹이 만들어집니다.\nGodot: addons/chuckchu을 켜면 .chuckchu 파일이 씬으로 임포트됩니다.")


func bake_sheets(dir: String) -> void:
	if rig["animations"].is_empty():
		show_message("굽기 전에 애니메이션을 만드세요.")
		return
	var msg: String = await Baker.bake(self, rig, tex_for, images, dir)
	show_message(msg)


static func _is_picture(path: String) -> bool:
	return path.get_extension().to_lower() in ["png", "svg"]


## PNG as is. SVG (vector) is turned into pixels at 1 SVG unit = 1 px, like any other part:
## bones, meshes, the importers and the sprite sheet all work on pixel images.
static func load_picture(path: String) -> Image:
	if path.get_extension().to_lower() == "svg":
		var buf := FileAccess.get_file_as_bytes(path)
		if buf.is_empty():
			return null
		var img := Image.new()
		if img.load_svg_from_buffer(buf, 1.0) != OK:
			return null
		return img
	return Image.load_from_file(path)


static func _is_aseprite(path: String) -> bool:
	var l := path.to_lower()
	return l.ends_with(".aseprite") or l.ends_with(".ase")


## paths: PNG / Aseprite files or folders. into_slot != "" adds them as swap images of that slot.
## Aseprite files open a layer picker first.
func import_images(paths: Array, into_slot: String) -> void:
	var files: Array = []
	for p in paths:
		if DirAccess.dir_exists_absolute(p):
			var names: Array = Array(DirAccess.get_files_at(p))
			names.sort()
			for f in names:
				if _is_picture(f) or _is_aseprite(f):
					files.append(p.path_join(f))
		elif _is_picture(str(p)) or _is_aseprite(str(p)):
			files.append(p)
	var items: Array = []
	var ase_files: Array = []
	for f in files:
		if _is_aseprite(f):
			ase_files.append(f)
			continue
		var img := load_picture(f)
		if img != null:
			items.append([f.get_file().get_basename(), img, {"kind": "png", "path": f}])
	if not items.is_empty():
		add_images(items, into_slot)
	_pick_aseprite_queue(ase_files, into_slot)


## Opens the layer picker for each Aseprite file, one after another.
func _pick_aseprite_queue(queue: Array, into_slot: String) -> void:
	if queue.is_empty():
		return
	var path: String = queue.pop_front()
	var doc := AsepriteReader.read(path)
	if doc["error"] != "":
		show_message("Aseprite 파일을 읽지 못했습니다: %s\n%s" % [path.get_file(), doc["error"]])
		_pick_aseprite_queue(queue, into_slot)
		return
	var d = AsepritePicker.new()
	add_child(d)
	d.source_path = path
	d.setup(doc, path.get_file())
	d.picked.connect(func(items):
		add_images(items, into_slot)
		_pick_aseprite_queue(queue, into_slot))
	d.canceled.connect(func():
		d.queue_free()
		_pick_aseprite_queue(queue, into_slot))
	d.popup_centered()
	active_picker = d


## items: [[name, Image, source?, maps?, swaps?], ...] back to front. Images keep their position
## on the shared canvas. swaps (Aseprite layers grouped in the picker) become extra images of the
## part made from that item.
func add_images(items: Array, into_slot: String) -> void:
	if items.is_empty():
		return
	var target := Chuckchu.find_slot(rig, into_slot)
	var last_slot := ""
	var last_added := ""
	for it in items:
		var r := _add_one_image(it, target)
		if r.is_empty():
			continue
		last_added = r["image"]
		var slot: Dictionary = r["slot"]
		last_slot = slot["name"]
		if it.size() > 4:
			for sw in it[4]:
				_add_one_image(sw, slot)
	if last_added == "":
		show_message("가져올 그림이 없습니다. 선택한 레이어가 모두 비어 있어요.")
		return
	commit()
	if target.is_empty() and last_slot != "":
		sel_type = "slot"
		sel_name = last_slot
	rebuild()
	if target.is_empty():
		fit_view()


## One image (cropped to its pixels, placed by its spot on the full canvas). Into `target` as an
## extra image when given, else as a new part. Returns {"image", "slot"} or {} when it was empty.
func _add_one_image(it: Array, target: Dictionary) -> Dictionary:
	var img: Image = it[1]
	img.convert(Image.FORMAT_RGBA8)
	var full := Vector2(img.get_size())
	var used := img.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return {}  # fully transparent (empty layer)
	var center := Vector2(used.position) + Vector2(used.size) * 0.5 - full * 0.5
	var iname := _register_image(RigEdit.clean_name(it[0]), img.get_region(used))
	if it.size() > 2 and it[2] != null:
		var src: Dictionary = it[2].duplicate()
		src["center"] = [center.x, center.y]
		src["rect"] = [used.position.x, used.position.y, used.size.x, used.size.y]
		src["mtime"] = FileAccess.get_modified_time(src["path"])
		rig["sources"][iname] = src
	if it.size() > 3 and it[3] != null:  # painted normal / light mask layers from Aseprite
		var maps: Dictionary = it[3]
		var nm: Image = maps["normal"].get_region(used) if maps.get("normal") != null else null
		var mk: Image = maps["mask"].get_region(used) if maps.get("mask") != null else null
		if nm != null or mk != null:
			lighting.set_layer_maps(iname, nm, mk)
	lighting.regen(iname)
	var slot: Dictionary = target
	if slot.is_empty():
		if rig["bones"].is_empty():
			rig["bones"].append(Chuckchu.new_bone("root"))
		var bone: String = sel_name if sel_type == "bone" else rig["bones"][0]["name"]
		if sel_type == "slot":
			bone = selected_slot()["bone"]
		slot = Chuckchu.new_slot(RigEdit.unique_name(RigEdit.slot_names(rig), iname), bone)
		rig["slots"].append(slot)
	_attach_image(slot, iname, Transform2D(0.0, center), target.is_empty())
	return {"image": iname, "slot": slot}


## Stores a (cropped) image under a free name based on `base`. Returns the name.
func _register_image(base: String, img: Image) -> String:
	var iname := RigEdit.unique_name(rig["images"].keys(), base)
	images[iname] = img
	textures[iname] = ImageTexture.create_from_image(img)
	rig["images"][iname] = ""
	return iname


## Adds image `iname` to `slot`, placed at the world transform `world` (image centre).
func _attach_image(slot: Dictionary, iname: String, world: Transform2D, make_active: bool) -> String:
	var g := Chuckchu.compute_globals(rig)
	var att := Chuckchu.new_sprite_attachment(iname)
	var bg: Transform2D = g.get(slot["bone"], Transform2D.IDENTITY)
	Chuckchu.xf_to_dict(bg.affine_inverse() * world, att)
	var an := RigEdit.unique_name(slot["attachments"].keys(), iname)
	slot["attachments"][an] = att
	if slot["attachment"] == "" or make_active:
		slot["attachment"] = an
	return an


## 클립보드에서 교체용 이미지 붙여넣기: the copied picture becomes an extra image of the part, named
## <part>_2, _3 ... A copy of the whole Aseprite canvas lands exactly where the layer is; a copied
## selection is centred on the image the part shows now (same rotation and scale).
func paste_swap_image(slot_name: String) -> bool:
	var slot := Chuckchu.find_slot(rig, slot_name)
	if slot.is_empty():
		return false
	if not DisplayServer.clipboard_has_image():
		toast("클립보드에 이미지가 없어요. Aseprite에서 Ctrl+C로 복사한 뒤 다시 눌러 주세요.")
		return false
	var img := DisplayServer.clipboard_get_image()
	if img == null or img.is_empty():
		toast("클립보드 이미지를 읽지 못했어요.")
		return false
	img.convert(Image.FORMAT_RGBA8)
	var used := img.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		toast("복사한 이미지가 투명해서 붙여넣을 게 없어요.")
		return false
	var cur: Dictionary = slot["attachments"].get(slot["attachment"], {})
	var g := Chuckchu.compute_globals(rig)
	var bg: Transform2D = g.get(slot["bone"], Transform2D.IDENTITY)
	var world := Transform2D.IDENTITY
	var src: Dictionary = rig["sources"].get(cur.get("image", ""), {})
	var canvas := Vector2.ZERO
	if src.has("center") and src.has("rect"):
		var rc: Array = src["rect"]
		canvas = 2.0 * (Vector2(rc[0], rc[1]) + Vector2(rc[2], rc[3]) * 0.5 - Vector2(src["center"][0], src["center"][1]))
	if canvas != Vector2.ZERO and Vector2(img.get_size()).is_equal_approx(canvas.round()):
		# whole canvas: same spot as the layers it was imported with
		world = Transform2D(0.0, Vector2(used.position) + Vector2(used.size) * 0.5 - canvas * 0.5)
	elif cur.get("type", "") == "sprite":
		world = bg * Chuckchu.local_xf(cur)
	else:
		world = bg
	var base: String = slot_name
	var iname := _register_image(base, img.get_region(used))
	lighting.regen(iname)
	_attach_image(slot, iname, world, false)
	commit()
	rebuild()
	toast("'%s' 교체용 이미지로 붙여넣었어요. '기본 이미지'나 애니메이션에서 골라 쓰세요." % iname)
	return true


# ================================================================ live reload of source files

## Called every second: if an Aseprite/PNG file an image came from was saved, re-read it.
func check_sources() -> void:
	var by_path := {}
	for n in rig["sources"]:
		var src: Dictionary = rig["sources"][n]
		if not images.has(n) or not FileAccess.file_exists(src.get("path", "")):
			continue
		var mt := FileAccess.get_modified_time(src["path"])
		if mt != 0 and mt != int(src.get("mtime", 0)):
			if not by_path.has(src["path"]):
				by_path[src["path"]] = []
			by_path[src["path"]].append(n)
	if by_path.is_empty():
		return
	var updated := PackedStringArray()
	var missing := PackedStringArray()
	for path in by_path:
		var mt := FileAccess.get_modified_time(path)
		var doc := {}
		if _is_aseprite(path):
			doc = AsepriteReader.read(path)
			if doc["error"] != "":
				continue  # probably still being written; try again next tick
		for n in by_path[path]:
			var src: Dictionary = rig["sources"][n]
			var full: Image = null
			if doc.is_empty():
				full = load_picture(path)
			else:
				var li := _find_layer(doc, src)
				if li >= 0:
					full = AsepriteReader.layer_image(doc, li, mini(int(src.get("frame", 0)), doc["frames"].size() - 1))
			src["mtime"] = mt
			if full == null:
				missing.append(n)
				continue
			var changed := _replace_image(n, full)
			if not doc.is_empty() and (src.has("normal_layer") or src.has("mask_layer")):
				if lighting.set_layer_maps(n, _map_layer(doc, src, "normal_layer"), _map_layer(doc, src, "mask_layer")):
					changed = true
			if changed:
				lighting.regen(n)
				updated.append(n)
	if updated.is_empty() and missing.is_empty():
		return  # file saved but these layers did not change
	if not updated.is_empty():
		commit()
		rebuild()
	var msg := ""
	if not updated.is_empty():
		msg = "원본이 바뀌어 갱신했어요: " + ", ".join(updated)
	if not missing.is_empty():
		msg += ("   " if msg != "" else "") + "레이어를 찾지 못했어요: " + ", ".join(missing)
	toast(msg)


## A painted normal/mask layer (<layer>_n / <layer>_m) cropped to the image's current rect, or null.
func _map_layer(doc: Dictionary, src: Dictionary, key: String) -> Image:
	if not src.has(key):
		return null
	var li := _find_layer(doc, {"layer": src[key], "group": src.get("group", "")})
	if li < 0:
		return null
	var full := AsepriteReader.layer_image(doc, li, mini(int(src.get("frame", 0)), doc["frames"].size() - 1))
	var r: Array = src["rect"]
	return full.get_region(Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])))


static func _find_layer(doc: Dictionary, src: Dictionary) -> int:
	var fallback := -1
	for l in doc["layers"]:
		if l["type"] != AsepriteReader.TYPE_NORMAL or l["name"] != src.get("layer", ""):
			continue
		if l["group_path"] == src.get("group", ""):
			return l["index"]
		fallback = l["index"]  # same name, moved to another group
	return fallback


## Swaps in a new full-canvas image and keeps every attachment that uses it lined up with the canvas.
## Returns false when the picture is identical (nothing to do).
func _replace_image(n: String, full: Image) -> bool:
	full.convert(Image.FORMAT_RGBA8)
	var src: Dictionary = rig["sources"][n]
	var used := full.get_used_rect()
	var cropped: Image
	var center: Vector2
	if used.size.x <= 0 or used.size.y <= 0:  # layer erased: keep the slot, show nothing
		cropped = Image.create(1, 1, false, Image.FORMAT_RGBA8)
		cropped.fill(Color(0, 0, 0, 0))
		center = Vector2(src["center"][0], src["center"][1])
		used = Rect2i(int(src["rect"][0]), int(src["rect"][1]), 1, 1)
	else:
		cropped = full.get_region(used)
		center = Vector2(used.position) + Vector2(used.size) * 0.5 - Vector2(full.get_size()) * 0.5
	var delta := center - Vector2(src["center"][0], src["center"][1])
	var uv_shift := Vector2(src["rect"][0], src["rect"][1]) - Vector2(used.position)
	var old: Image = images.get(n)
	if old != null and delta.length_squared() < 0.0001 and old.get_size() == cropped.get_size() \
			and old.get_data() == cropped.get_data():
		return false
	images[n] = cropped
	textures[n] = ImageTexture.create_from_image(cropped)
	for s in rig["slots"]:
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			if a["image"] != n:
				continue
			if a["type"] == "sprite":
				_shift_sprite(a, delta)
			else:
				var uvs: Array = a["uvs"]
				for i in range(0, uvs.size() - 1, 2):
					uvs[i] += uv_shift.x
					uvs[i + 1] += uv_shift.y
				if a.has("from_sprite"):
					_shift_sprite(a["from_sprite"], delta)
	src["center"] = [center.x, center.y]
	src["rect"] = [used.position.x, used.position.y, used.size.x, used.size.y]
	return true


## The picture moved by delta pixels inside its own canvas: move the sprite the same way in its own frame.
static func _shift_sprite(a: Dictionary, delta: Vector2) -> void:
	if delta.length_squared() < 0.0001:
		return
	Chuckchu.xf_to_dict(Chuckchu.local_xf(a) * Transform2D(0.0, delta), a)
	for k in ["x", "y", "rot", "sx", "sy"]:
		a[k] = snappedf(a[k], 0.001)


var _toast_text := ""
var _toast_until := 0


func toast(text: String) -> void:
	_toast_text = text
	_toast_until = Time.get_ticks_msec() + 5000
	_update_status()
	get_tree().create_timer(5.1).timeout.connect(_update_status)


# ================================================================ autotest (for development)

## Opens the Aseprite layer picker on a file, screenshots it, imports with the default selection.
func _asetest(path: String, out_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	import_images([path], "")
	await _shot(out_dir, "ase_picker.png")
	active_picker._on_confirmed()
	set_tool(Tool.ROTATE)
	await _shot(out_dir, "ase_imported.png")
	var report := PackedStringArray()
	for s in rig["slots"]:
		var a: Dictionary = s["attachments"][s["attachment"]]
		report.append("%s %dx%d at (%s,%s)" % [s["name"], images[a["image"]].get_width(), images[a["image"]].get_height(), a["x"], a["y"]])
	print("slots back->front: ", ", ".join(report))
	get_tree().quit()


## Imports an Aseprite file, edits it with Aseprite's CLI (lua script), checks the live reload.
func _reloadtest(path: String, out_dir: String, aseprite_exe: String, lua: String) -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	import_images([path], "")
	await get_tree().process_frame
	active_picker._on_confirmed()
	print("before: ", _reload_report())
	await _shot(out_dir, "reload_before.png")
	await get_tree().create_timer(1.2).timeout  # file times have 1 s resolution
	var out := []
	var code := OS.execute(aseprite_exe, ["-b", "--script-param", "file=" + path, "--script", lua], out, true)
	print("aseprite exit ", code)
	await get_tree().create_timer(1.5).timeout  # the 1 s watcher picks the change up by itself
	print("after:  ", _reload_report())
	print("toast:  ", _toast_text)
	select("slot", "body")
	await _shot(out_dir, "reload_after.png")
	get_tree().quit()


## Light mode screenshots: off-state card, lit result, normal view, part settings, lit animation.
func _lighttest(path: String, out_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	if is_project_file(path):
		open_path(path)
	else:
		import_images([path], "")
		await get_tree().process_frame
		if active_picker:
			active_picker._on_confirmed()
	await get_tree().process_frame
	fit_view()
	set_mode("light")
	await _shot(out_dir, "light_off.png")
	lighting.cfg()["enabled"] = true
	var t0 := Time.get_ticks_msec()
	lighting.regen_all()
	print("maps generated in %d ms for %d images" % [Time.get_ticks_msec() - t0, images.size()])
	lighting.set_light_pos(Vector2(-14, -38))
	rebuild()
	await _shot(out_dir, "light_lit.png")
	lighting.view = 2
	lighting.update_uniforms()
	await _shot(out_dir, "light_normal.png")
	lighting.view = 0
	lighting.update_uniforms()
	if not rig["slots"].is_empty():
		select("slot", rig["slots"][rig["slots"].size() / 2]["name"])
	await _shot(out_dir, "light_part.png")
	if not rig["animations"].is_empty():
		lighting.preview = true
		light_check.set_pressed_no_signal(true)
		set_mode("animate")
		set_frame(3)
		await _shot(out_dir, "light_animate.png")
	var proj := out_dir.path_join("proj/" + RigEdit.clean_name(rig["name"]) + "." + EXT)
	print("saved: ", _write_project(proj, true), " ", proj)
	get_tree().quit()


func _reload_report() -> String:
	var g := Chuckchu.compute_globals(rig)
	var parts := PackedStringArray()
	for s in rig["slots"]:
		var a: Dictionary = s["attachments"][s["attachment"]]
		var img: Image = images[a["image"]]
		var gp := (g[s["bone"]] as Transform2D) * Vector2(a["x"], a["y"])
		parts.append("%s %dx%d c=(%s,%s) px=%s" % [s["name"], img.get_width(), img.get_height(), gp.x, gp.y, img.get_pixel(0, 0).to_html(false)])
	return " | ".join(parts)


func _shot(out_dir: String, file: String) -> void:
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(file))


## Opens a file, drives the UI through the main screens and saves screenshots + a baked sheet.
func _autotest(chuckchu_path: String, out_dir: String) -> void:
	if out_dir == "":
		get_tree().quit()
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	await _shot(out_dir, "01_empty.png")
	open_path(chuckchu_path)
	await get_tree().process_frame
	fit_view()
	select("bone", "arm_l")
	await _shot(out_dir, "02_setup.png")
	_set_left_tab("order")
	await _shot(out_dir, "02b_order.png")
	_set_left_tab("tree")
	select("slot", "cape")
	set_tool(Tool.WEIGHT)
	await _shot(out_dir, "03_weights.png")
	set_tool(Tool.ROTATE)
	set_mode("animate")
	if rig["animations"].has("walk"):
		set_animation("walk")
	set_frame(2)
	onion = true
	onion_check.set_pressed_no_signal(true)
	rebuild()
	select("bone", "leg_l")
	await _shot(out_dir, "04_animate.png")
	var msg: String = await Baker.bake(self, rig, tex_for, images, out_dir)
	print(msg)
	get_tree().quit()
