"""Export reusable meshes (.glb) and layout.json for Godot."""

from pathlib import Path

import bpy

from . import contract, geometry, layout as layout_module, materials


def _asset_colors(spec):
    colors = {layer["asset"]: layer["color"] for layer in spec["layers"]}
    colors[spec["memory_region"]["asset"]] = spec["memory_region"]["color"]
    return colors


def export_assets(spec, folder):
    """Write one .glb per asset, using a temporary scene."""
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    colors = _asset_colors(spec)
    original = bpy.context.window.scene
    scene = bpy.data.scenes.new("Export")
    bpy.context.window.scene = scene
    try:
        for asset in spec["assets"]:
            name = asset["id"]
            # glTF stores the mesh's name, and Blender would add ".001" if the
            # visible scene already uses it. Free the name first.
            in_use = bpy.data.meshes.get(name)
            if in_use:
                in_use.name = f"scene_{name}"
            mesh = geometry.asset_mesh(name)
            material = materials.export_material(f"export_{name}", colors.get(name, "#FFFFFF"))
            mesh.materials.append(material)
            obj = bpy.data.objects.new(name, mesh)
            scene.collection.objects.link(obj)
            path = folder / asset["file"]
            path.unlink(missing_ok=True)
            result = bpy.ops.export_scene.gltf(
                filepath=str(path), export_format="GLB", use_active_scene=True,
                export_yup=True, export_animations=False)
            if result != {"FINISHED"} or not path.exists():
                raise RuntimeError(f"export failed: {path}")
            bpy.data.objects.remove(obj)
            bpy.data.meshes.remove(mesh)
            bpy.data.materials.remove(material)
    finally:
        bpy.context.window.scene = original
        bpy.data.scenes.remove(scene)


def export_layout(layout, folder):
    errors = contract.check("layout", layout)
    if errors:
        raise contract.ContractError("generated layout is invalid: " + "; ".join(errors))
    (Path(folder) / "layout.json").write_text(layout_module.dumps(layout), encoding="utf-8")
