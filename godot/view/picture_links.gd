extends RefCounted
## Traces which pixels and edges a picture's shapes came from. Used to draw the
## pathways between the fixed layers.

const PerceptionResult := preload("res://core/model/perception_result.gd")
const LIMIT := 160             # Most links drawn per pair of layers.
const MIN_EDGE := 0.35


## Returns [pixel slot, edge slot, strength] for the strongest edges.
static func pixels_to_edges(result: PerceptionResult) -> Array[Array]:
	var strongest := range(result.edges.size()).filter(func(i: int) -> bool: return result.edges[i] > MIN_EDGE)
	strongest.sort_custom(func(a: int, b: int) -> bool: return result.edges[a] > result.edges[b])
	var links: Array[Array] = []
	for edge: int in strongest.slice(0, LIMIT):
		# Each edge cell covers 4 x 4 pixels; use the brightest one.
		var cell := edge / 4
		var pixel := -1
		for i in 16:
			var candidate := (cell / 16 * 4 + i / 4) * 64 + cell % 16 * 4 + i % 4
			if pixel < 0 or result.pixels[candidate] > result.pixels[pixel]:
				pixel = candidate
		links.append([pixel, edge, result.edges[edge]])
	return links


## Returns [edge slot, shape recognizer id, strength], one per outline cell.
static func edges_to_shapes(result: PerceptionResult) -> Array[Array]:
	var links: Array[Array] = []
	for shape in result.shapes:
		var cells := {}
		for pixel in shape.outline:
			cells[(pixel / 64 / 4) * 16 + pixel % 64 / 4] = true
		for cell: int in cells:
			if links.size() == LIMIT:
				return links
			var edge := cell * 4
			for channel in 4:
				if result.edges[cell * 4 + channel] > result.edges[edge]:
					edge = cell * 4 + channel
			links.append([edge, "shape:" + shape.kind(), shape.strength()])
	return links
