-- ExplosivesWalls: explosions damage walls, doors and windows (works without ExplosivesFuel).
-- Every vanilla explosion (placed or thrown pipe bomb, aerosol bomb, ExplosivesFuel fuel/car explosions)
-- goes through IsoTrap.triggerExplosion, which fires OnThrowableExplode(trap, square) first.
-- Structural damage = power * K * (1 - d/range)^2, d = cells from the blast cell to the wall edge
-- (0 = the bomb lies against it). Damage adds up on the wall (ModData) or the door's own health,
-- so an axe and a bomb work together. Floors, furniture and stairs are never damaged.
-- Numbers: _devnotes/Explosives/README.md "벽·문 파괴 수치 기준".

Explosives = Explosives or {}
local E = Explosives

E.K = 11.2 -- two contact pipe bombs (2 x 1008) beat 2000 (secure door, brick)
E.WINDOW_HP = 50
-- wall hit points by the tile's MaterialType, same unit as IsoDoor health
E.WALL_HP = {
    Glass = 50, Glass_Light = 50, Glass_Solid = 50,
    Wood = 500, Plaster = 600, Wood_Solid = 800,
    Brick = 2000, Cinderblock = 2000,
    Metal = 2500, Metal_Large = 2500, Metal_Solid = 2500,
    Stone = 3000, Concrete = 3000,
}
E.WALL_HP_INDOOR = 600   -- no MaterialType, both sides indoors
E.WALL_HP_OUTDOOR = 2000 -- no MaterialType, either side outdoors

local function log(msg) print("[Explosives] " .. tostring(msg)) end

-- damage at distance d (cells) from a blast of this power and range
function E.structDamage(power, range, d)
    if not power or not range or range <= 0 or d >= range then return 0 end
    if d < 0 then d = 0 end
    local f = 1 - d / range
    return power * E.K * f * f
end

-- a wall edge: the square that owns it and its direction. The two cells it separates:
-- north edge of (x,y) = (x,y-1)|(x,y); west edge = (x-1,y)|(x,y).
local function edgeCells(x, y, north)
    if north then return x, y - 1, x, y end
    return x - 1, y, x, y
end

-- distance from the blast cell centre to the edge midpoint, minus half a cell (contact = 0)
local function edgeDistance(bx, by, x, y, north)
    local mx, my
    if north then mx, my = x + 0.5, y else mx, my = x, y + 0.5 end
    local dx, dy = (bx + 0.5) - mx, (by + 0.5) - my
    local d = math.sqrt(dx * dx + dy * dy) - 0.5
    if d < 0 then d = 0 end
    return d
end

-- line of sight from the blast cell to the near-side cell of the edge, through clear/open things only
function E.losName(cell, x0, y0, z, x1, y1)
    if x0 == x1 and y0 == y1 then return "Clear" end
    local r = LosUtil.lineClear(cell, x0, y0, z, x1, y1, z, false)
    return r and tostring(r) or "nil"
end

local function reaches(cell, bx, by, z, x, y, north)
    local ax, ay, cx, cy = edgeCells(x, y, north)
    -- near side = the cell on the blast's side of the edge
    local nx, ny
    if north then
        if by >= y then nx, ny = cx, cy else nx, ny = ax, ay end
    else
        if bx >= x then nx, ny = cx, cy else nx, ny = ax, ay end
    end
    local name = E.losName(cell, bx, by, z, nx, ny)
    return name == "Clear" or name == "ClearThroughOpenDoor" or name == "ClearThroughWindow", name
end

local function isOutsideEdge(cell, x, y, z, north)
    local ax, ay, cx, cy = edgeCells(x, y, north)
    local a = cell:getGridSquare(ax, ay, z)
    local c = cell:getGridSquare(cx, cy, z)
    return (not a) or (not c) or a:isOutside() or c:isOutside()
end

function E.wallHP(obj, north)
    local props = obj:getProperties()
    local mt = props and props:get("MaterialType")
    if mt and E.WALL_HP[mt] then return E.WALL_HP[mt], mt end
    local sq = obj:getSquare()
    if sq and isOutsideEdge(sq:getCell(), sq:getX(), sq:getY(), sq:getZ(), north) then
        return E.WALL_HP_OUTDOOR, "none-outdoor"
    end
    return E.WALL_HP_INDOOR, "none-indoor"
end

-- which edges a plain wall object stands on (a corner WallNW piece stands on both)
local function wallEdges(props)
    local n = props:has("WallN") or props:has("WallNW")
    local w = props:has("WallW") or props:has("WallNW")
    return n, w
