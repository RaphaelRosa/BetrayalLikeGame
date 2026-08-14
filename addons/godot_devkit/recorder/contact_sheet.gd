extends RefCounted
## The ONE inline image the recorder ever offers: a grid of small frames.
## Finding frames get a red border; the numbered legend rides in the JSON
## response (drawing text onto an Image is not worth the pain yet).

const MAX_CELLS := 25
const MAX_SHEET_EDGE := 2048
const BORDER := 4


static func compose(recording_dir: String, from_idx: int, to_idx: int, stride: int, finding_indices: Array) -> Dictionary:
	var indices: Array[int] = []
	var idx := from_idx
	while idx <= to_idx and indices.size() < MAX_CELLS:
		indices.append(idx)
		idx += maxi(stride, 1)
	if indices.is_empty():
		return {"error": "empty frame range"}
	var cells: Array[Image] = []
	var kept: Array[int] = []
	for i in indices:
		var image := Image.load_from_file(ProjectSettings.globalize_path("%s/frames/small/f%06d.jpg" % [recording_dir, i]))
		if image != null:
			cells.append(image)
			kept.append(i)
	if cells.is_empty():
		return {"error": "no frames on disk in range %d..%d" % [from_idx, to_idx]}
	var columns := ceili(sqrt(float(cells.size())))
	var rows := ceili(float(cells.size()) / columns)
	var cell_w: int = cells[0].get_width()
	var cell_h: int = cells[0].get_height()
	var sheet := Image.create_empty(columns * cell_w, rows * cell_h, false, Image.FORMAT_RGB8)
	for i in cells.size():
		var at := Vector2i((i % columns) * cell_w, (i / columns) * cell_h)
		cells[i].convert(Image.FORMAT_RGB8)
		sheet.blit_rect(cells[i], Rect2i(0, 0, cell_w, cell_h), at)
		if finding_indices.has(kept[i]):
			_border(sheet, Rect2i(at, Vector2i(cell_w, cell_h)), Color(0.9, 0.1, 0.1))
	if sheet.get_width() > MAX_SHEET_EDGE or sheet.get_height() > MAX_SHEET_EDGE:
		var scale := float(MAX_SHEET_EDGE) / maxf(sheet.get_width(), sheet.get_height())
		sheet.resize(int(sheet.get_width() * scale), int(sheet.get_height() * scale), Image.INTERPOLATE_BILINEAR)
	var path := "%s/contact_sheet_%d_%d.png" % [recording_dir, from_idx, to_idx]
	sheet.save_png(path)
	return {
		"path": ProjectSettings.globalize_path(path),
		"cells": kept,
		"columns": columns,
		"highlighted": finding_indices,
	}


static func _border(sheet: Image, rect: Rect2i, color: Color) -> void:
	for band in [
		Rect2i(rect.position, Vector2i(rect.size.x, BORDER)),
		Rect2i(rect.position + Vector2i(0, rect.size.y - BORDER), Vector2i(rect.size.x, BORDER)),
		Rect2i(rect.position, Vector2i(BORDER, rect.size.y)),
		Rect2i(rect.position + Vector2i(rect.size.x - BORDER, 0), Vector2i(BORDER, rect.size.y)),
	]:
		sheet.fill_rect(band, color)
