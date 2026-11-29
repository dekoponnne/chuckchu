// 척추뼈 / Chuckchu importer for Unity (.chuckchu, older .pxb).
// Drop an exported folder (hero.chuckchu + images/) anywhere under Assets/ and this creates:
//   - a prefab-like GameObject: bone Transforms, SpriteRenderers (cut-out parts), SkinnedMeshRenderers (meshes)
//   - one AnimationClip per animation and an AnimatorController (first animation = default state)
// Re-exporting from Chuckchu over the same folder updates everything automatically.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.Animations;
using UnityEditor.AssetImporters;
using UnityEngine;

namespace Chuckchu.Editor
{
    [ScriptedImporter(5, new[] { "chuckchu", "pxb" })]
    public class ChuckchuImporter : ScriptedImporter
    {
        [Tooltip("0 = use the ppu stored in the .chuckchu file")]
        public float pixelsPerUnitOverride = 0f;

        [Tooltip("Create an AnimatorController with one state per animation")]
        public bool createAnimatorController = true;

        // ------------------------------------------------------------------ data helpers
        static Dictionary<string, object> D(object o) => o as Dictionary<string, object> ?? new Dictionary<string, object>();
        static List<object> L(object o) => o as List<object> ?? new List<object>();
        static float F(object o) => o == null ? 0f : Convert.ToSingle(o, System.Globalization.CultureInfo.InvariantCulture);
        static string S(object o) => o == null ? "" : o.ToString();
        static bool B(object o) => o is bool b && b;
        static object Get(Dictionary<string, object> d, string k) => d.TryGetValue(k, out var v) ? v : null;

        struct Key
        {
            public float t;
            public float[] v;   // numeric value(s)
            public string s;    // string value (attachment)
            public string i;    // interpolation to next key
            public float[] c;   // "curve": bezier x1, y1, x2, y2
        }

        static List<Key> ParseKeys(object list)
        {
            var keys = new List<Key>();
            foreach (var o in L(list))
            {
                var d = D(o);
                var k = new Key { t = F(Get(d, "t")), i = S(Get(d, "i")) };
                var v = Get(d, "v");
                if (v is List<object> arr) k.v = arr.Select(F).ToArray();
                else if (v is string str) k.s = str;
                else if (v == null) k.s = "";
                else k.v = new[] { F(v) };
                if (string.IsNullOrEmpty(k.i)) k.i = "linear";
                if (k.i == "curve")
                {
                    if (Get(d, "c") is List<object> cl && cl.Count == 4) k.c = cl.Select(F).ToArray();
                    else k.i = "linear";
                }
                keys.Add(k);
            }
            keys.Sort((a, b) => a.t.CompareTo(b.t));
            return keys;
        }

        const float EPS = 0.0001f;

        static float EaseInOut(float x) => x < 0.5f ? 2f * x * x : 1f - 2f * (1f - x) * (1f - x);

        static float Bez(float s, float p1, float p2) { float u = 1f - s; return 3f * u * u * s * p1 + 3f * u * s * s * p2 + s * s * s; }

        /// Same as Chuckchu.bezier_ease: CSS-style cubic-bezier(x1, y1, x2, y2), x = time, y = progress.
        static float BezierEase(float x, float[] c)
        {
            float lo = 0f, hi = 1f, s = x;
            for (int i = 0; i < 40; i++)
            {
                float bx = Bez(s, c[0], c[2]);
                if (Mathf.Abs(bx - x) < 0.00001f) break;
                if (bx < x) lo = s; else hi = s;
                s = (lo + hi) * 0.5f;
            }
            return Bez(s, c[1], c[3]);
        }

