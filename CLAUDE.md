# 척추뼈 (Chuckchu)

The user-facing name is 척추뼈. Project files are saved as `.chuckchu`; older `.pxb` files (same JSON) still open and import. Internal identifiers are all `chuckchu`: format name, core scripts (`chuckchu.gd` loaded as `const Chuckchu`, `chuckchu_builder.gd`), importer folders `addons/chuckchu` / `Assets/Chuckchu`, C# `Chuckchu.Editor.ChuckchuImporter`. The old names `pixelbone` / `pxb` are not used any more, except that `.pxb` files and `"format":"pixelbone"` still open, and engine export migrates an old importer (`addons/pixelbone`, `Assets/PixelBone`, `pxb*.gd`, `Pxb*.cs`), keeping its .uid / .meta. Lightweight 2D bone animation tool for pixel sprites. The app is a Godot 4.7 project in `app/`; importers are in `importers/`. The format spec is `docs/FORMAT.md`.

## Making or editing animations for the user
Read `docs/AI_GUIDE.md` first and follow it.

The loop is: edit `animations` in the `.chuckchu` → `validate` → `render` → look at the PNG → fix → report.

Godot executable (dev):
`"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"`

- `<godot> --headless --path app -- info|validate|fix <file.chuckchu>`
- `<godot> --path app -- render <file.chuckchu> --anim NAME --bones` (no `--headless` for render)
- The packaged build has the same commands: `build/척추뼈.exe --headless -- info ...`