end

local function isDoorFrame(props)
    return props:has("DoorWallN") or props:has("DoorWallW")
end

-- remove a wall like the sledgehammer does (ISDestroyStuffAction: transmitRemoveItemFromSquare),
-- with the windows on the same edge
local function removeWall(sq, obj, north)
    local objs = sq:getObjects()
    for i = objs:size() - 1, 0, -1 do
        local o = objs:get(i)
        if instanceof(o, "IsoWindow") and o:getNorth() == north then sq:transmitRemoveItemFromSquare(o) end
    end
    sq:transmitRemoveItemFromSquare(obj)
end

-- player-built pieces (IsoThumpable) on an edge: walls, low walls/fences, door frames with doors, windows.
-- Player-built furniture has no edge flag and is left alone (furniture is never damaged).
local function thumpableEdge(o)
    local props = o:getProperties()
    if o:isDoor() or o:isWindow() then return true end
    if not props then return false end
    return props:has("WallN") or props:has("WallW") or props:has("WallNW") or props:has("WindowN") or props:has("WindowW")
        or props:has("HoppableN") or props:has("HoppableW")
end

-- Barricades (IsoBarricade: planks 1000 each, metal sheet 5000, metal bars) sit on either side of a door or
-- window. The one on the blast's side takes the damage first and only what is left goes on to the door / window;
-- the far one takes what the door / window did not stop. Vanilla Damage() hits one plank per call, so call it until
-- the damage is used up. Returns the damage left over.
local function hitBarricade(b, dmg, out, t)
    if not b or dmg <= 0 then return dmg end
    -- getHealth() is the outermost plank (or the metal) only, not the sum: when a call breaks a plank, it used
    -- that plank's whole health and the next plank shows up
    local left = dmg
    for _ = 1, 8 do
        local h0, p0 = b:getHealth(), b:getNumPlanks()
        if h0 <= 0 or left <= 0 then break end
        b:Damage(left)
        local used
        if b:getNumPlanks() < p0 or b:getHealth() <= 0 then used = h0 else used = h0 - b:getHealth() end
        if used <= 0 then break end
        left = left - used
    end
    local gone = b:getHealth() <= 0
    if gone and b:getSquare() then b:getSquare():transmitRemoveItemFromSquare(b) end
    out[#out + 1] = { kind = "barricade", x = t.sq:getX(), y = t.sq:getY(), north = t.north, d = t.d or 0, dmg = dmg,
        los = t.los, hp = nil, broken = gone, left = (not gone) and b:getHealth() or nil }
    return math.max(0, left)
end

-- which barricade is on the blast's side: the one on the opening's own square when the blast is on that side
local function barricadesFor(o, blastOnOwnSide)
    local same = o.getBarricadeOnSameSquare and o:getBarricadeOnSameSquare() or nil
    local opp = o.getBarricadeOnOppositeSquare and o:getBarricadeOnOppositeSquare() or nil
    if blastOnOwnSide then return same, opp end
    return opp, same
end