        /// Same rules as Chuckchu.sample_keys in the Chuckchu app (see docs/FORMAT.md).
        static Key Sample(List<Key> keys, float t, bool discrete)
        {
            if (t <= keys[0].t + EPS) return keys[0];
            for (int k = 0; k < keys.Count - 1; k++)
            {
                var a = keys[k];
                var b = keys[k + 1];
                if (t < b.t - EPS)
                {
                    if (discrete || a.i == "step" || a.v == null) return a;
                    float f = (t - a.t) / Mathf.Max(b.t - a.t, EPS);
                    if (a.i == "ease") f = EaseInOut(f);
                    else if (a.i == "curve" && a.c != null) f = BezierEase(f, a.c);
                    var r = new Key { t = t, i = a.i, v = new float[a.v.Length] };
                    for (int c = 0; c < a.v.Length; c++) r.v[c] = Mathf.Lerp(a.v[c], b.v[c], f);
                    return r;
                }
            }
            return keys[keys.Count - 1];
        }

        /// Builds the list of (time, key) points a Unity curve needs to reproduce Chuckchu sampling.
        /// constant[i] = hold value until the next point.
        static List<(float t, Key k, bool constant)> CurvePoints(List<Key> keys, bool stepped, bool discrete, float length, float fps)
        {
            var pts = new List<(float, Key, bool)>();
            if (keys.Count == 0) return pts;
            if (stepped)
            {
                int n = Mathf.Max(1, Mathf.RoundToInt(length * fps));
                for (int f = 0; f <= n; f++)
                {
                    float t = f / fps;
                    pts.Add((t, Sample(keys, t, discrete), true));
                }
                return pts;
            }
            for (int i = 0; i < keys.Count; i++)
            {
                var k = keys[i];
                bool constant = discrete || k.i == "step" || k.v == null;
                pts.Add((k.t, k, constant));
                if (!constant && (k.i == "ease" || k.i == "curve") && i + 1 < keys.Count)
                {
                    float t1 = keys[i + 1].t;
                    for (float t = k.t + 1f / 60f; t < t1 - 0.004f; t += 1f / 60f)
                        pts.Add((t, Sample(keys, t, false), false));
                }
            }
            var last = keys[keys.Count - 1];
            if (last.t < length - EPS) pts.Add((length, last, true));
            return pts;
        }

        static AnimationCurve MakeCurve(List<(float t, Key k, bool constant)> pts, Func<Key, float> value)
        {
            var frames = new Keyframe[pts.Count];
            for (int i = 0; i < pts.Count; i++) frames[i] = new Keyframe(pts[i].t, value(pts[i].k));
            for (int i = 0; i < pts.Count; i++)
            {
                float outT = 0f, inT = 0f;
                if (i + 1 < pts.Count)
                {
                    outT = pts[i].constant
                        ? float.PositiveInfinity
                        : (frames[i + 1].value - frames[i].value) / Mathf.Max(frames[i + 1].time - frames[i].time, EPS);
                }
                if (i > 0 && !pts[i - 1].constant)
                    inT = (frames[i].value - frames[i - 1].value) / Mathf.Max(frames[i].time - frames[i - 1].time, EPS);
                frames[i].outTangent = outT;
                frames[i].inTangent = inT;
                frames[i].weightedMode = WeightedMode.None;
            }
            return new AnimationCurve(frames);
        }

        static AnimationCurve Constant(float v, float length) => new AnimationCurve(new Keyframe(0, v), new Keyframe(Mathf.Max(length, EPS), v));

        // ------------------------------------------------------------------ import

