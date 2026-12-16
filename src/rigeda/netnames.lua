-- Net names: plain names, buses and lists (doc/Plan.md 19).
--
--   D           one signal
--   D[7:0]      the signals D7 D6 ... D0 (D[0:7] the same in the other order)
--   D[3]        the signal D3: D[3] and D3 are the same signal
--   {A, B[1:0], {C, D}}   a list: its items in order (names, ranges or lists), separated by commas
--
-- A range needs a base (the text before "["), and its bounds are whole numbers >= 0. Spaces around names, bounds and
-- items are ignored. Signals are written base and number (D7), so every name gives plain signal names.
--
-- Functions:
--   expand(name)        the array of the signals, or nil,msg when the name is malformed
--   signals(name)       the same, but a malformed name is one signal: the name as written (trimmed)
--   width(name)         the number of signals (1 for a malformed name)
--   isBus(name)         true when the name has more than one signal
--   signal(name)        the signal of a name of width 1 (D[3] -> D3), else nil
--   contains(bus,name)  true when every signal of name is one of bus's signals
--   isRange(name)       true when the name is written as a bus or a list (it has [ or {)

local type = type
local ipairs = ipairs
local package = package
local tonumber = tonumber
local tostring = tostring
local math = math

local M = {}
package.loaded[...] = M
_ENV = M

MAXWIDTH = 65536	-- more signals than this is a malformed name

local function trim(s)
	return (s:gsub("^%s+",""):gsub("%s+$",""))
end

-- Expand one item (no list at its top level) into out. Returns true or nil,msg
local function expandItem(s,out)
	s = trim(s)
	if s == "" then
		return nil,"an empty name"
	end
	if s:sub(1,1) == "{" then
		if s:sub(-1) ~= "}" then
			return nil,"text after the list's }: "..s
		end
		local inner = s:sub(2,-2)
		-- split at the commas outside nested braces and brackets
		local depth,start = 0,1
		for i = 1,#inner do
			local ch = inner:sub(i,i)
			if ch == "{" or ch == "[" then
				depth = depth + 1
			elseif ch == "}" or ch == "]" then
				depth = depth - 1
				if depth < 0 then
					return nil,"unbalanced "..ch.." in "..s
				end
			elseif ch == "," and depth == 0 then
				local ok,msg = expandItem(inner:sub(start,i-1),out)
				if not ok then return nil,msg end
				start = i + 1
			end
		end
		if depth ~= 0 then
			return nil,"unbalanced brackets in "..s
		end
		return expandItem(inner:sub(start),out)
	end
	if s:find("[{}]") then
		return nil,"a { or } inside a name: "..s
	end
	local open = s:find("[",1,true)
	if not open then
		if s:find("]",1,true) then
			return nil,"a ] without [: "..s
		end
		if s:find(",",1,true) then
			return nil,"a comma outside a list {...}: "..s
		end
		out[#out + 1] = s
		return true
	end
	local base,inside,rest = s:match("^(.-)%[([^%[%]]*)%](.*)$")
	if not base or trim(rest) ~= "" then
		return nil,"a range must end the name: "..s
	end
	base = trim(base)
	if base == "" then
		return nil,"a range without a name: "..s
	end
	if base:find("[%[%],]") then
		return nil,"brackets or commas in the name of a range: "..s
	end
	local a,b = inside:match("^%s*(%d+)%s*:%s*(%d+)%s*$")
	if not a then
		a = inside:match("^%s*(%d+)%s*$")
		b = a
	end
	if not a then
		return nil,"the range must be [n:m] or [n] with whole numbers: "..s
	end
	a,b = tonumber(a),tonumber(b)
	local step = a <= b and 1 or -1
	if #out + math.abs(b - a) + 1 > MAXWIDTH then
		return nil,"more than "..MAXWIDTH.." signals: "..s
	end
	for i = a,b,step do
		out[#out + 1] = base..tostring(math.tointeger(i) or i)
	end
	return true
end

-- The array of the signals of name, or nil,msg
function expand(name)
	if type(name) ~= "string" then
		return nil,"a name must be a string"
	end
	local out = {}
	local ok,msg = expandItem(name,out)
	if not ok then
		return nil,msg
	end
	return out
end

-- The signals of name; a malformed name is one signal, as written
function signals(name)
	return expand(name) or {trim(name)}
end

function width(name)
	return #signals(name)
end

function isBus(name)
	return width(name) > 1
end

-- The signal of a name of width 1, else nil
function signal(name)
	local s = expand(name)
	if s and #s == 1 then
		return s[1]
	end
end

-- true when every signal of name is a signal of bus
function contains(bus,name)
	local set = {}
	for _,s in ipairs(signals(bus)) do
		set[s] = true
	end
	for _,s in ipairs(signals(name)) do
		if not set[s] then
			return false
		end
	end
	return true
end

function isRange(name)
	return type(name) == "string" and name:find("[%[{]") ~= nil
end
