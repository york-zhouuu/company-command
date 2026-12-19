extends "res://defense_view.gd"
func reset():
    view.change(0)
    super.reset()
    fight=preload("res://street/alley.gd").new(view.defense_cells())
    sync()

func advance():
    if fight.tick+1==3 and view.bench:view.test.fire_request(1)
    # Trigger the same committed building revisions in interactive play and the timed test.
    if fight.tick+1==7:view.change(1)
    if fight.tick+1==32:view.change(2)
    if fight.tick+1==70:view.change(3)
    super.advance()