        public override void OnImportAsset(AssetImportContext ctx)
        {
            var rig = D(ChuckchuJson.Parse(File.ReadAllText(ctx.assetPath)));
            string dir = Path.GetDirectoryName(ctx.assetPath).Replace('\\', '/');
            float ppu = pixelsPerUnitOverride > 0 ? pixelsPerUnitOverride : Mathf.Max(1f, F(Get(rig, "ppu")));
            float fps = Mathf.Max(1f, F(Get(rig, "fps")));
            string rigName = S(Get(rig, "name"));
            if (string.IsNullOrEmpty(rigName)) rigName = Path.GetFileNameWithoutExtension(ctx.assetPath);

            // normal maps / light masks (optional): become secondary textures _NormalMap / _LightMask
            var normals = new Dictionary<string, Texture2D>();
            var masks = new Dictionary<string, Texture2D>();
            foreach (var pair in new[] { ("normals", normals), ("masks", masks) })
                foreach (var kv in D(Get(rig, pair.Item1)))
                {
                    string p = dir + "/" + S(kv.Value);
                    ctx.DependsOnArtifact(p);
                    var t = AssetDatabase.LoadAssetAtPath<Texture2D>(p);
                    if (t != null) pair.Item2[kv.Key] = t;
                }

            // textures + sprites
            var textures = new Dictionary<string, Texture2D>();
            var sprites = new Dictionary<string, Sprite>();
            foreach (var kv in D(Get(rig, "images")))
            {
                string p = dir + "/" + S(kv.Value);
                ctx.DependsOnArtifact(p);
                var tex = AssetDatabase.LoadAssetAtPath<Texture2D>(p);
                if (tex == null)
                {
                    ctx.LogImportWarning($"척추뼈: image not found or not imported yet: {p}");
                    continue;
                }
                textures[kv.Key] = tex;
                var secondary = new List<SecondarySpriteTexture>();
                if (normals.TryGetValue(kv.Key, out var nt)) secondary.Add(new SecondarySpriteTexture { name = "_NormalMap", texture = nt });
                if (masks.TryGetValue(kv.Key, out var mk)) secondary.Add(new SecondarySpriteTexture { name = "_LightMask", texture = mk });
                var sp = Sprite.Create(tex, new Rect(0, 0, tex.width, tex.height), new Vector2(0.5f, 0.5f), ppu, 0,
                    SpriteMeshType.FullRect, Vector4.zero, false, secondary.ToArray());
                sp.name = kv.Key;
                ctx.AddObjectToAsset("sprite/" + kv.Key, sp);
                sprites[kv.Key] = sp;
            }

            // bones
            var root = new GameObject(rigName);
            var boneT = new Dictionary<string, Transform>();
            var boneOrder = new List<string>();
            foreach (var bo in L(Get(rig, "bones")))
            {
                var b = D(bo);
                string bn = S(Get(b, "name"));
                var go = new GameObject(bn);
                string parent = S(Get(b, "parent"));
                go.transform.SetParent(parent != "" && boneT.ContainsKey(parent) ? boneT[parent] : root.transform, false);
                go.transform.localPosition = new Vector3(F(Get(b, "x")) / ppu, -F(Get(b, "y")) / ppu, 0);
                go.transform.localRotation = Quaternion.Euler(0, 0, -F(Get(b, "rot")));
                go.transform.localScale = new Vector3(F(Get(b, "sx")), F(Get(b, "sy")), 1);
                boneT[bn] = go.transform;
                boneOrder.Add(bn);
            }
            var boneArray = boneOrder.Select(n => boneT[n]).ToArray();
            var bindposes = boneArray.Select(t => t.worldToLocalMatrix * root.transform.localToWorldMatrix).ToArray();
            var boneIndex = new Dictionary<string, int>();
            for (int i = 0; i < boneOrder.Count; i++) boneIndex[boneOrder[i]] = i;

            // slots / attachments
            var attNodes = new Dictionary<string, Dictionary<string, GameObject>>();
            var slots = L(Get(rig, "slots"));
            Shader meshShader = Shader.Find("Universal Render Pipeline/2D/Sprite-Unlit-Default") ?? Shader.Find("Sprites/Default");
            for (int si = 0; si < slots.Count; si++)
            {
                var s = D(slots[si]);
                string sn = S(Get(s, "name"));
                string sbone = S(Get(s, "bone"));
                string active = S(Get(s, "attachment"));
                attNodes[sn] = new Dictionary<string, GameObject>();
                foreach (var akv in D(Get(s, "attachments")))
                {
                    var a = D(akv.Value);
                    string an = akv.Key;
                    string image = S(Get(a, "image"));
                    var go = new GameObject(sn + "__" + an);
                    if (S(Get(a, "type")) == "mesh")
                    {
                        go.transform.SetParent(root.transform, false);
                        var smr = go.AddComponent<SkinnedMeshRenderer>();
                        var mesh = BuildMesh(a, textures.TryGetValue(image, out var mt) ? mt : null, ppu, boneIndex, boneIndex.TryGetValue(sbone, out var sbi) ? sbi : 0);
                        mesh.name = sn + "__" + an;
                        mesh.bindposes = bindposes;
                        ctx.AddObjectToAsset("mesh/" + sn + "/" + an, mesh);
                        var mat = new Material(meshShader) { name = sn + "__" + an };
                        if (mt != null) mat.mainTexture = mt;
                        if (normals.TryGetValue(image, out var mnt) && mat.HasProperty("_NormalMap")) mat.SetTexture("_NormalMap", mnt);
                        if (masks.TryGetValue(image, out var mmk) && mat.HasProperty("_LightMask")) mat.SetTexture("_LightMask", mmk);
                        ctx.AddObjectToAsset("mat/" + sn + "/" + an, mat);
                        smr.sharedMesh = mesh;
                        smr.sharedMaterial = mat;
                        smr.bones = boneArray;
                        smr.rootBone = root.transform;
                        smr.updateWhenOffscreen = true;
                        smr.sortingOrder = si;
                    }
                    else
                    {
                        go.transform.SetParent(boneT.TryGetValue(sbone, out var bt) ? bt : root.transform, false);
                        go.transform.localPosition = new Vector3(F(Get(a, "x")) / ppu, -F(Get(a, "y")) / ppu, 0);
                        go.transform.localRotation = Quaternion.Euler(0, 0, -F(Get(a, "rot")));
                        go.transform.localScale = new Vector3(F(Get(a, "sx")), F(Get(a, "sy")), 1);
                        var sr = go.AddComponent<SpriteRenderer>();
                        if (sprites.TryGetValue(image, out var sp)) sr.sprite = sp;
                        sr.sortingOrder = si;
                    }
                    go.SetActive(an == active);
                    attNodes[sn][an] = go;
                }
            }

            // animations
            var clips = new List<AnimationClip>();
            foreach (var kv in D(Get(rig, "animations")))
            {
                var anim = D(kv.Value);
                float length = Mathf.Max(0.01f, F(Get(anim, "length")));
                bool stepped = B(Get(anim, "stepped"));
                var clip = new AnimationClip { name = kv.Key, frameRate = fps };

                foreach (var bkv in D(Get(anim, "bones")))
                {
                    if (!boneT.ContainsKey(bkv.Key)) continue;
                    string path = AnimationUtility.CalculateTransformPath(boneT[bkv.Key], root.transform);
                    var tracks = D(bkv.Value);
                    var rot = ParseKeys(Get(tracks, "rot"));
                    if (rot.Count > 0)
                    {
                        var pts = CurvePoints(rot, stepped, false, length, fps);
                        Bind(clip, path, typeof(Transform), "localEulerAnglesRaw.x", Constant(0, length));
                        Bind(clip, path, typeof(Transform), "localEulerAnglesRaw.y", Constant(0, length));
                        Bind(clip, path, typeof(Transform), "localEulerAnglesRaw.z", MakeCurve(pts, k => -k.v[0]));
                    }
                    var pos = ParseKeys(Get(tracks, "pos"));
                    if (pos.Count > 0)
                    {
                        var pts = CurvePoints(pos, stepped, false, length, fps);
                        Bind(clip, path, typeof(Transform), "m_LocalPosition.x", MakeCurve(pts, k => k.v[0] / ppu));
                        Bind(clip, path, typeof(Transform), "m_LocalPosition.y", MakeCurve(pts, k => -k.v[1] / ppu));
                        Bind(clip, path, typeof(Transform), "m_LocalPosition.z", Constant(0, length));
                    }
                    // scale: "scale" ([sx, sy]) and/or split "scale_x" / "scale_y" (numbers, they win)
                    var scl = ParseKeys(Get(tracks, "scale"));
                    var sclX = ParseKeys(Get(tracks, "scale_x"));
                    var sclY = ParseKeys(Get(tracks, "scale_y"));
                    if (sclX.Count > 0)
                        Bind(clip, path, typeof(Transform), "m_LocalScale.x", MakeCurve(CurvePoints(sclX, stepped, false, length, fps), k => k.v[0]));
                    else if (scl.Count > 0)
                        Bind(clip, path, typeof(Transform), "m_LocalScale.x", MakeCurve(CurvePoints(scl, stepped, false, length, fps), k => k.v[0]));
                    if (sclY.Count > 0)
                        Bind(clip, path, typeof(Transform), "m_LocalScale.y", MakeCurve(CurvePoints(sclY, stepped, false, length, fps), k => k.v[0]));
                    else if (scl.Count > 0)
                        Bind(clip, path, typeof(Transform), "m_LocalScale.y", MakeCurve(CurvePoints(scl, stepped, false, length, fps), k => k.v[1]));
                    if (scl.Count > 0 || sclX.Count > 0 || sclY.Count > 0)
                        Bind(clip, path, typeof(Transform), "m_LocalScale.z", Constant(1, length));
                }

                foreach (var skv in D(Get(anim, "slots")))
                {
                    if (!attNodes.ContainsKey(skv.Key)) continue;
                    var tracks = D(skv.Value);
                    var att = ParseKeys(Get(tracks, "attachment"));
                    if (att.Count > 0)
                    {
                        var pts = CurvePoints(att, stepped, true, length, fps);
                        foreach (var nkv in attNodes[skv.Key])
                        {
                            string an = nkv.Key;
                            string path = AnimationUtility.CalculateTransformPath(nkv.Value.transform, root.transform);
                            Bind(clip, path, typeof(GameObject), "m_IsActive", MakeCurve(pts, k => k.s == an ? 1f : 0f));
                        }
                    }
                    var order = ParseKeys(Get(tracks, "order"));
                    if (order.Count > 0)
                    {
                        var pts = CurvePoints(order, stepped, true, length, fps);
                        foreach (var go in attNodes[skv.Key].Values)
                        {
                            string path = AnimationUtility.CalculateTransformPath(go.transform, root.transform);
                            var rendererType = go.GetComponent<SkinnedMeshRenderer>() != null ? typeof(SkinnedMeshRenderer) : typeof(SpriteRenderer);
                            Bind(clip, path, rendererType, "m_SortingOrder", MakeCurve(pts, k => k.v[0]));
                        }
                    }
                }

                var settings = AnimationUtility.GetAnimationClipSettings(clip);
                settings.loopTime = B(Get(anim, "loop"));
                settings.stopTime = length;
                AnimationUtility.SetAnimationClipSettings(clip, settings);
                ctx.AddObjectToAsset("clip/" + kv.Key, clip);
                clips.Add(clip);
            }

            FillMissing(clips, root, D(Get(rig, "animations")));

            if (createAnimatorController && clips.Count > 0)
            {
                var controller = new AnimatorController { name = rigName + "_Animator" };
                var sm = new AnimatorStateMachine { name = "Base Layer", hideFlags = HideFlags.HideInHierarchy };
                controller.AddLayer(new AnimatorControllerLayer { name = "Base Layer", stateMachine = sm, defaultWeight = 1f });
                ctx.AddObjectToAsset("animator", controller);
                ctx.AddObjectToAsset("animator/sm", sm);
                foreach (var clip in clips)
                {
                    var st = sm.AddState(clip.name);
                    st.motion = clip;
                    st.hideFlags = HideFlags.HideInHierarchy;
                    ctx.AddObjectToAsset("animator/state/" + clip.name, st);
                }
                var animator = root.AddComponent<Animator>();
                animator.runtimeAnimatorController = controller;
            }

            ctx.AddObjectToAsset("root", root);
            ctx.SetMainObject(root);
        }

