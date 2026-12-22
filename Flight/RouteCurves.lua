--[[
    Xius Maps — Flight — Smooth hop polylines from recorded yard trajectories.
    Projects classic continent yards onto the painted canvas, Chaikin-smooths
    corners, and falls back to a light quadratic arc when a hop has no data.
]]

local addonName, ns = ...

local type = type
local ipairs = ipairs
local math_min = math.min
local math_max = math.max
local math_abs = math.abs
local math_sqrt = math.sqrt
local math_floor = math.floor
local math_log = math.log
local math_atan2 = math.atan2

local FP = ns.FlightPaths
local Tiles = ns.TileEngine
local RC = {}
ns.RouteCurves = RC
RC._hopCache = {}

function RC.ClearCache()
	local cache = RC._hopCache
	for k in pairs(cache) do
		cache[k] = nil
	end
end

local function ChaikinSmooth(xs, ys, iterations)
	local n = #xs
	if n < 3 then
		return xs, ys
	end
	local curX, curY = xs, ys
	for _ = 1, (iterations or 2) do
		local count = #curX
		if count < 3 then
			break
		end
		local nextX, nextY = { curX[1] }, { curY[1] }
		local out = 1
		for i = 1, count - 1 do
			local x1, y1 = curX[i], curY[i]
			local x2, y2 = curX[i + 1], curY[i + 1]
			if i > 1 then
				out = out + 1
				nextX[out] = x1 * 0.75 + x2 * 0.25
				nextY[out] = y1 * 0.75 + y2 * 0.25
			end
			if i < count - 1 then
				out = out + 1
				nextX[out] = x1 * 0.25 + x2 * 0.75
				nextY[out] = y1 * 0.25 + y2 * 0.75
			end
		end
		out = out + 1
		nextX[out] = curX[count]
		nextY[out] = curY[count]
		curX, curY = nextX, nextY
	end
	return curX, curY
end

local function Decimate(xs, ys, minDist)
	local n = #xs
	if n < 3 then
		return xs, ys
	end
	local minSq = (minDist or 3) * (minDist or 3)
	local outX, outY = { xs[1] }, { ys[1] }
	local out = 1
	for i = 2, n - 1 do
		local dx = xs[i] - outX[out]
		local dy = ys[i] - outY[out]
		if (dx * dx + dy * dy) >= minSq then
			out = out + 1
			outX[out], outY[out] = xs[i], ys[i]
		end
	end
	out = out + 1
	outX[out], outY[out] = xs[n], ys[n]
	return outX, outY
end

local function NameKey(name)
	if type(name) ~= "string" then
		return nil
	end
	local s = name:lower():gsub("^%s+", ""):gsub("%s+$", "")
	local comma = s:find(",", 1, true)
	if comma and comma > 1 then
		s = s:sub(1, comma - 1):gsub("%s+$", "")
	end
	return s
end

local function PathNeedsReverse(path, nameA, nameB)
	if not (path and FP and FP.nodes and nameA and nameB) then
		return false
	end
	local from = FP.nodes[path[1]]
	local to = FP.nodes[path[2]]
	if not from then
		return false
	end
	local fromKey = NameKey(from[1])
	local aKey, bKey = NameKey(nameA), NameKey(nameB)
	if fromKey and aKey and fromKey == aKey then
		return false
	end
	if fromKey and bKey and fromKey == bKey then
		return true
	end
	local toKey = to and NameKey(to[1])
	if toKey and aKey and toKey == aKey then
		return true
	end
	return false
end

local function FallbackArc(x0, y0, x1, y1)
	local dx, dy = x1 - x0, y1 - y0
	local len = math_sqrt(dx * dx + dy * dy)
	if len < 2 then
		return { x0, x1 }, { y0, y1 }
	end
	local nx, ny = -dy / len, dx / len
	if ny > 0 then
		nx, ny = -nx, -ny
	end
	local rise = math_min(48, len * 0.12)
	local cx = (x0 + x1) * 0.5 + nx * rise
	local cy = (y0 + y1) * 0.5 + ny * rise
	local steps = math_max(6, math_min(28, math_floor(len / 18)))
	local xs, ys = {}, {}
	for i = 0, steps do
		local t = i / steps
		local omt = 1 - t
		xs[i + 1] = omt * omt * x0 + 2 * omt * t * cx + t * t * x1
		ys[i + 1] = omt * omt * y0 + 2 * omt * t * cy + t * t * y1
	end
	return xs, ys
end

