"""World, lights, camera rig and render settings."""

import math

import bpy

from . import compat
from .materials import _Nodes

RESOLUTION = (1080, 1350)  # Portrait, because the mind is a tall stack.
CENTER_HEIGHT = 12.2


def _area_light(collection, name, location, target, energy, size, color):
    light = bpy.data.lights.new(name, "AREA")
    light.energy, light.size, light.color = energy, size, color
    obj = bpy.data.objects.new(name, light)
    obj.location = location
    collection.objects.link(obj)
    aim = obj.constraints.new("TRACK_TO")
    aim.target, aim.track_axis, aim.up_axis = target, "TRACK_NEGATIVE_Z", "UP_Y"


def build_world(scene):
    world = bpy.data.worlds.new("Mind world")
    scene.world = world
    nodes = _Nodes(world)
    background = nodes.add("ShaderNodeBackground")
    background.inputs["Color"].default_value = (0.004, 0.006, 0.014, 1)
    nodes.link(background.outputs[0], nodes.add("ShaderNodeOutputWorld").inputs[0])


def build_rig(scene, collection):
    """Create the camera and lights. Returns the pivot that swings the camera."""
    pivot = bpy.data.objects.new("Camera pivot", None)
    pivot.location = (0, 0, CENTER_HEIGHT)
    collection.objects.link(pivot)

    camera = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    camera.data.lens = 50
    camera.data.sensor_fit = "VERTICAL"
    camera.data.sensor_height = 24
    camera.data.clip_end = 300
    camera.parent = pivot
    camera.location = (0, -58, 17.5)
    camera.rotation_euler = (math.atan2(58, 17.5), 0, 0)  # Look at the pivot.
    collection.objects.link(camera)
    scene.camera = camera

    _area_light(collection, "Key light", (-14, -18, 26), pivot, 2600, 8, (0.75, 0.85, 1.0))
    _area_light(collection, "Rim light", (12, 18, 14), pivot, 3200, 8, (0.7, 0.45, 1.0))
    return pivot


def setup_render(scene):
    compat.use_eevee(scene)
    scene.render.resolution_x, scene.render.resolution_y = RESOLUTION
    scene.render.resolution_percentage = 100
    scene.eevee.taa_render_samples = 32
    scene.view_settings.view_transform = "AgX"
    compat.add_bloom(scene, threshold=1.0, strength=0.55, size=0.45)
