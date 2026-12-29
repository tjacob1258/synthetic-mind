extends RefCounted
## Saves minds as JSON files, without ever leaving only a broken file behind.
##
## Saving writes a temporary file, reads it back, and only then replaces the
## old one. The previous good save is kept as a backup, and loading falls back
## to it if the main file is missing or damaged.
##
##     <slot>.json   <slot>.json.bak   <slot>.json.tmp (only while saving)

const Contract := preload("res://core/contract/contract.gd")
const MindState := preload("res://core/model/mind_state.gd")
const DEFAULT_FOLDER := "user://minds"
const LAST := "last_opened.txt"


class LoadOutcome:
	## A valid mind_save document, or null if loading failed.
	var document: Variant = null
	## Problems with the main file. Can be set even if the backup worked.
	var errors: Array[String] = []
	var from_backup := false

	func ok() -> bool:
		return document != null


var _folder: String


func _init(folder: String = DEFAULT_FOLDER) -> void:
	_folder = folder


## Slots are file names: lowercase letters, digits, "_" and "-".
static func is_valid_slot(slot: String) -> bool:
	return RegEx.create_from_string("^[a-z0-9_-]{1,64}$").search(slot) != null and not slot.contains("\n")


func path_of(slot: String) -> String:
	return _folder.path_join(slot + ".json")


## Returns errors; if there are any, the existing save is untouched.
func save(state: MindState, slot: String) -> Array[String]:
	if not is_valid_slot(slot):
		return ["invalid slot name: " + slot]
	var folder_error := DirAccess.make_dir_recursive_absolute(_folder)
	if folder_error != OK:
		return ["cannot create %s: %s" % [_folder, error_string(folder_error)]]
	var path := path_of(slot)
	var temporary := path + ".tmp"
	var errors := _write_checked(state, temporary)
	if errors.is_empty() and FileAccess.file_exists(path) and Contract.load_document("mind_save", path).ok():
		# Never let a damaged save overwrite a good backup.
		var copy_error := DirAccess.copy_absolute(path, path + ".bak")
		if copy_error != OK:
			errors.append("cannot write backup: " + error_string(copy_error))
	if errors.is_empty():
		var rename_error := DirAccess.rename_absolute(temporary, path)
		if rename_error != OK:
			errors.append("cannot replace %s: %s" % [path, error_string(rename_error)])
	if not errors.is_empty() and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return errors


func load_mind(slot: String) -> LoadOutcome:
	var outcome := LoadOutcome.new()
	if not is_valid_slot(slot):
		outcome.errors = ["invalid slot name: " + slot]
		return outcome
	var main := Contract.load_document("mind_save", path_of(slot))
	outcome.document = main.document
	outcome.errors = main.errors
	if not main.ok():
		var backup := Contract.load_document("mind_save", path_of(slot) + ".bak")
		if backup.ok():
			outcome.document = backup.document
			outcome.from_backup = true
	return outcome


## Names of saved minds, sorted. Includes any that only have a backup left.
func list_slots() -> Array[String]:
	var slots: Array[String] = []
	if not DirAccess.dir_exists_absolute(_folder):
		return slots
	for file_name in DirAccess.get_files_at(_folder):
		var slot := file_name.trim_suffix(".bak").trim_suffix(".json")
		if file_name.trim_suffix(".bak").ends_with(".json") and is_valid_slot(slot) and slot not in slots:
			slots.append(slot)
	slots.sort()
	return slots


## Records which mind to reopen next time. "" for none.
func remember(slot: String) -> void:
	var file := FileAccess.open(_folder.path_join(LAST), FileAccess.WRITE)
	if file != null:
		file.store_string(slot)


## The remembered mind, or "" if there is none or its save is gone.
func remembered() -> String:
	var path := _folder.path_join(LAST)
	var slot := FileAccess.get_file_as_string(path).strip_edges() if FileAccess.file_exists(path) else ""
	return slot if slot in list_slots() else ""


## Writes the state, then proves that the file restores it exactly.
func _write_checked(state: MindState, path: String) -> Array[String]:
	var document := state.to_dict()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ["cannot write %s: %s" % [path, error_string(FileAccess.get_open_error())]]
	var stored := file.store_string(JSON.stringify(document, "  ", false, true) + "\n")
	file.close()
	if not stored:
		return ["cannot write " + path]
	var written := Contract.load_document("mind_save", path)
	if not written.ok():
		return written.errors
	if MindState.from_dict(written.document).to_dict() != document:
		return ["saved file does not match the mind"]
	return []
