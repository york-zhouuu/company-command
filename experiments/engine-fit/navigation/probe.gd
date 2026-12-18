extends SceneTree

# Standalone navigation probe. No game world, model or rendered scene.
const START := Vector3(0.5, 0, 1)
const GOAL := Vector3(5.5, 0, 1)
const ROUNDS := 10
var nav := NavigationServer3D
var world: RID
var regions: Array[RID] = []

func _initialize() -> void:
    run.call_deferred()

func add_region(x: float) -> void:
    var mesh := NavigationMesh.new()
    mesh.set_vertices(PackedVector3Array([
        Vector3(x, 0, 0), Vector3(x+2, 0, 0),
        Vector3(x+2, 0, 2), Vector3(x, 0, 2)]))
    mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
    var region := nav.region_create()
    nav.region_set_navigation_mesh(region, mesh)
    nav.region_set_map(region, world)
    regions.append(region)

func reaches_goal(exclude_passage: bool) -> bool:
    var params := NavigationPathQueryParameters3D.new()
    params.map = world
    params.start_position = START
    params.target_position = GOAL
    if exclude_passage:
        params.excluded_regions = [regions[1]]
    var result := NavigationPathQueryResult3D.new()
    nav.query_path(params, result)
    var path := result.path
    # A partial route to the near side still has points.
    return not path.is_empty() and path[-1].is_equal_approx(GOAL)

func run() -> void:
    world = nav.map_create()
    nav.map_set_active(world, true)
    for x in [0.0, 2.0, 4.0]:
        add_region(x)
    for i in range(8):
        await physics_frame
    var old_now := 0
    var correct_later := 0
    var split_ok := 0
    var all_queries := 0
    var stale_belief_lost := 0
    for i in range(ROUNDS):
        for closed in [true, false]:
            var version := nav.map_get_iteration_id(world)
            nav.region_set_enabled(regions[1], not closed)
            var now := reaches_goal(false)
            var waits := 0
            while nav.map_get_iteration_id(world) == version and waits < 32:
                await physics_frame
                waits += 1
            var later := reaches_goal(false)
            old_now += int(now == closed)
            correct_later += int(later != closed and nav.map_get_iteration_id(world) != version)
            if closed and not reaches_goal(false):
                stale_belief_lost += 1
            all_queries += 1
    print("global changes=", all_queries, " immediate_old=", old_now, " synced_correct=", correct_later)
    print("global closure cases=", ROUNDS, " old_route_unavailable_after_sync=", stale_belief_lost)
    # Keep the baked regions intact. Supply different knowledge per query.
    var base := nav.map_get_iteration_id(world)
    for i in range(ROUNDS):
        for closed in [true, false]:
            var last_report_closed: bool = not closed
            var before_report := reaches_goal(last_report_closed)
            var local_check := reaches_goal(closed)
            var repeat_old := reaches_goal(last_report_closed)
            var after_report := reaches_goal(closed)
            if before_report == closed and local_check != closed and repeat_old == before_report and after_report == local_check:
                split_ok += 1
            if i == 0:
                print("closed=", closed, " old_reaches=", before_report, " current_reaches=", local_check, " old_again=", repeat_old, " updated_reaches=", after_report)
    var no_rebuild := base == nav.map_get_iteration_id(world)
    print("per_query cases=", all_queries, " separated=", split_ok, " same_map_version=", no_rebuild)
    for r in regions:
        nav.free_rid(r)
    nav.free_rid(world)
    quit(0 if correct_later == all_queries and split_ok == all_queries and no_rebuild else 1)
