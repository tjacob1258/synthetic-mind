"""Everything that differs between Blender 4.2+ and 5.x lives here.

Tested on 5.2.1. The 4.x branches follow the documented API but have not been
run on a 4.x build.
"""

import bpy

MINIMUM = (4, 2, 0)


def require_supported_version():
    if bpy.app.version < MINIMUM:
        raise RuntimeError(f"Blender {'.'.join(map(str, MINIMUM))} or later is required, "
                           f"this is {bpy.app.version_string}")


def use_eevee(scene):
    engines = {e.identifier for e in scene.render.bl_rna.properties["engine"].enum_items}
    # Named BLENDER_EEVEE_NEXT in 4.2 to 4.5.
    scene.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in engines else "BLENDER_EEVEE"


def empty_node_tree(owner):
    """Return the node tree of a material or world, cleared."""
    if owner.node_tree is None:  # Blender 5 always creates one.
        owner.use_nodes = True
    owner.node_tree.nodes.clear()
    return owner.node_tree


def fcurves(id_block):
    """Return all animation curves of an object, node tree or other ID."""
    data = id_block.animation_data
    if data is None or data.action is None:
        return []
    action = data.action
    if hasattr(action, "fcurves"):  # Removed in Blender 5.
        return list(action.fcurves)
    return [curve for layer in action.layers for strip in layer.strips
            for bag in strip.channelbags for curve in bag.fcurves]


def add_bloom(scene, threshold, strength, size):
    """Add glow around bright areas with a compositor Glare node.

    size runs from 0 to 1.
    """
    if hasattr(scene, "compositing_node_group"):  # Blender 5.
        tree = bpy.data.node_groups.new("Mind compositing", "CompositorNodeTree")
        tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        scene.compositing_node_group = tree
        output = tree.nodes.new("NodeGroupOutput")
    else:
        scene.use_nodes = True
        tree = scene.node_tree
        tree.nodes.clear()
        output = tree.nodes.new("CompositorNodeComposite")
    source = tree.nodes.new("CompositorNodeRLayers")
    glare = tree.nodes.new("CompositorNodeGlare")
    if "Type" in glare.inputs:  # Blender 5: settings are sockets.
        glare.inputs["Type"].default_value = "Bloom"
    else:
        glare.glare_type = "BLOOM"
    if "Threshold" in glare.inputs:
        glare.inputs["Threshold"].default_value = threshold
        glare.inputs["Strength"].default_value = strength
        glare.inputs["Size"].default_value = size
    else:  # Before 4.4: size is a power of two, mix runs from -1 to 1.
        glare.threshold = threshold
        glare.size = round(6 + 3 * size)
        glare.mix = strength - 1
    tree.links.new(source.outputs["Image"], glare.inputs["Image"])
    tree.links.new(glare.outputs["Image"], output.inputs[0])


def set_video_output(scene):
    """Write H.264 in an MP4 file."""
    settings = scene.render.image_settings
    if hasattr(settings, "media_type"):  # Blender 5.
        settings.media_type = "VIDEO"
    settings.file_format = "FFMPEG"
    scene.render.ffmpeg.format = "MPEG4"
    scene.render.ffmpeg.codec = "H264"
    scene.render.ffmpeg.constant_rate_factor = "HIGH"


def set_image_output(scene):
    settings = scene.render.image_settings
    if hasattr(settings, "media_type"):
        settings.media_type = "IMAGE"
    settings.file_format = "PNG"
