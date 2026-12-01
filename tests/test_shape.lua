-- utils/shape.lua: shape words and ids, size along own axes, half size along a direction, bounding radius
local T = ...
local Shape, SHAPE = MGE.Shape, MGE.SHAPE

T.test("shape: words and ids", function()
    T.eq(Shape.word("sphere"), "sphere", "plain")
    T.eq(Shape.word("  Capsule 1"), "cylinder", "first word, any case, capsule is a pill")
    T.eq(Shape.word("cube"), "box", "cube is a box")
    T.eq(Shape.word("custom model.obj"), nil, "a model isn't one")
    T.eq(Shape.word(nil), nil, "no line")
    T.eq(Shape.nameOf(SHAPE.CAPSULE), "cylinder", "id to name")
    T.eq(Shape.nameOf(7), "box", "unknown id: box")
    T.eq(Shape.ID[Shape.nameOf(SHAPE.SPHERE)], SHAPE.SPHERE, "round trip")
end)

T.test("shape: extents, half along a direction, radius", function()
    T.nearList(Shape.extents({ 0.2, 0, 0 }, "sphere"), { 0.4, 0.4, 0.4 }, 1e-12, "sphere: diameter")
    T.nearList(Shape.extents({ 0.1, -0.3, 0 }, "cylinder"), { 0.2, 0.2, 0.5 }, 1e-12, "pill: caps on z, abs")
    local c = math.sqrt(0.5)
    local turned = { { c, c, 0 }, { -c, c, 0 }, { 0, 0, 1 } } -- 45 degrees about z, rows local axes
    T.near(Shape.halfAlong(0.2, 0.2, 0.2, "box", turned, { 1, 0, 0 }), 0.2 * c, 1e-12, "turned box: the diagonal")
    local lying = { { 0, 0, 1 }, { 0, 1, 0 }, { 1, 0, 0 } } -- local z along world x
    T.near(Shape.halfAlong(0.1, 0.6, 0, "cylinder", lying, { 1, 0, 0 }), 0.4, 1e-12, "pill along its length")
    T.near(Shape.halfAlong(0.1, 0.6, 0, "cylinder", lying, { 0, 0, 1 }), 0.1, 1e-12, "pill across")
    T.near(Shape.radius(1, 2, 2, "box"), 1.5, 1e-12, "box: half diagonal")
    T.near(Shape.radius(0.1, 0.6, 0, "cylinder"), 0.4, 1e-12, "pill: half length + radius")
    T.near(Shape.radius(-0.3, 0, 0, "sphere"), 0.3, 1e-12, "sphere: abs radius")
end)
