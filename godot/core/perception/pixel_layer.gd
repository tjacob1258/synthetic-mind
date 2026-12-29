extends RefCounted
## Layer 0: turns any picture into 64x64 "ink", from 0 (background) to 1.
##
## Ink is the difference from the background, so dark lines on white and white
## lines on black look the same to later layers.

const SIZE := 64
## Less contrast than this is treated as a blank picture.
const MIN_CONTRAST := 0.08
## How far lines must stand out from background noise.
const MIN_SIGNAL_TO_NOISE := 5.0


## Fits an image into the grid, keeping its proportions.
static func from_image(source: Image) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	values.resize(SIZE * SIZE)
	if source == null or source.is_empty():
		return values
	var paper := on_paper(source, SIZE)
	var width := paper.get_width()
	var height := paper.get_height()
	var left := (SIZE - width) / 2
	var top := (SIZE - height) / 2
	for y in SIZE:
		for x in SIZE:
			# Repeat the border outward, so padding adds no false edges.
			var color := paper.get_pixel(clampi(x - left, 0, width - 1), clampi(y - top, 0, height - 1))
			values[y * SIZE + x] = color.get_luminance()
	return values


## Returns a copy whose longer side is the given length. Transparent areas
## become white paper.
static func on_paper(source: Image, longer_side: int) -> Image:
	var image: Image = source.duplicate()
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	var paper := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
	paper.fill(Color.WHITE)
	paper.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
	var ratio := float(longer_side) / maxi(image.get_width(), image.get_height())
	var width := maxi(1, roundi(image.get_width() * ratio))
	var height := maxi(1, roundi(image.get_height() * ratio))
	# Halve repeatedly first: resizing in one jump would skip thin lines.
	while paper.get_width() >= width * 2 and paper.get_height() >= height * 2:
		paper.resize(maxi(width, paper.get_width() / 2), maxi(height, paper.get_height() / 2), Image.INTERPOLATE_BILINEAR)
	paper.resize(width, height, Image.INTERPOLATE_BILINEAR)
	return paper


## Returns SIZE * SIZE ink values, all 0 if the picture is blank.
static func process(values: PackedFloat32Array) -> PackedFloat32Array:
	var border := PackedFloat32Array()
	for i in SIZE:
		border.append_array([values[i], values[(SIZE - 1) * SIZE + i], values[i * SIZE], values[i * SIZE + SIZE - 1]])
	var background := _median(border)
	for i in border.size():
		border[i] = absf(border[i] - background)
	var noise := _median(border) * 1.4826  # Standard deviation, ignoring outliers.

	# Smooth before taking the difference's size, so that noise cancels out.
	var ink := _smooth(values, background)
	for i in ink.size():
		ink[i] = absf(ink[i])
	var sorted := ink.duplicate()
	sorted.sort()
	var count := sorted.size() / 100
	var peak := 0.0
	for i in count:
		peak += sorted[sorted.size() - 1 - i] / count
	# Smoothing reduces independent noise to 3/8.
	if peak < maxf(MIN_CONTRAST, MIN_SIGNAL_TO_NOISE * noise * 0.375):
		ink.fill(0.0)
		return ink
	for i in ink.size():
		ink[i] = minf(ink[i] / peak, 1.0)
	return ink


static func _median(values: PackedFloat32Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


## Subtracts the background and blurs with a 1-2-1 kernel each way.
static func _smooth(values: PackedFloat32Array, background: float) -> PackedFloat32Array:
	var rows := PackedFloat32Array()
	rows.resize(SIZE * SIZE)
	for y in SIZE:
		var row := y * SIZE
		for x in SIZE:
			rows[row + x] = (values[row + maxi(x - 1, 0)] + 2.0 * values[row + x] + values[row + mini(x + 1, SIZE - 1)]) / 4.0 - background
	var result := PackedFloat32Array()
	result.resize(SIZE * SIZE)
	for y in SIZE:
		var above := maxi(y - 1, 0) * SIZE
		var below := mini(y + 1, SIZE - 1) * SIZE
		for x in SIZE:
			result[y * SIZE + x] = (rows[above + x] + 2.0 * rows[y * SIZE + x] + rows[below + x]) / 4.0
	return result