## Developing the tool
- Shared core: `app/core/chuckchu.gd` and `chuckchu_builder.gd`. After changing them, run `./sync_addon.sh` to copy them into the Godot addon.
- `docs/AI_GUIDE.md` and `docs/FORMAT.md` are built into the exe (`척추뼈.exe --headless -- guide` / `format`). `./sync_addon.sh` copies them to `app/docs/` (export include_filter `docs/*.md`); run it before every export after editing them. run_tests.gd fails if the copies differ.
- The guide is embedded too: `./sync_addon.sh` copies `docs/guide.html` and `docs/img/*.png` to `app/embed/guide/` (`*.bin` + files.txt). 도움말 / F1 (`main.open_guide`) writes them to `user://guide/` and opens guide.html in the browser. Guide screenshots: `<godot> --path app --script res://tools/guide_shots.gd -- docs/img` (backs up/restores the user's recent list and view settings). Edit the guide only when the user asks.
- The importers are embedded the same way: `./sync_addon.sh` copies them to `app/embed/importers/<engine>/<file>.txt` (export include_filter `embed/*`). 파일 > Unity / Godot 프로젝트로 내보내기 (`engine_export.gd`) finds the project root from any folder inside it, installs/updates the importer (Godot: also enables the plugin in project.godot), and writes the character to `Assets/Characters/<name>/` or `characters/<name>/`. Test: `<godot> --path app --script res://tests/engine_export_test.gd`.
- Tests:
  - `<godot> --headless --path app --script res://tests/run_tests.gd`
  - UI clicks (outline list selection, right-click colour menu): `<godot> --path app --script res://tests/click_test.gd` (not headless).
  - Light panel sliders (mouse wheel, one undo step per burst via `commit_soon()`): `<godot> --path app --script res://tests/slider_test.gd` (not headless).
  - 그리기 순서 drag-and-drop (`app/editor/order_list.gd`): `<godot> --path app --script res://tests/order_drag_test.gd` (not headless).
  - Eye (show/hide) buttons in 구성: `<godot> --path app --script res://tests/eye_test.gd` (not headless; it moves the real cursor briefly, because Tree buttons check the OS cursor). Hidden state is `main.hidden_items`, kept out of the rig/undo history and saved as the editor-only top-level `hidden` list.
  - Close dialog (저장 / 저장하지 않고 종료 / 취소): `<godot> --path app --script res://tests/close_dialog_test.gd` (not headless).
  - .chuckchu / .pxb, SVG parts (rasterised 1 unit = 1 px, live reload), part sliders: `<godot> --path app --script res://tests/format_svg_test.gd` (not headless).
  - Bone sliders (setup pose + length, animate-mode keys and key bars): `<godot> --path app --script res://tests/bone_slider_test.gd` (not headless).
  - Recent files (start card + 파일 > 최근 파일, stored in `user://settings.cfg` [recent]): `<godot> --path app --script res://tests/recent_test.gd` (not headless; backs up and restores the user list). Runs with `--script` never record recent files.
  - Outline right-click menu (이름 바꾸기 F2 / 지우기 / 색), inline rename, drag to move a bone or image under another bone (setup mode only; drop ON a bone = inside, between rows = next to it, empty space = top level): `<godot> --path app --script res://tests/outline_test.gd` (not headless; warps the real cursor because Tree drop reads it).
  - Swap images: Aseprite picker drag-to-group (drop a layer on another = swap image of that part; untick or drag a swap = a slot slides open above the list, drop there (or empty space) = own part again) and 교체용 이미지 클립보드에서 붙여넣기 / Ctrl+V on a selected part (setup mode) → `<part>_2`: `<godot> --path app --script res://tests/swap_test.gd -- <file.aseprite with 3+ layers> [<out_dir>]` (not headless; overwrites the clipboard).
  - Outline 미리보기 checkbox (settings.cfg [ui] outline_preview; thumbnails 20px, whole-pixel scaled): `<godot> --path app --script res://tests/preview_test.gd [-- <out_dir>]`.
  - Timeline keys (Unity style: click/Shift+click, box select on empty cells, drag = move, Ctrl+drag = copy, Ctrl+C/V at playhead, Delete) and Space/Z/X in 움직이기 handled in `_input` so a focused Tree cannot eat them: `<godot> --path app --script res://tests/timeline_keys_test.gd [-- <out_dir>]`. Ruler (top strip) drag = scrub.
  - 픽셀 스냅 chip (settings.cfg [ui] pixel_snap, default on; Shift flips it per drag; bones round to 1px, parts to 0.5px): `<godot> --path app --script res://tests/snap_test.gd`.
  - Fine values (sliders/boxes keep 0.01, label drag nudges step*0.2/px, Shift x10, Alt x0.1; wheel and box arrows keep the coarse step): `<godot> --path app --script res://tests/fine_value_test.gd`.
  - Easing curves (key "i":"curve" + "c":[x1,y1,x2,y2], CSS cubic-bezier; inspector 움직임 곡선 editor + presets; timeline menu presets; editing a value keeps a key's interp): `<godot> --path app --script res://tests/curve_test.gd [-- <out_dir>]`. Importers sample curve segments every 1/60 s.
  - Scale X/Y split (tracks scale_x / scale_y, numbers; inspector "크기 X·Y 키 따로" splits/merges via RigEdit.split_scale/merge_scale; timeline ▸ opens a bone into property rows, selection entries may carry "prop"; canvas scale tool Ctrl = one axis): `<godot> --path app --script res://tests/scale_split_test.gd [-- <out_dir>]`. Godot importer always writes scale as scale:x / scale:y tracks.
  - Draw order keys (Spine Draw Order): in 움직이기 the 그리기 순서 list / 앞으로·뒤로 key every slot's "order" at the current frame (main.key_draw_order; frame-0 keys added for slots with no earlier key); timeline has a 그리기 순서 row on top (selection type "draworder"): `<godot> --path app --script res://tests/draworder_test.gd [-- <out_dir>]`.
  - 격자 chip right-click menu: X·Y 축선 / 빛 아이콘 (settings.cfg [view] axis, light_icon; the light gizmo always shows in 빛 mode): `<godot> --path app --script res://tests/view_options_test.gd`.
  - Built-in guide (도움말 / F1): `<godot> --path app --script res://tests/guide_test.gd`.
  - 흔들림 (jiggle bones, editor-only spring baked into rot keys; bone "jiggle" + anim "jiggle_src"; preview while playing; ⋯ > 흔들림 키로 굽기 / 되돌리기): `<godot> --path app --script res://tests/jiggle_test.gd`.
  - 좌우 대칭 (Spine mirror; setup mode, outline right-click or 속성 > 좌우 대칭): 좌우 대칭 복사 copies a bone + children + their images mirrored (`RigEdit.mirror_copy`: bones stay scale 1 with mirrored angle/position, sprites get sx negated, mesh points mirrored + winding reversed, weights renamed). Names swap _l/_r, left/right, 왼/오른, 좌/우, armL/armR, _1/_2 (`RigEdit.mirror_name`), else `_mirror`. Existing other-side names ask 덮어쓰기 / 새 이름으로 / 취소. 대칭축 X=0 or the parent bone's vertical line (`main.mirror_axis`, not saved). 반대쪽에 셋업 값 맞추기 = `RigEdit.match_opposite` (bones only). Test (also checks the Godot importer scene, Unity maths and the sprite sheet bake): `<godot> --path app --script res://tests/mirror_test.gd [-- <out_dir>]`.
  - The sample is regenerated by `res://tools/make_sample.gd`. That script does not recreate the AI-made `attack` animation that was added to `samples/hero/hero.chuckchu` afterwards.
- Aseprite import:
  - Code: `app/editor/aseprite.gd` (binary reader) and `aseprite_picker.gd` (layer picker dialog).
  - Test: `<godot> --headless --path app --script res://tests/ase_test.gd -- <dir>`. It compares against per-layer PNGs exported by Aseprite.
  - Test files are made with `Aseprite.exe -b --script` (Steam install). Give the sprite a palette before converting it to indexed, or every color becomes black.
  - UI check: `<godot> --path app -- --asetest <file.aseprite> <outdir>`.
- Lighting: `app/editor/lighting.gd`, `normal_gen.gd` (port of Pixel Art Lighter), and `lit_preview.gdshader`. UI check: `<godot> --path app -- --lighttest <file> <outdir>`.
- UI style: pro-tool look (`app/editor/ui_theme.gd`): flat panels joined by 1px seams, small radii, one accent. Three palettes share one layout: 중간 회색 (default, `mid`), 흑연 (`graphite`), 제도판 (`drafting`), chosen under 보기 > 색 테마 and saved in `user://settings.cfg`. Read colours with `Ui.c("key")`, never hard-code them. The font is bundled Galmuri Mono 11 (pixel font, no antialiasing) at one size, `Ui.FS` = 12: its pixel grid is 1/12 em, so other sizes break the glyphs. Bones and images can have an editor-only `color` (outline list colours, right-click or 속성 > 목록 색). Keep it beginner friendly, with Korean labels.
- App icon (pixel art, source `build/icon.png` 30x33 after crop): `app/icon.ico` is the exe icon (export `application/icon`; 256 = 6x, 128 = 3x, 96/64 = 2x, 48 = 1x, 32 = 1x minus the top row, 24/16 nearest). `app/icon_window.ico` is the window icon (`config/windows_native_icon`): Godot loads every window icon at 32 px, so it holds only the 32 frame plus the 16 frame doubled to 32 px (directory says 16), which Windows halves back to exact 16 px dots in the title bar. `app/icon.png` (256 frame) is `config/icon`.
- Build the exe: first force-close any running app with `powershell -Command "Stop-Process -Name 척추뼈,Chuckchu -Force -ErrorAction SilentlyContinue"`. Unsaved changes may be lost; the user approved this. Then run `<godot> --headless --path app --export-release "Windows Desktop" ../build/척추뼈.exe`.
