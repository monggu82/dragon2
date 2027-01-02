class_name ChapterDataLoader
extends RefCounted

const CHAPTER_PATH_TEMPLATE := "res://data/chapters/chapter_%02d.json"

static func load_chapter_data(chapter_number: int) -> Dictionary:
	var path := CHAPTER_PATH_TEMPLATE % chapter_number
	if not FileAccess.file_exists(path):
		push_error("Chapter data file not found: " + path)
		return {}

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Failed to open chapter data file: " + path)
		return {}

	var raw_text := file.get_as_text()
	var json := JSON.new()
	var parse_err := json.parse(raw_text)
	if parse_err != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_error("Invalid JSON in chapter data file: %s (line %d)" % [path, json.get_error_line()])
		return {}

	return json.data
