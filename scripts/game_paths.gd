class_name GamePaths
extends RefCounted
## Where the game keeps its own files: saves and settings live in the game
## folder (next to Mafia.exe, or the project folder when run from Godot)
## so the game can be copied, backed up or removed as one folder.
## If that folder can't be written to (for example under Program Files),
## everything falls back to Godot's user folder instead.

static var _base := ""


## The folder that holds saves/ and settings.cfg.
static func base_dir() -> String:
	if _base == "":
		var game_dir: String
		if OS.has_feature("editor"):
			game_dir = ProjectSettings.globalize_path("res://")
		else:
			game_dir = OS.get_executable_path().get_base_dir()
		_base = game_dir if _writable(game_dir) else "user://"
		if _base != "user://":
			_move_old_saves()
	return _base


static func saves_dir() -> String:
	return base_dir().path_join("saves")


## For game settings (a ConfigFile), so they sit beside the saves.
static func settings_path() -> String:
	return base_dir().path_join("settings.cfg")


## True when the game folder is somewhere we can write. Shown on screen so
## players know where their saves went.
static func in_game_folder() -> bool:
	return base_dir() != "user://"


## Where saves are, written out for people (a real path, not user://).
static func saves_dir_for_display() -> String:
	return ProjectSettings.globalize_path(saves_dir())


## Earlier versions saved to Godot's user folder (in AppData on Windows).
## Copy those saves into the game folder once, so nobody loses a match.
static func _move_old_saves() -> void:
	var old := "user://saves"
	if not DirAccess.dir_exists_absolute(old):
		return
	DirAccess.make_dir_recursive_absolute(saves_dir())
	for file in DirAccess.get_files_at(old):
		if file.ends_with(".json") and not FileAccess.file_exists(saves_dir().path_join(file)):
			DirAccess.copy_absolute(old.path_join(file), saves_dir().path_join(file))


static func _writable(dir: String) -> bool:
	if dir == "":
		return false
	var probe := dir.path_join(".mafia_write_test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true
