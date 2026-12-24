extends SceneTree
const Builder=preload("res://post/orders.gd")
const Rules=preload("res://post/rules.gd")
const Battle=preload("res://post/encounter.gd")
func _initialize():
    var book=Builder.new()
    var plans=JSON.parse_string(FileAccess.get_file_as_string("res://../views/post/plans.json"))
    assert(book.apply(["A箱","D网","D板","V板","U袋"]).actions==["D网","U袋"])
    assert(book.apply(["A袋","B袋","C袋","D袋","E袋"]).refused.size()==1)
    assert(book.apply(["A袋","B袋","C袋","D袋","E板","F板","G板","H板","I网","J网","K网"]).minutes==50)
    for i in 3:
        for raw in [Rules.new().plan(book,i),plans.profiles[i][0].plan]:
            var state=book.apply(raw)
            assert(state.refused.is_empty())
            var outcomes=[]
            for j in 3:
                var scene=Battle.new(state)
                scene.dispatch(j)
                while scene.end=="":scene.step()
                var r=scene.proof()
                outcomes.append([r.outcome,r.deaths,r.ticks])
            print(i," ",raw," ",state.zones," ",outcomes)
    quit()