-- Returns canvas-space polyline for one hop. Endpoints snap to node canvas points.
function RC.BuildHopCanvas(nameA, nameB, cx0, cy0, cx1, cy1)
	if not (cx0 and cy0 and cx1 and cy1) then
		return nil, nil
	end
	local cacheKey = (nameA or "") .. "\0" .. (nameB or "") .. "\0"
		.. math_floor(cx0 + 0.5) .. "," .. math_floor(cy0 + 0.5) .. ","
		.. math_floor(cx1 + 0.5) .. "," .. math_floor(cy1 + 0.5)
	local cached = RC._hopCache[cacheKey]
	if cached then
		return cached[1], cached[2]
	end
	local path = FP and FP.FindPath and FP.FindPath(nameA, nameB) or nil
	local pts = path and path[5]
	if type(pts) ~= "table" then
		local fx, fy = FallbackArc(cx0, cy0, cx1, cy1)
		RC._hopCache[cacheKey] = { fx, fy }
		return fx, fy
	end
	if #pts < 4 then
		local fx, fy = FallbackArc(cx0, cy0, cx1, cy1)
		RC._hopCache[cacheKey] = { fx, fy }
		return fx, fy
	end

	local cont = (FP.nodes[path[1]] and FP.nodes[path[1]][2])
		or (FP.ContinentMap and FP.ContinentMap(nameA))
		or 0
	local reverse = PathNeedsReverse(path, nameA, nameB)
	local rawX, rawY = {}, {}
	local count = 0
	local total = #pts
	local minSq = 2.5 * 2.5

	local function pushYard(wx, wy)
		local cx, cy = Tiles.YardsToCanvas(cont, wx, wy)
		if not (cx and cy) then
			return
		end
		if count == 0 then
			count = 1
			rawX[1], rawY[1] = cx, cy
			return
		end
		local dx = cx - rawX[count]
		local dy = cy - rawY[count]
		if (dx * dx + dy * dy) >= minSq then
			count = count + 1
			rawX[count], rawY[count] = cx, cy
		else
			rawX[count], rawY[count] = cx, cy
		end
	end

	if reverse then
		for k = total - 1, 1, -2 do
			pushYard(pts[k], pts[k + 1])
		end
	else
		for k = 1, total - 1, 2 do
			pushYard(pts[k], pts[k + 1])
		end
	end

	if count < 2 then
		local fx, fy = FallbackArc(cx0, cy0, cx1, cy1)
		RC._hopCache[cacheKey] = { fx, fy }
		return fx, fy
	end

	rawX[1], rawY[1] = cx0, cy0
	rawX[count], rawY[count] = cx1, cy1

	if count == 2 then
		local fx, fy = FallbackArc(cx0, cy0, cx1, cy1)
		RC._hopCache[cacheKey] = { fx, fy }
		return fx, fy
	end

	local smX, smY = ChaikinSmooth(rawX, rawY, 2)
	smX, smY = Decimate(smX, smY, 3.0)
	smX[1], smY[1] = cx0, cy0
	smX[#smX], smY[#smY] = cx1, cy1
	RC._hopCache[cacheKey] = { smX, smY }
	return smX, smY
end

function RC.PolylineLength(xs, ys)
	if type(xs) ~= "table" or type(ys) ~= "table" then
		return 0
	end
	local n = #xs
	if n < 2 then
		return 0
	end
	local total = 0
	for i = 1, n - 1 do
		local dx = xs[i + 1] - xs[i]
		local dy = ys[i + 1] - ys[i]
		total = total + math_sqrt(dx * dx + dy * dy)
	end
	return total
end

-- Walk fraction t in [0,1] along polyline; returns x, y, segment index, tangent angle.
function RC.PointAtFraction(xs, ys, t, totalLen)
	local n = xs and #xs or 0
	if n < 1 then
		return nil, nil, nil, 0
	end
	if n == 1 then
		return xs[1], ys[1], 1, 0
	end
	t = math_min(1, math_max(0, t or 0))
	local total = totalLen or RC.PolylineLength(xs, ys)
	if total < 1e-3 then
		local dx = xs[n] - xs[1]
		local dy = ys[n] - ys[1]
		return xs[n], ys[n], n - 1, math_atan2(dy, dx)
	end
	local target = total * t
	local walked = 0
	for i = 1, n - 1 do
		local dx = xs[i + 1] - xs[i]
		local dy = ys[i + 1] - ys[i]
		local seg = math_sqrt(dx * dx + dy * dy)
		if walked + seg >= target or i == n - 1 then
			local u = seg > 1e-6 and ((target - walked) / seg) or 0
			u = math_min(1, math_max(0, u))
			return xs[i] + dx * u, ys[i] + dy * u, i, math_atan2(dy, dx)
		end
		walked = walked + seg
	end
	local dx = xs[n] - xs[n - 1]
	local dy = ys[n] - ys[n - 1]
	return xs[n], ys[n], n - 1, math_atan2(dy, dx)
end

-- Split polyline at fraction t into completed (1..cut) and remaining (cut..n).
function RC.SplitAtFraction(xs, ys, t)
	local n = xs and #xs or 0
	if n < 2 then
		return xs, ys, nil, nil
	end
	t = math_min(1, math_max(0, t or 0))
	if t <= 0 then
		return { xs[1] }, { ys[1] }, xs, ys
	end
	if t >= 1 then
		return xs, ys, { xs[n] }, { ys[n] }
	end
	local mx, my, seg = RC.PointAtFraction(xs, ys, t)
	if not mx then
		return xs, ys, nil, nil
	end
	local doneX, doneY = {}, {}
	for i = 1, seg do
		doneX[i], doneY[i] = xs[i], ys[i]
	end
	doneX[#doneX + 1], doneY[#doneY + 1] = mx, my
	local leftX, leftY = { mx }, { my }
	for i = seg + 1, n do
		leftX[#leftX + 1] = xs[i]
		leftY[#leftY + 1] = ys[i]
	end
	return doneX, doneY, leftX, leftY
end

function RC.Thickness(scale, lit)
	scale = scale or 1
	local base = lit and 2.6 or 1.7
	local boost = 0
	if scale > 0 then
		boost = math_log(math_max(1, scale)) * (lit and 0.55 or 0.40)
	end
	local lo, hi = lit and 2.4 or 1.5, lit and 4.2 or 3.0
	return math_min(hi, math_max(lo, base + boost))
end
