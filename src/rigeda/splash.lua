-- The splash screen shown while rigeda starts: a dark sheet with a grid and a circuit, the application icon, the name,
-- what rigeda is, its version and a status line (what is being done). wx only; main.lua shows it unless the
-- configuration has splash = false.
--   splash.show(version)    shows it (centered, above other windows, no border, not in the task bar)
--   splash.status(text)     the status line (drawn at once)
--   splash.close([minMs])   closes it once it has been shown for minMs milliseconds (default 0: now); a click on it
--                           closes it too
--   splash.render(file[, version, status])   writes the picture to a PNG file (for checking it)
--   splash.shown()          true while it is on the screen
local wx = wx
local math = math
local package = package

local M = {}

local W,H = 560,340
local TAGLINE = "Cross-platform, fully customizable schematic editor"
local frame,watch,timer
local version,statusText = "",""

local function colour(hex)
	return wx.wxColour(tonumber(hex:sub(2,3),16),tonumber(hex:sub(4,5),16),tonumber(hex:sub(6,7),16))
end

local function font(points,bold)
	return wx.wxFont(points,wx.wxFONTFAMILY_SWISS,wx.wxFONTSTYLE_NORMAL,
		bold and wx.wxFONTWEIGHT_BOLD or wx.wxFONTWEIGHT_NORMAL,false,"Segoe UI")
end

-- The application icon at size pixels (images/appicon128.png scaled down)
local iconCache = {}
local function icon(size)
	if not iconCache[size] then
		local file = package.searchpath("rigeda.splash",package.path)
		local dir = file and file:match("^(.*)[/\\][^/\\]*$") or "."
		local img = wx.wxImage(dir.."/images/appicon128.png",wx.wxBITMAP_TYPE_PNG)
		if img:IsOk() then
			iconCache[size] = wx.wxBitmap(img:Scale(size,size,wx.wxIMAGE_QUALITY_HIGH))
		end
	end
	return iconCache[size]
end

local function pen(hex,width)
	local p = wx.wxPen(colour(hex),width,wx.wxPENSTYLE_SOLID)
	p:SetCap(wx.wxCAP_ROUND)
	p:SetJoin(wx.wxJOIN_ROUND)
	return p
end

-- Draw the sheet (everything but the status line) on a DC
local function drawSheet(dc)
	local gc = wx.wxGraphicsContext.Create(dc)
	gc:SetAntialiasMode(wx.wxANTIALIAS_DEFAULT)
	-- the sheet and its grid
	gc:SetPen(wx.wxTRANSPARENT_PEN)
	gc:SetBrush(wx.wxBrush(colour("#12263A"),wx.wxBRUSHSTYLE_SOLID))
	gc:DrawRectangle(0,0,W,H)
	gc:SetPen(wx.wxPen(colour("#1A334C"),1,wx.wxPENSTYLE_SOLID))
	for x = 0,W,20 do gc:StrokeLine(x+0.5,0,x+0.5,H) end
	for y = 0,H,20 do gc:StrokeLine(0,y+0.5,W,y+0.5) end
	-- the circuit: a resistor, a capacitor beside a wire, a ground, two junctions
	gc:SetPen(pen("#7FE3D0",3))
	local path = gc:CreatePath()
	local function poly(pts)
		path:MoveToPoint(pts[1],pts[2])
		for k = 3,#pts,2 do path:AddLineToPoint(pts[k],pts[k+1]) end
	end
	poly{0,240,140,240,150,222,166,258,182,222,198,258,214,222,224,240,300,240,300,200,330,200}
	poly{330,186,330,214}
	poly{342,186,342,214}
	poly{342,200,380,200,380,240,560,240}
	poly{300,240,300,290}
	poly{286,290,314,290}
	poly{292,298,308,298}
	poly{298,306,302,306}
	gc:StrokePath(path)
	gc:SetPen(wx.wxTRANSPARENT_PEN)
	gc:SetBrush(wx.wxBrush(colour("#F2B134"),wx.wxBRUSHSTYLE_SOLID))
	gc:DrawEllipse(294,234,12,12)
	gc:DrawEllipse(374,234,12,12)
	-- the name, what it is and the version, beside the icon
	local nameFont,tagFont,verFont = font(36,true),font(11),font(10)
	gc:SetFont(nameFont,colour("#FFFFFF"))
	local _,nameH = gc:GetTextExtent("rigeda")
	gc:SetFont(tagFont,colour("#B9CDE0"))
	local _,tagH = gc:GetTextExtent(TAGLINE)
	gc:SetFont(verFont,colour("#B9CDE0"))
	local _,verH = gc:GetTextExtent(version)
	local top,left = 40,132
	local blockH = nameH + 2 + tagH + 4 + verH
	local bmp = icon(72)
	if bmp then
		gc:DrawBitmap(bmp,40,top + math.floor((blockH-72)/2),72,72)
	end
	gc:SetFont(nameFont,colour("#FFFFFF"))
	gc:DrawText("rigeda",left,top)
	gc:SetFont(tagFont,colour("#B9CDE0"))
	gc:DrawText(TAGLINE,left,top + nameH + 2)
	gc:SetFont(verFont,colour("#B9CDE0"))
	gc:DrawText(version ~= "" and ("Version "..version) or "",left,top + nameH + 2 + tagH + 4)
	gc:delete()
