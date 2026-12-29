"""Procedural meshes: nodes, layer plates and pathways.

Node meshes are built at their real size in meters. The same functions feed the
Blender scene and the meshes exported to Godot, so the two always match.
"""

import math

import bmesh
import bpy
from mathutils import Matrix, Vector

from .layout import GRID_WIDTH

TUBE_SIDES = 6
TUBE_STEPS = 16


def to_blender(point):
    """Convert Y-up contract coordinates to Blender's Z-up."""
    x, y, z = point
    return Vector((x, -z, y))


# --- Node meshes ------------------------------------------------------------

def _box(bm, x, y, z, bevel=0.0):
    bmesh.ops.create_cube(bm, size=1, matrix=Matrix.Diagonal((x, y, z, 1)))
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=2, profile=0.5, affect="EDGES")


def _torus(bm, radius, thickness, matrix, segments=40, sides=8):
    rings = []
    for i in range(segments):
        a = 2 * math.pi * i / segments
        ring = []
        for j in range(sides):
            b = 2 * math.pi * j / sides
            r = radius + thickness * math.cos(b)
            ring.append(bm.verts.new(matrix @ Vector((r * math.cos(a), r * math.sin(a), thickness * math.sin(b)))))
        rings.append(ring)
    for i in range(segments):
        here, there = rings[i], rings[(i + 1) % segments]
        for j in range(sides):
            k = (j + 1) % sides
            bm.faces.new((here[j], there[j], there[k], here[k]))


def _pixel(bm):
    _box(bm, 0.12, 0.12, 0.05)


def _edge(bm):
    """A bar along X; each channel turns it by 45 degrees."""
    _box(bm, 0.24, 0.05, 0.06)


def _shape(bm):
    """An octahedron."""
    r = 0.34
    top, bottom = bm.verts.new((0, 0, r)), bm.verts.new((0, 0, -r))
    belt = [bm.verts.new(v) for v in ((r, 0, 0), (0, r, 0), (-r, 0, 0), (0, -r, 0))]
    for i in range(4):
        a, b = belt[i], belt[(i + 1) % 4]
        bm.faces.new((a, b, top))
        bm.faces.new((b, a, bottom))


def _object(bm):
    """A beveled cube."""
    _box(bm, 0.5, 0.5, 0.5, bevel=0.08)


def _concept(bm):
    """A core with two crossed rings."""
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=0.26)
    _torus(bm, 0.42, 0.025, Matrix.Rotation(math.radians(25), 4, "X"))
    _torus(bm, 0.42, 0.025, Matrix.Rotation(math.radians(-65), 4, "X"))


def _memory(bm):
    """A faceted crystal."""
    bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.27)


def _pathway(bm):
    """A unit tube from the origin along Z (Y in Godot), 0.03 m in radius.

    Godot stretches it between two nodes; UV.y runs from 0 at the source to 1
    at the target, for the flow shader.
    """
    uv = bm.loops.layers.uv.new("UVMap")
    rows = []
    for i in range(TUBE_STEPS + 1):
        z = i / TUBE_STEPS
        rows.append([bm.verts.new((0.03 * math.cos(2 * math.pi * j / TUBE_SIDES),
                                   0.03 * math.sin(2 * math.pi * j / TUBE_SIDES), z))
                     for j in range(TUBE_SIDES)])
    for i in range(TUBE_STEPS):
        for j in range(TUBE_SIDES):
            k = (j + 1) % TUBE_SIDES
            face = bm.faces.new((rows[i][j], rows[i][k], rows[i + 1][k], rows[i + 1][j]))
            corners = ((j, i), (j + 1, i), (j + 1, i + 1), (j, i + 1))
            for loop, (u, v) in zip(face.loops, corners):
                # glTF flips V, so store 1 - v to arrive in Godot as v.
                loop[uv].uv = (u / TUBE_SIDES, 1 - v / TUBE_STEPS)


_BUILDERS = {
    "node_pixel": _pixel, "node_edge": _edge, "node_shape": _shape,
    "node_object": _object, "node_concept": _concept, "node_memory": _memory,
    "pathway": _pathway,
}
_SMOOTH = {"node_concept", "pathway"}