-- apply structural damage around a blast. Returns a list of what happened (for tests and logs).
function E.damageStructures(square, power, range)
    local out = {}
    if not square or not power or power <= 0 or not range or range <= 0 then return out end
    local cell = square:getCell()
    local bx, by, z = square:getX(), square:getY(), square:getZ()
    local r = math.ceil(range)
    local doors, walls, windows, built = {}, {}, {}, {}
    for x = bx - r, bx + r + 1 do
        for y = by - r, by + r + 1 do
            local sq = cell:getGridSquare(x, y, z)
            if sq then
                local objs = sq:getObjects()
                for i = 0, objs:size() - 1 do
                    local o = objs:get(i)
                    if instanceof(o, "IsoDoor") then
                        doors[#doors + 1] = { sq = sq, o = o, north = o:getNorth() }
                    elseif instanceof(o, "IsoWindow") then
                        windows[#windows + 1] = { sq = sq, o = o, north = o:getNorth() }
                    elseif instanceof(o, "IsoThumpable") then
                        if thumpableEdge(o) then built[#built + 1] = { sq = sq, o = o, north = o:getNorth() } end
                    elseif o:getProperties() then
                        local props = o:getProperties()
                        if not isDoorFrame(props) then
                            local n, w = wallEdges(props)
                            if n then walls[#walls + 1] = { sq = sq, o = o, north = true } end
                            if w then walls[#walls + 1] = { sq = sq, o = o, north = false } end
                        end
                    end
                end
            end
        end
    end
    local function hitFor(t)
        local x, y = t.sq:getX(), t.sq:getY()
        local d = edgeDistance(bx, by, x, y, t.north)
        local dmg = E.structDamage(power, range, d)
        if dmg <= 0 then return 0, d, "range" end
        local ok, los = reaches(cell, bx, by, z, x, y, t.north)
        if not ok then return 0, d, los end
        return dmg, d, los
    end
    -- is the blast on the opening's own square side of the edge? (north edge of (x,y): own side = y >= edge)
    local function ownSide(t)
        if t.north then return by >= t.sq:getY() end
        return bx >= t.sq:getX()
    end
    for _, t in ipairs(windows) do
        local dmg, d, los = hitFor(t)
        t.d, t.los = d, los
        local near, far = barricadesFor(t.o, ownSide(t))
        dmg = hitBarricade(near, dmg, out, t)
        if dmg >= E.WINDOW_HP and not t.o:isSmashed() then
            t.o:smashWindow()
            out[#out + 1] = { kind = "window", x = t.sq:getX(), y = t.sq:getY(), north = t.north, d = d, dmg = dmg, los = los, broken = true }
            hitBarricade(far, dmg - E.WINDOW_HP, out, t)
        end
    end
    -- doors: map doors (IsoDoor) and player-built doors (IsoThumpable:isDoor) both keep their own health, so an
    -- axe and a bomb add up
    local function hitOpening(t, kind, destroyFn)
        local dmg, d, los = hitFor(t)
        if dmg <= 0 then return end
        t.d, t.los = d, los
        local near, far = barricadesFor(t.o, ownSide(t))
        dmg = hitBarricade(near, dmg, out, t)
        if dmg <= 0 then return end
        local hp = t.o:getHealth()
        local left = hp - math.floor(dmg)
        local rec = { kind = kind, x = t.sq:getX(), y = t.sq:getY(), north = t.north, d = d, dmg = dmg, los = los, hp = hp }
        if left <= 0 then
            destroyFn(t)
            rec.broken = true
            hitBarricade(far, -left, out, t)
        else
            t.o:setHealth(left)
            rec.left = left
        end
        out[#out + 1] = rec
    end
    for _, t in ipairs(doors) do hitOpening(t, "door", function(tt) tt.o:destroy() end) end
    -- player-built walls, fences, doors and windows: their own health (vanilla zombies thump the same number)
    for _, t in ipairs(built) do
        if t.o:getSquare() then
            local kind = t.o:isDoor() and "built-door" or (t.o:isWindow() and "built-window" or "built-wall")
            hitOpening(t, kind, function(tt) tt.o:destroy() end)
        end
    end
    for _, t in ipairs(walls) do
        local dmg, d, los = hitFor(t)
        if dmg > 0 and t.o:getSquare() then
            local hp, mt = E.wallHP(t.o, t.north)
            local md = t.o:getModData()
            local key = t.north and "ExplDmgN" or "ExplDmgW"
            local total = (md[key] or 0) + dmg
            local rec = { kind = "wall", x = t.sq:getX(), y = t.sq:getY(), north = t.north, d = d, dmg = dmg, los = los, hp = hp, mt = mt, total = total }
            if total >= hp then
                removeWall(t.sq, t.o, t.north)
                rec.broken = true
            else
                md[key] = total
            end
            out[#out + 1] = rec
        end
    end
    for _, rec in ipairs(out) do
        log(string.format("%s %d,%d,%s d=%.2f dmg=%.0f los=%s hp=%s %s", rec.kind, rec.x, rec.y,
            rec.north and "N" or "W", rec.d, rec.dmg, tostring(rec.los), tostring(rec.hp or ""),
            rec.broken and "BROKEN" or ("left " .. tostring(rec.left or (rec.hp and rec.total and (rec.hp - rec.total)) or ""))))
    end
    return out
end

E.lastBlast = nil
local function onThrowableExplode(trap, square)
    if isClient() then return end -- the server (or single player) owns the world change
    local sq = square or (trap and trap:getSquare())
    if not trap or not sq then return end
    local power, range = trap:getExplosionPower(), trap:getExplosionRange()
    local res = E.damageStructures(sq, power, range)
    E.lastBlast = { x = sq:getX(), y = sq:getY(), z = sq:getZ(), power = power, range = range, results = res }
end
Events.OnThrowableExplode.Add(onThrowableExplode)
