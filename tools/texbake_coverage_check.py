"""Atlas coverage check for the texture bake's margin settings.
Run: blender -b -P tools/texbake_coverage_check.py
Builds a model of many tiny parts (the case a gun made of screws, pins and rails is), bakes it at 512 with the default margin and
with AW_PACK_MARGIN / AW_BAKE_MARGIN tightened, and asserts: the tight setting covers clearly more of the atlas. Exit 0 = pass."""
import bpy, os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
BAKE = os.environ.get('TEXBAKE_PY') or os.path.join(HERE, '..', 'addons', 'gs_weapon', 'tools', 'texbake', 'tex_bake.py')
tmp = tempfile.mkdtemp(prefix='texbake_cov_')
bpy.ops.wm.read_factory_settings(use_empty=True)
mat = bpy.data.materials.new('part')
mat.use_nodes = True
for i in range(300):
    bpy.ops.mesh.primitive_cube_add(size=0.01 + 0.002 * (i % 5), location=((i % 20) * 0.03, (i // 20) * 0.03, 0))
    bpy.context.object.data.materials.append(mat)
src = os.path.join(tmp, 'parts.glb')
bpy.ops.export_scene.gltf(filepath=src)


def coverage(**env):
    e = dict(os.environ, AW_MODE='smart', **env)
    out = subprocess.run(['blender', '-b', '-P', BAKE, '--', src, os.path.join(tmp, 'o'), '512', '1'], env=e, capture_output=True, text=True)
    m = re.search(r'coverage ([0-9.]+)', out.stdout)
    assert m, 'bake printed no coverage: ' + out.stdout[-400:] + out.stderr[-400:]
    return float(m.group(1))


base = coverage()
tight = coverage(AW_PACK_MARGIN='0.0004', AW_BAKE_MARGIN='4')
print('coverage default %.3f tight %.3f' % (base, tight))
fails = []
if not tight > base * 1.25:
    fails.append('tight margin covers %.3f, not clearly above the default %.3f' % (tight, base))
if tight < 0.35:
    fails.append('tight margin covers only %.3f of the atlas' % tight)
print('FAIL ' + '; '.join(fails) if fails else 'PASS texbake coverage')
sys.exit(1 if fails else 0)