        /// Every property animated by any clip gets a constant setup-pose curve in the clips that don't animate it,
        /// so switching animations always returns untouched parts to the setup pose.
        static void FillMissing(List<AnimationClip> clips, GameObject root, Dictionary<string, object> anims)
        {
            var all = new Dictionary<string, EditorCurveBinding>();
            foreach (var c in clips)
                foreach (var b in AnimationUtility.GetCurveBindings(c))
                    all[b.path + "|" + b.type.Name + "|" + b.propertyName] = b;
            foreach (var c in clips)
            {
                var have = new HashSet<string>(AnimationUtility.GetCurveBindings(c).Select(b => b.path + "|" + b.type.Name + "|" + b.propertyName));
                float length = anims.TryGetValue(c.name, out var a) ? Mathf.Max(0.01f, F(Get(D(a), "length"))) : c.length;
                foreach (var kv in all)
                {
                    if (have.Contains(kv.Key)) continue;
                    var b = kv.Value;
                    var t = b.path == "" ? root.transform : root.transform.Find(b.path);
                    if (t == null) continue;
                    float v = 0f;
                    switch (b.propertyName)
                    {
                        case "localEulerAnglesRaw.x": v = t.localEulerAngles.x; break;
                        case "localEulerAnglesRaw.y": v = t.localEulerAngles.y; break;
                        case "localEulerAnglesRaw.z": v = t.localEulerAngles.z; break;
                        case "m_LocalPosition.x": v = t.localPosition.x; break;
                        case "m_LocalPosition.y": v = t.localPosition.y; break;
                        case "m_LocalPosition.z": v = t.localPosition.z; break;
                        case "m_LocalScale.x": v = t.localScale.x; break;
                        case "m_LocalScale.y": v = t.localScale.y; break;
                        case "m_LocalScale.z": v = t.localScale.z; break;
                        case "m_IsActive": v = t.gameObject.activeSelf ? 1f : 0f; break;
                        case "m_SortingOrder": v = t.GetComponent<Renderer>() != null ? t.GetComponent<Renderer>().sortingOrder : 0; break;
                        default: continue;
                    }
                    var curve = Constant(v, length);
                    if (b.propertyName == "m_IsActive" || b.propertyName == "m_SortingOrder")
                    {
                        var keys = curve.keys;
                        keys[0].outTangent = float.PositiveInfinity;
                        curve.keys = keys;
                    }
                    AnimationUtility.SetEditorCurve(c, b, curve);
                }
            }
        }

