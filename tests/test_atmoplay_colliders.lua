-- atmoplay/colliders.lua: atmo entities to collision shapes, skip reasons, distances
local T = ...
local Colliders = ATMOPLAY.Colliders

T.test("entities are read like the game's atmo parser", function()
    local entities, header = Colliders.entities({
        "shader dark",
        "env_obj a", "   collide 1 1",
        "   shape box",
        "   size 1 2 3",
        "   pos 0 0 0",
        "   pos 1 1 1",
        "player 0",
        "   pos 9 9 9",
        "env_obj b", "   collide 1 1",
        "   shape sphere",
    })
    T.eq(#header, 1, "header line")
    T.eq(#entities, 2, "two entities")
    T.eq(entities[1].props.sides, "1 2 3", "size is sides")
    T.eq(entities[1].props.pos, "1 1 1", "the later line wins, the player section is ignored")
    T.eq(entities[2].props.shape, "sphere", "second entity")
end)

T.test("collidable shapes and skip reasons", function()
    local colliders, stats = Colliders.build(T.lines([[
env_obj box
   collide 1 1
   shape box
   pos 1 2 3
   sides 2 4 -6
   friction 10000.00
   flag 8
   bounce 0.1
env_obj ball
   collide 1 1
   shape sphere
   pos 0 0 0
   sides 0.5 0 0
env_obj pill
   collide 1 1
   shape capsule
   pos 0 0 0
   sides 0.2 1 0
env_obj model
   collide 1 1
   shape custom tree
   pos 0 0 0
env_obj randomized
   collide 1 1
   shape box
   pos 0 0 0
   rpos 1 1 1
env_obj counted
   collide 1 1
   pos 0 0 0
   count 5
env_obj spinning
   collide 1 1
   pos 0 0 0
   rotate 0 0 1
env_obj child
   collide 1 1
   pos 0 0 0
   parent box
env_obj nowhere
   collide 1 1
   shape box
env_obj hidden
   collide 1 1
   pos 5 5 5
   visible 0
env_obj leveled
   collide 1 1
   pos 6 6 6
   min_level 2]]))
    T.eq(stats.total, 11, "entities")
    T.eq(stats.collidable, 5, "box, ball, pill, hidden, leveled")
    T.eq(#colliders, 5, "collider list")
    T.eq(stats.skipped.model, 1, "custom model")
    T.eq(stats.skipped.random, 2, "rpos and count")
    T.eq(stats.skipped.animated, 1, "rotate")
    T.eq(stats.skipped.parented, 1, "parent")
    T.eq(stats.skipped.unplaced, 1, "no pos")
    local box, ball, pill, hidden, leveled = colliders[1], colliders[2], colliders[3], colliders[4], colliders[5]
    T.eq(box.index, 1, "index is the entity's place")
    T.eq(box.sides[3], 6, "sides are made positive")
    T.eq(box.group, "box|10000||0.1", "friction and bounce written as numbers, the static bit left out")
    T.eq(box.flag, 8, "flag")
    T.near(box.bounce, 0.1, 1e-9, "bounce")
    T.eq(ball.shape, "sphere", "sphere")
    T.eq(ball.group, "sphere|", "no friction line")
    T.eq(ball.sides[2], Colliders.MIN_SIDE, "zero sides become the minimum")
    T.eq(pill.shape, "cylinder", "capsule is a cylinder")
    T.eq(hidden.visible, false, "visible 0: solid, not drawn")
    T.eq(hidden.index, 10, "index counts the skipped ones too")
    T.eq(leveled.visible, true, "graphics level doesn't change collision")
    T.eq(Colliders.build({ "env_obj x", "   collide 1 1", "   pos 0 0 0" })[1].shape, "box", "no shape line: a box")
end)

T.test("pool groups: shape, friction, hardness, bounce and flag bits, each left out at its default", function()
    T.eq(Colliders.groupKey("box", { friction = "10000" }), "box|10000", "friction only")
    T.eq(Colliders.groupKey("box", { friction = "10000", hardness = "0.000000" }), "box|10000", "hardness 0 is the default")
    T.eq(Colliders.groupKey("sphere", { hardness = "2" }), "sphere||2", "hardness only")
    T.eq(Colliders.groupKey("box", { friction = "5", hardness = "0.5" }), "box|5|0.5", "both")
    T.eq(Colliders.groupKey("box", { bounce = "10" }), "box|||10", "bounce: set live, replays wouldn't have it")
    T.eq(Colliders.groupKey("box", { flag = "8" }), "box|", "the static bit alone: no flag part")
    T.eq(Colliders.groupKey("box", { flag = "24" }), "box||||16", "static + nogrip: the nogrip bit")
    T.eq(Colliders.groupKey("box", { flag = "6" }), "box||||6", "a prop's weapon flag")
    T.eq(Colliders.groupKey("box"), "box|", "no lines")
    local shape, friction, hardness, bounce, flag = Colliders.splitGroup("box|5|0.5|10|16")
    T.eq(table.concat({ shape, friction, hardness, bounce, flag }, "/"), "box/5/0.5/10/16", "split back")
    shape, friction, hardness, bounce, flag = Colliders.splitGroup("box|10000")
    T.eq(table.concat({ shape, friction, hardness, bounce, flag }, "/"), "box/10000///", "a short key splits too")
    local colliders = Colliders.build(T.lines([[
env_obj soft
   collide 1 1
   pos 0 0 0
   hardness 0.000000
env_obj hard
   collide 1 1
   pos 1 0 0
   hardness 3]]))
    T.eq(colliders[1].group, "box|", "hardness 0: the plain box group")
    T.eq(colliders[2].group, "box||3", "hardness 3: its own")
end)

T.test("distance to boxes, spheres and cylinders", function()
    local colliders = Colliders.build({
        "env_obj box", "   collide 1 1", "   shape box", "   pos 0 0 0", "   sides 2 2 2",
        "env_obj ball", "   collide 1 1", "   shape sphere", "   pos 10 0 0", "   sides 1 0 0",
        "env_obj pill", "   collide 1 1", "   shape cylinder", "   pos 20 0 0", "   sides 1 4 0",
        "env_obj turned", "   collide 1 1", "   shape box", "   pos 30 0 0", "   sides 4 1 1", "   rot 0 0 90",
    })
    local box, ball, pill, turned = colliders[1], colliders[2], colliders[3], colliders[4]
    T.near(Colliders.distance(box, { 0.5, 0, 0 }), 0, 1e-9, "inside the box")
    T.near(Colliders.distance(box, { 4, 0, 0 }), 3, 1e-9, "from a face")
    T.near(Colliders.distance(box, { 4, 5, 0 }), 5, 1e-9, "from an edge: 3-4-5")
    T.near(Colliders.distance(ball, { 13, 0, 0 }), 2, 1e-9, "sphere")
    -- a capsule: radius 1, length 4 along local z, rounded ends: from (20,0,5) the end cap's centre is 3
    -- away, minus the radius
    T.near(Colliders.distance(pill, { 20, 0, 5 }), 2, 1e-9, "cylinder end: length along local z")
    T.near(Colliders.distance(pill, { 23, 0, 0 }), 2, 1e-9, "cylinder side")
    -- 4 long along x, turned 90 degrees around z: long along y
    T.near(Colliders.distance(turned, { 30, 1.9, 0 }), 0, 1e-9, "turned box reaches along y")
    T.near(Colliders.distance(turned, { 31.5, 0, 0 }), 1, 1e-9, "turned box is thin along x")
    T.near(box.radius, math.sqrt(12) / 2, 1e-9, "bounding radius")
end)

T.test("frameOf matches MGE's (rotX(-x) rotY(-y) rotZ(-z))", function()
    local f = Colliders.frameOf({ 0, 0, 90 })
    -- rotZ(-90): local x goes to world -y
    T.near(f[1][1], 0, 1e-9, "f11")
    T.near(f[2][1], -1, 1e-9, "f21")
    T.near(f[1][2], 1, 1e-9, "f12")
end)

T.test("collide lines: none is drawn only (statics skipped, props never real), the copies' solid option", function()
    local colliders, stats, props = Colliders.build(T.lines([[
env_obj plain
   pos 0 0 0
env_obj player
   pos 1 0 0
   collide 1 0
env_obj objects
   pos 2 0 0
   collide 0 1
env_obj off
   pos 3 0 0
   collide 0 0
env_obj prop
   pos 4 0 0
   flag 0]]))
    T.eq(stats.skipped.drawn, 2, "no line and 0 0: drawn only")
    T.eq(#colliders, 2, "Player or Objects on: solid")
    T.eq(colliders[1].noPlayer, nil, "player on")
    T.eq(colliders[1].noObjects, true, "objects off")
    T.eq(colliders[2].noPlayer, true, "player off")
    T.eq(colliders[2].noObjects, nil, "objects on")
    T.eq(#props, 1, "a prop without a line is still a prop (it flies drawn)")
    T.eq(props[1].noReal, true, "never real")
    local copies = Colliders.build(T.lines("env_obj copy\n   pos 0 0 0"), { solid = true, firstIndex = 7 })
    T.eq(#copies, 1, "solid: no line needed")
    T.eq(copies[1].noPlayer or copies[1].noObjects, nil, "both on")
    T.eq(copies[1].index, 7, "indices from firstIndex")
end)
