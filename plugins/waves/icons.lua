-- The waveform viewer's own 16 pixel icons, as pictures in text (one letter a pixel: . is transparent; the colours
-- below), or drawn from circles (the Lua logo). The other buttons take rigeda's (wxgui.image). Icons.get(name): a
-- wxBitmap, or nil for a name not here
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

-- Icons drawn from circles: {colour = {r,g,b}, x =, y =, r =} in a 16 x 16 square, the later ones over the earlier;
-- a colour false cuts a hole. Each pixel is sampled 4 x 4 times: smooth edges
local CIRCLES = {
	-- the Lua logo: the planet, its crater, and the moon
	lua = {
		{colour = {0,0,128},x = 7.2,y = 8.8,r = 6.8},
		{colour = false,x = 9.7,y = 6.3,r = 1.9},
		{colour = {0,0,128},x = 14,y = 2,r = 1.9},
	},
}
Icons.CIRCLES = CIRCLES

-- the colour and coverage (0 to 1) of a pixel of a circle icon
local function circlePixel(list,px,py)
	local r,g,b,n = 0,0,0,0
	for sy = 0,3 do
		for sx = 0,3 do
			local x,y = px + (sx + 0.5)/4,py + (sy + 0.5)/4
			local c
			for _,cl in ipairs(list) do
				if (x - cl.x)^2 + (y - cl.y)^2 <= cl.r*cl.r then c = cl.colour end
			end
			if c then
				r,g,b,n = r + c[1],g + c[2],b + c[3],n + 1
			end
		end
	end
	if n == 0 then return 255,255,255,0 end
	return math.floor(r/n + 0.5),math.floor(g/n + 0.5),math.floor(b/n + 0.5),n/16
end

local cache = {}

function Icons.get(name)
	local pic,circles = PICTURES[name],CIRCLES[name]
	if not (pic or circles) or not wx then return nil end
	if cache[name] then return cache[name] end
	local img = wx.wxImage(16,16)
	img:InitAlpha()
	for y = 1,circles and 16 or 0 do
		for x = 1,16 do
			local r,g,b,a = circlePixel(circles,x - 1,y - 1)
			img:SetRGB(x - 1,y - 1,r,g,b)
			img:SetAlpha(x - 1,y - 1,math.floor(a*255 + 0.5))
		end
	end
	for y = 1,pic and 16 or 0 do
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