        static void Bind(AnimationClip clip, string path, Type type, string prop, AnimationCurve curve)
        {
            AnimationUtility.SetEditorCurve(clip, EditorCurveBinding.FloatCurve(path, type, prop), curve);
        }

        static Mesh BuildMesh(Dictionary<string, object> a, Texture2D tex, float ppu, Dictionary<string, int> boneIndex, int fallbackBone)
        {
            var verts = L(Get(a, "verts")).Select(F).ToArray();
            var uvs = L(Get(a, "uvs")).Select(F).ToArray();
            var tris = L(Get(a, "tris")).Select(o => (int)F(o)).ToArray();
            var weights = L(Get(a, "weights"));
            int n = verts.Length / 2;
            float tw = tex != null ? tex.width : 1f;
            float th = tex != null ? tex.height : 1f;
            var v3 = new Vector3[n];
            var uv = new Vector2[n];
            var cols = new Color32[n];
            var bw = new BoneWeight[n];
            for (int i = 0; i < n; i++)
            {
                v3[i] = new Vector3(verts[i * 2] / ppu, -verts[i * 2 + 1] / ppu, 0);
                uv[i] = i * 2 + 1 < uvs.Length ? new Vector2(uvs[i * 2] / tw, 1f - uvs[i * 2 + 1] / th) : Vector2.zero;
                cols[i] = new Color32(255, 255, 255, 255);
                var pairs = new List<(int bone, float w)>();
                if (i < weights.Count)
                    foreach (var p in L(weights[i]))
                    {
                        var pl = L(p);
                        if (pl.Count >= 2 && boneIndex.TryGetValue(S(pl[0]), out int bi)) pairs.Add((bi, F(pl[1])));
                    }
                pairs = pairs.OrderByDescending(x => x.w).Take(4).ToList();
                float total = pairs.Sum(x => x.w);
                if (total <= 0f) { pairs = new List<(int, float)> { (fallbackBone, 1f) }; total = 1f; }
                var w = new BoneWeight();
                if (pairs.Count > 0) { w.boneIndex0 = pairs[0].bone; w.weight0 = pairs[0].w / total; }
                if (pairs.Count > 1) { w.boneIndex1 = pairs[1].bone; w.weight1 = pairs[1].w / total; }
                if (pairs.Count > 2) { w.boneIndex2 = pairs[2].bone; w.weight2 = pairs[2].w / total; }
                if (pairs.Count > 3) { w.boneIndex3 = pairs[3].bone; w.weight3 = pairs[3].w / total; }
                bw[i] = w;
            }
            // Y is flipped, so reverse the winding to keep triangles front-facing.
            var tri = new int[tris.Length - tris.Length % 3];
            for (int i = 0; i + 2 < tris.Length; i += 3)
            {
                tri[i] = tris[i];
                tri[i + 1] = tris[i + 2];
                tri[i + 2] = tris[i + 1];
            }
            var mesh = new Mesh { vertices = v3, uv = uv, colors32 = cols, triangles = tri, boneWeights = bw };
            mesh.RecalculateBounds();
            return mesh;
        }
    }

