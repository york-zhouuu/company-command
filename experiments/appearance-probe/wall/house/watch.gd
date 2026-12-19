extends "res://defense_view.gd"
func reset():
    super.reset()
    fight=preload("res://street/alley.gd").new(view.defense_cells())
    sync()
