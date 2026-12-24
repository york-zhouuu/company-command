extends "res://street/block.gd"
# Inspection camera only. Keep the same random stream without tree occlusion.
func tree(p,h):
    super.tree(p-Vector3.UP*40.,h)
