-- Draws the rigeda application icon (a part with its pins) and writes it to src/rigeda/images: appicon<N>.png for
-- N = 16, 24, 32, 48, 64, 128, 256 and appicon.ico (16, 24, 32, 48 and 256, each a PNG inside the .ico).
-- Run from the rigeda folder with wxLua: lua tools/appicon.lua
-- The drawing is on a 64 unit grid: a white tile with rounded corners and a light border, a part body (cream fill,
-- red outline) and three blue pins. It is drawn at 1024 pixels and scaled down to each size.
require("wx")

local OUT = arg and arg[1] or "src/rigeda/images"
local BIG = 1024
local K = BIG/64		-- pixels per unit

local function colour(hex)
	return wx.wxColour(tonumber(hex:sub(2,3),16),tonumber(hex:sub(4,5),16),tonumber(hex:sub(6,7),16))
end

local function pen(hex,width)
	local p = wx.wxPen(colour(hex),math.floor(width*K+0.5),wx.wxPENSTYLE_SOLID)
	p:SetCap(wx.wxCAP_ROUND)
	p:SetJoin(wx.wxJOIN_ROUND)
	return p
end

local function draw()
	local img = wx.wxImage(BIG,BIG)
	img:InitAlpha()
	for y = 0,BIG-1 do
		for x = 0,BIG-1 do
			img:SetAlpha(x,y,0)
		end
	end
	local gc = wx.wxGraphicsContext.Create(img)
	gc:SetAntialiasMode(wx.wxANTIALIAS_DEFAULT)
	-- the tile and its border
	gc:SetPen(wx.wxTRANSPARENT_PEN)
	gc:SetBrush(wx.wxBrush(colour("#FFFFFF"),wx.wxBRUSHSTYLE_SOLID))
	gc:DrawRoundedRectangle(2*K,2*K,60*K,60*K,14*K)
	gc:SetPen(pen("#D8D2C4",3))
	gc:SetBrush(wx.wxTRANSPARENT_BRUSH)
	gc:DrawRoundedRectangle(3.5*K,3.5*K,57*K,57*K,12.5*K)
	-- the pins
	gc:SetPen(pen("#1F6FB2",5))
	gc:StrokeLine(7*K,23*K,20*K,23*K)
	gc:StrokeLine(7*K,41*K,20*K,41*K)
	gc:StrokeLine(44*K,32*K,57*K,32*K)
	-- the body
	gc:SetPen(pen("#B23A2E",5))
	gc:SetBrush(wx.wxBrush(colour("#FFF3C9"),wx.wxBRUSHSTYLE_SOLID))
	gc:DrawRoundedRectangle(20*K,14*K,24*K,36*K,3*K)
	gc:delete()
	return img
end

local function readAll(file)
	local f = assert(io.open(file,"rb"))
	local s = f:read("a")
	f:close()
	return s
end

-- An .ico of PNG images: the header, one directory entry per image, then the PNGs
local function writeIco(file,entries)
	local le16 = function(n) return string.char(n % 256,(n // 256) % 256) end
	local le32 = function(n) return le16(n % 65536)..le16(n // 65536) end
	local parts = {le16(0)..le16(1)..le16(#entries)}
	local offset = 6 + 16*#entries
	for _,e in ipairs(entries) do
		local dim = e.size >= 256 and 0 or e.size
		parts[#parts + 1] = string.char(dim,dim,0,0)..le16(1)..le16(32)..le32(#e.data)..le32(offset)
		offset = offset + #e.data
	end
	for _,e in ipairs(entries) do
		parts[#parts + 1] = e.data
	end
	local f = assert(io.open(file,"wb"))
	f:write(table.concat(parts))
	f:close()
end

local big = draw()
local icoSizes = {[16] = true,[24] = true,[32] = true,[48] = true,[256] = true}
local entries = {}
for _,n in ipairs{16,24,32,48,64,128,256} do
	local img = big:Scale(n,n,wx.wxIMAGE_QUALITY_HIGH)
	local file = OUT.."/appicon"..n..".png"
	assert(img:SaveFile(file,wx.wxBITMAP_TYPE_PNG),"cannot write "..file)
	print("wrote "..file)
	if icoSizes[n] then
		entries[#entries + 1] = {size = n,data = readAll(file)}
	end
end
writeIco(OUT.."/appicon.ico",entries)
print("wrote "..OUT.."/appicon.ico")