    /// Sets pixel-art friendly import settings for PNGs in an "images" folder next to a .chuckchu file.
    class ChuckchuTexturePostprocessor : AssetPostprocessor
    {
        void OnPreprocessTexture()
        {
            if (!assetImporter.importSettingsMissing) return;
            string dir = Path.GetDirectoryName(assetPath);
            if (dir == null || Path.GetFileName(dir) != "images") return;
            string parent = Path.GetDirectoryName(dir);
            if (parent == null || !Directory.Exists(parent) || Directory.GetFiles(parent, "*.chuckchu").Length == 0 && Directory.GetFiles(parent, "*.pxb").Length == 0) return;
            var ti = (TextureImporter)assetImporter;
            string file = Path.GetFileNameWithoutExtension(assetPath);
            bool isMap = (file.EndsWith("_n") || file.EndsWith("_m")) && File.Exists(Path.Combine(dir, file.Substring(0, file.Length - 2) + ".png"));
            if (isMap)
            {
                // normal map / light mask: raw data, not colour
                ti.textureType = TextureImporterType.Default;
                ti.sRGBTexture = false;
                ti.alphaIsTransparency = false;
                ti.filterMode = FilterMode.Point;
                ti.textureCompression = TextureImporterCompression.Uncompressed;
                ti.mipmapEnabled = false;
                ti.npotScale = TextureImporterNPOTScale.None;
                ti.wrapMode = TextureWrapMode.Clamp;
                return;
            }
            ti.textureType = TextureImporterType.Sprite;
            ti.spriteImportMode = SpriteImportMode.Single;
            ti.filterMode = FilterMode.Point;
            ti.textureCompression = TextureImporterCompression.Uncompressed;
            ti.mipmapEnabled = false;
            ti.alphaIsTransparency = true;
            ti.npotScale = TextureImporterNPOTScale.None;
            ti.wrapMode = TextureWrapMode.Clamp;
        }
    }
}
