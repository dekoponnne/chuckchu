## Builds Godot nodes from a Chuckchu rig:
##   Root(Node2D)
##     Skeleton(Skeleton2D) -> Bone2D tree, sprite attachments are Sprite2D children of their bone
##     <slot>__<attachment>(Polygon2D)  mesh attachments, skinned by Skeleton
## Shared by the app (live preview / bake) and the Godot importer addon.
extends RefCounted

const Chuckchu = preload("chuckchu.gd")

var root: Node2D
var skeleton: Skeleton2D
var bone_nodes := {}      # bone name -> Bone2D
var bone_rel_paths := {}  # bone name -> path relative to Skeleton ("hip/chest")
var att_nodes := {}       # slot name -> {attachment name -> Node2D}
var node_paths := {}      # "bone:<name>" / "att:<slot>/<att>" -> path relative to root


static func safe_name(s: String) -> String:
	var out := s
	for c in [".", ":", "@", "/", "\"", "%"]:
		out = out.replace(c, "_")
	return out if out != "" else "_"


## tex_for: Callable(image_name: String) -> Texture2D
func build(rig: Dictionary, tex_for: Callable) -> Node2D:
	root = Node2D.new()
	root.name = safe_name(str(rig.get("name", "rig")))
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	skeleton = Skeleton2D.new()
	skeleton.name = "Skeleton"
	root.add_child(skeleton)

	for b in rig["bones"]:
		var n := Bone2D.new()
		n.name = safe_name(b["name"])
		n.set_autocalculate_length_and_angle(false)
		n.set_length(maxf(float(b["length"]), 1.0))
		n.set_bone_angle(0.0)
		var xf: Transform2D = Chuckchu.local_xf(b)
		n.rest = xf
		n.transform = xf
		var parent_node: Node = skeleton
		var rel := str(n.name)
		if b["parent"] != "" and bone_nodes.has(b["parent"]):
			parent_node = bone_nodes[b["parent"]]
			rel = bone_rel_paths[b["parent"]] + "/" + rel
		parent_node.add_child(n)
		bone_nodes[b["name"]] = n
		bone_rel_paths[b["name"]] = rel
		node_paths["bone:" + b["name"]] = "Skeleton/" + rel

	var idx := 0
	for s in rig["slots"]:
		att_nodes[s["name"]] = {}
		for an in s["attachments"]:
			var a: Dictionary = s["attachments"][an]
			var nm := safe_name(s["name"] + "__" + an)
			var node: Node2D
			var path := ""
			if a["type"] == "mesh":
				node = _make_mesh(a, tex_for)
				node.name = nm
				root.add_child(node)
				path = nm
			else:
				var sp := Sprite2D.new()
				sp.texture = tex_for.call(a["image"])
				sp.centered = true
				sp.transform = Chuckchu.local_xf(a)
				node = sp
				node.name = nm
				if bone_nodes.has(s["bone"]):
					bone_nodes[s["bone"]].add_child(node)
					path = node_paths["bone:" + s["bone"]] + "/" + nm
				else:
					root.add_child(node)
					path = nm
			node.z_index = idx
			node.visible = (an == s["attachment"])
			att_nodes[s["name"]][an] = node
			node_paths["att:" + s["name"] + "/" + an] = path
		idx += 1
	return root


func _make_mesh(a: Dictionary, tex_for: Callable) -> Polygon2D:
	var p := Polygon2D.new()
	p.texture = tex_for.call(a["image"])
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var vs: Array = a["verts"]
	var us: Array = a["uvs"]
	for i in range(0, vs.size() - 1, 2):
		verts.append(Vector2(vs[i], vs[i + 1]))
	for i in range(0, us.size() - 1, 2):
		uvs.append(Vector2(us[i], us[i + 1]))
	p.polygon = verts
	p.uv = uvs
	var polys: Array = []
	var tris: Array = a["tris"]
	for i in range(0, tris.size() - 2, 3):
		polys.append(PackedInt32Array([tris[i], tris[i + 1], tris[i + 2]]))
	p.polygons = polys
	p.skeleton = NodePath("../Skeleton")
	var n := verts.size()
	var per_bone := {}
	var weights: Array = a["weights"]
	for vi in n:
		if vi >= weights.size():
			continue
		for pair in weights[vi]:
			var bn: String = pair[0]
			if not bone_rel_paths.has(bn):
				continue
			if not per_bone.has(bn):
				var arr: Array = []
				arr.resize(n)
				arr.fill(0.0)
				per_bone[bn] = arr
			per_bone[bn][vi] = float(pair[1])
	for bn in per_bone:
		p.add_bone(NodePath(bone_rel_paths[bn]), PackedFloat32Array(per_bone[bn]))
	return p


## pose from Chuckchu.sample_pose / setup_pose. set_rest=true also moves the bind pose (setup editing).
func apply_pose(pose: Dictionary, set_rest: bool = false) -> void:
	for bn in bone_nodes:
		if pose["bones"].has(bn):
			var xf: Transform2D = Chuckchu.local_xf(pose["bones"][bn])
			var node: Bone2D = bone_nodes[bn]
			if set_rest:
				node.rest = xf
			node.transform = xf
	for sn in att_nodes:
		if not pose["slots"].has(sn):
			continue
		var sp: Dictionary = pose["slots"][sn]
		for an in att_nodes[sn]:
			var node: Node2D = att_nodes[sn][an]
			node.visible = (an == sp["attachment"])
			node.z_index = int(sp["order"])
