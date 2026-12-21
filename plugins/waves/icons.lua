-- The waveform viewer's own 16 pixel icons, as pictures in text (one letter a pixel: . is transparent; the colours
-- below). The other buttons take rigeda's (wxgui.image). Icons.get(name): a wxBitmap, or nil for a name not here
local Icons = {}

local COLOURS = {
	k = {70,70,70},		-- outline
	b = {31,111,178},	-- a trace
	g = {31,138,76},	-- add
	r = {190,50,40},	-- take away
	o = {214,120,20},	-- cursor
	y = {250,226,140},	-- ruler
}

local PICTURES = {
	strip_add = {
		"................",
		".kkkkkkkkkkkkkk.",
		".k............k.",
		".k.bb......bb.k.",
		".kb..b....b..bk.",
		".k....b..b....k.",
		".k.....bb.....k.",
		".kkkkkkkkkkkkkk.",
		"................",
		".kkkkkkkkkkkkkk.",
		".k.....gg.....k.",
		".k.....gg.....k.",
		".k..gggggggg..k.",
		".k..gggggggg..k.",
		".k.....gg.....k.",
		".kkkkkkggkkkkkk.",
	},
	strip_remove = {
		"................",
		".kkkkkkkkkkkkkk.",
		".k............k.",
		".k.bb......bb.k.",
		".kb..b....b..bk.",
		".k....b..b....k.",
		".k.....bb.....k.",
		".kkkkkkkkkkkkkk.",
		"................",
		".kkkkkkkkkkkkkk.",
		".k............k.",
		".k............k.",
		".k..rrrrrrrr..k.",
		".k..rrrrrrrr..k.",
		".k............k.",
		".kkkkkkkkkkkkkk.",
	},
	axes = {
		"................",
		"..k.............",
		".kkk............",
		"k.k.k...........",
		"..k.............",
		"..k.......b.....",
		"..k......b.b....",
		"..k.....b...b...",
		"..k....b.....b..",
		"..k...b.......b.",
		"..k..b..........",
		"..k.b...........",
		"..kb..........k.",
		"..kkkkkkkkkkkkkk",
		"..............k.",
		"................",
	},
	measure = {
		"................",
		"................",
		"................",
		"................",
		"kkkkkkkkkkkkkkkk",
		"kykykykykykykyyk",
		"kykykykykykykyyk",
		"kyyykyyykyyykyyk",
		"kyyyyyyyyyyyyyyk",
		"kkkkkkkkkkkkkkkk",
		"................",
		"..b..........b..",
		".bb..........bb.",
		"bbbbbbbbbbbbbbbb",
		".bb..........bb.",
		"..b..........b..",
	},
	cursor_clear = {
		"......oo........",
		"......oo........",
		"......oo........",
		"......oo........",
		"......oo........",
		"......oo........",
		"......oo........",
		"......oo........",
		"......oo.r....r.",
		"......oo..r..r..",
		"......oo...rr...",
		"......oo...rr...",
		"......oo..r..r..",
		"......oo.r....r.",
		"......oo........",
		"......oo........",
	},
}
Icons.PICTURES = PICTURES

local cache = {}

function Icons.get(name)
	local pic = PICTURES[name]
	if not pic or not wx then return nil end
	if cache[name] then return cache[name] end
	local img = wx.wxImage(16,16)
	img:InitAlpha()
	for y = 1,16 do
		local row = pic[y]
		for x = 1,16 do
			local c = COLOURS[row:sub(x,x)]
			if c then
				img:SetRGB(x - 1,y - 1,c[1],c[2],c[3])
				img:SetAlpha(x - 1,y - 1,255)
			else
				img:SetRGB(x - 1,y - 1,255,255,255)
				img:SetAlpha(x - 1,y - 1,0)
			end
		end
	end
	local bmp = wx.wxBitmap(img)
	img:delete()
	cache[name] = bmp
	return bmp
end

return Icons
