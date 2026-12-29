extends RefCounted
## Layer 1: how strongly each part of the picture contains edges in each of
## four directions.
##
## Output order matches the edge slots in layout.json: row, column, channel.
## Channels are edge directions: 0 = "-", 1 = "/", 2 = "|", 3 = "\".

const SIZE := 64
const CELLS := 16
const CHANNELS := 4
const CELL_SIZE := SIZE / CELLS
## Gradients weaker than this are ignored as noise.
const MIN_GRADIENT := 0.25
## Total gradient that a clear line leaves in one cell.
const FULL_STRENGTH := 3.0


static func process(ink: PackedFloat32Array) -> PackedFloat32Array:
	var edges := PackedFloat32Array()
	edges.resize(CELLS * CELLS * CHANNELS)
	for y in range(1, SIZE - 1):
		for x in range(1, SIZE - 1):
			var i := y * SIZE + x
			# Sobel filters, scaled so that a full step gives 1.
			var right := (ink[i - SIZE + 1] + 2.0 * ink[i + 1] + ink[i + SIZE + 1]
					- ink[i - SIZE - 1] - 2.0 * ink[i - 1] - ink[i + SIZE - 1]) / 4.0
			var up := (ink[i - SIZE - 1] + 2.0 * ink[i - SIZE] + ink[i - SIZE + 1]
					- ink[i + SIZE - 1] - 2.0 * ink[i + SIZE] - ink[i + SIZE + 1]) / 4.0
			var gradient := sqrt(right * right + up * up)
			if gradient < MIN_GRADIENT:
				continue
			# An edge runs at a right angle to its gradient.
			var channel := posmod(roundi((atan2(up, right) + PI / 2) / (PI / 4)), CHANNELS)
			edges[((y / CELL_SIZE) * CELLS + x / CELL_SIZE) * CHANNELS + channel] += gradient
	for i in edges.size():
		edges[i] = minf(edges[i] / FULL_STRENGTH, 1.0)
	return edges


## The strongest edge in the cell containing a pixel.
static func strength_at(edges: PackedFloat32Array, pixel: int) -> float:
	var cell := ((pixel / SIZE / CELL_SIZE) * CELLS + (pixel % SIZE) / CELL_SIZE) * CHANNELS
	return maxf(maxf(edges[cell], edges[cell + 1]), maxf(edges[cell + 2], edges[cell + 3]))