def asset_mesh(asset_id):
    """Build the mesh for an asset id from mind_spec.json."""
    bm = bmesh.new()
    _BUILDERS[asset_id](bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    mesh = bpy.data.meshes.new(asset_id)
    bm.to_mesh(mesh)
    bm.free()
    if asset_id in _SMOOTH:
        mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    return mesh


# --- Scene meshes -----------------------------------------------------------

def _set_attribute(mesh, name, values):
    mesh.attributes.new(name, "FLOAT", "POINT").data.foreach_set("value", values)


def grid_mesh(name, template, positions, activations, channels):
    """Merge one copy of template per slot into a single mesh.

    Thousands of separate objects would be slow, so grid layers are merged and
    carry each node's activation as a vertex attribute.
    """
    turns = [Matrix.Rotation(math.pi / 4 * c, 3, "Z") for c in range(channels)]
    corners = [[turn @ v.co for v in template.vertices] for turn in turns]
    polygons = [tuple(p.vertices) for p in template.polygons]
    verts, faces, values = [], [], []
    for i, position in enumerate(positions):
        base, origin = len(verts), to_blender(position)
        verts.extend(origin + v for v in corners[i % channels])
        faces.extend(tuple(base + v for v in p) for p in polygons)
        values.extend([activations.get(i, 0.0)] * len(template.vertices))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    _set_attribute(mesh, "activation", values)
    return mesh


def _curve_points(start, end, bow):
    """Cubic Bezier points. bow is the offset of the two inner handles."""
    a, b = start + bow[0], end + bow[1]
    points = []
    for i in range(TUBE_STEPS + 1):
        t = i / TUBE_STEPS
        s = 1 - t
        points.append(start * s ** 3 + a * 3 * s * s * t + b * 3 * s * t * t + end * t ** 3)
    return points


def pathway_mesh(name, pathways):
    """Merge pathways into one mesh.

    pathways: (start, end, bow, radius, activation) in Blender coordinates.
    The "along" attribute runs from 0 at the source to 1 at the target.
    """
    verts, faces, along, activation = [], [], [], []
    for start, end, bow, radius, active in pathways:
        points = _curve_points(start, end, bow)
        base = len(verts)
        side = None
        for i, point in enumerate(points):
            tangent = (points[min(i + 1, TUBE_STEPS)] - points[max(i - 1, 0)]).normalized()
            # Carry the previous direction forward so the tube does not twist.
            side = tangent.orthogonal() if side is None else side - tangent * side.dot(tangent)
            side.normalize()
            other = tangent.cross(side)
            for j in range(TUBE_SIDES):
                a = 2 * math.pi * j / TUBE_SIDES
                verts.append(point + (side * math.cos(a) + other * math.sin(a)) * radius)
                along.append(i / TUBE_STEPS)
                activation.append(active)
        for i in range(TUBE_STEPS):
            for j in range(TUBE_SIDES):
                k = (j + 1) % TUBE_SIDES
                row, up = base + i * TUBE_SIDES, base + (i + 1) * TUBE_SIDES
                faces.append((row + j, row + k, up + k, up + j))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.polygons.foreach_set("use_smooth", [True] * len(faces))
    _set_attribute(mesh, "along", along)
    _set_attribute(mesh, "activation", activation)
    return mesh


def frame_mesh(name):
    """A thin square outline around a layer."""
    bm = bmesh.new()
    half, bar = GRID_WIDTH / 2 + 0.3, 0.035
    for x, y, sx, sy in ((0, half, 2 * half + bar, bar), (0, -half, 2 * half + bar, bar),
                         (half, 0, bar, 2 * half - bar), (-half, 0, bar, 2 * half - bar)):
        bmesh.ops.create_cube(bm, size=1, matrix=Matrix.Translation((x, y, 0)) @ Matrix.Diagonal((sx, sy, bar, 1)))
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def shell_mesh(name, radius):
    """A fine wireframe sphere around the memory region."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=radius)
    bmesh.ops.wireframe(bm, faces=bm.faces[:], thickness=0.018, use_replace=True, use_even_offset=True)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    return mesh