end

-- The splash is composed off the screen and copied to it in one go, so it does not flicker when the status changes:
-- the sheet is drawn once into a bitmap (for its version), the status line over a copy of it
local sheet,sheetVersion,buffer
local function compose()
	if not sheet or sheetVersion ~= version then
		sheet,sheetVersion = wx.wxBitmap(W,H,24),version
		local sdc = wx.wxMemoryDC()
		sdc:SelectObject(sheet)
		drawSheet(sdc)
		sdc:SelectObject(wx.wxNullBitmap)
		sdc:delete()
	end
	buffer = buffer or wx.wxBitmap(W,H,24)
	local mdc = wx.wxMemoryDC()
	mdc:SelectObject(buffer)
	mdc:DrawBitmap(sheet,0,0,false)
	if statusText ~= "" then
		local gc = wx.wxGraphicsContext.Create(mdc)
		gc:SetFont(font(9),colour("#B9CDE0"))
		local w,h = gc:GetTextExtent(statusText)
		gc:DrawText(statusText,W - 40 - w,H - 24 - h)
		gc:delete()
	end
	return mdc		-- the caller copies it and deletes it
end

-- Copy the composed splash to a DC (the window's)
local function blit(dc)
	local mdc = compose()
	dc:Blit(0,0,W,H,mdc,0,0)
	mdc:SelectObject(wx.wxNullBitmap)
	mdc:delete()
end

local function destroy()
	if timer then
		timer:Stop()
		timer = nil
	end
	if frame then
		local f = frame
		frame = nil
		f:Destroy()
	end
end

function M.show(ver)
	version = ver or ""
	if frame then return frame end
	frame = wx.wxFrame(wx.NULL,wx.wxID_ANY,"rigeda",wx.wxDefaultPosition,wx.wxSize(W,H),
		wx.wxBORDER_NONE + wx.wxSTAY_ON_TOP + wx.wxFRAME_NO_TASKBAR)
	frame:SetBackgroundStyle(wx.wxBG_STYLE_PAINT)
	frame:Connect(wx.wxEVT_PAINT,function()
		local dc = wx.wxPaintDC(frame)
		blit(dc)
		dc:delete()
	end)
	frame:Connect(wx.wxEVT_ERASE_BACKGROUND,function() end)	-- the paint covers it all
	frame:Connect(wx.wxEVT_LEFT_DOWN,function() destroy() end)
	frame:Centre()
	frame:Show(true)
	frame:Update()
	watch = wx.wxStopWatch()
	return frame
end

function M.status(text)
	statusText = text or ""
	if frame then
		-- straight to the window, no erase and no paint event
		local dc = wx.wxClientDC(frame)
		blit(dc)
		dc:delete()
	end
end

function M.close(minMs)
	if not frame then return end
	local left = (minMs or 0) - (watch and watch:Time() or 0)
	if left <= 0 then
		return destroy()
	end
	timer = wx.wxTimer(frame)
	frame:Connect(wx.wxEVT_TIMER,function() destroy() end)
	timer:StartOnce(left)
end

-- true while it is on the screen
function M.shown()
	return frame ~= nil
end

function M.render(file,ver,status)
	version = ver or version
	statusText = status or statusText
	local mdc = compose()
	mdc:SelectObject(wx.wxNullBitmap)
	mdc:delete()
	return buffer:SaveFile(file,wx.wxBITMAP_TYPE_PNG)
end

return M
