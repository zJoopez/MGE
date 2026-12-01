-- Shape names and size math shared by objects, atmo objects and body parts. Names are the file words: "box",
-- "sphere", "cylinder" (a pill). Sides: box full sides, sphere x radius, pill x radius y length along local z.
-- Ids are get_obj_shape's, BodyInfo.shape uses the same. Atmo lines are read by Atmo Play's Colliders.shapeOf

local SHAPE = MGE.SHAPE

---@class Shape
local Shape = {}

---Name by shape id
Shape.NAME = { [SHAPE.SPHERE] = "sphere", [SHAPE.BOX] = "box", [SHAPE.CAPSULE] = "cylinder" }
---Shape id by name
Shape.ID = { sphere = SHAPE.SPHERE, box = SHAPE.BOX, cylinder = SHAPE.CAPSULE }

-- the words the game reads in object and body shape lines
local WORDS = { box = "box", cube = "box", sphere = "sphere", cylinder = "cylinder", capsule = "cylinder" }

---A shape line's name, nil when it isn't one (empty, a custom model)
---@param text string?
---@return string?
function Shape.word(text)
    local word = type(text) == "string" and text:match("^%s*(%a+)")
    return word and WORDS[word:lower()] or nil
end

---Name of a shape id, unknown ones a box
---@param id integer?
---@return string
function Shape.nameOf(id)
    return Shape.NAME[id] or "box"
end

---Size along the shape's own axes: box sides, sphere 2r, pill 2r 2r and length + 2r (along local z)
---@param sides number[]
---@param name string
---@return number[]
function Shape.extents(sides, name)
    local x, y, z = math.abs(sides[1]), math.abs(sides[2]), math.abs(sides[3])
    if name == "sphere" then return { 2 * x, 2 * x, 2 * x } end
    if name == "cylinder" then return { 2 * x, 2 * x, y + 2 * x } end
    return { x, y, z }
end

---Half a turned shape's size along a unit direction
---@param sx number
---@param sy number
---@param sz number
---@param name string
---@param localAxes number[][] local x, y, z in world space
---@param dir number[]
---@return number
function Shape.halfAlong(sx, sy, sz, name, localAxes, dir)
    if name == "sphere" then return math.abs(sx) end
    local d1, d2, d3 = dir[1], dir[2], dir[3]
    local l3 = localAxes[3]
    local along3 = math.abs(l3[1] * d1 + l3[2] * d2 + l3[3] * d3)
    if name == "cylinder" then return math.abs(sx) + along3 * math.abs(sy) / 2 end
    local l1, l2 = localAxes[1], localAxes[2]
    local along1 = math.abs(l1[1] * d1 + l1[2] * d2 + l1[3] * d3)
    local along2 = math.abs(l2[1] * d1 + l2[2] * d2 + l2[3] * d3)
    return (along1 * math.abs(sx) + along2 * math.abs(sy) + along3 * math.abs(sz)) / 2
end

---Bounding sphere radius around the center
---@param sx number
---@param sy number
---@param sz number
---@param name string
---@return number
function Shape.radius(sx, sy, sz, name)
    sx, sy, sz = math.abs(sx), math.abs(sy), math.abs(sz)
    if name == "sphere" then return sx end
    if name == "cylinder" then return sy / 2 + sx end
    return math.sqrt(sx * sx + sy * sy + sz * sz) / 2
end

MGE.Shape = Shape
