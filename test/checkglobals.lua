-- Check the modules for globals used after "_ENV = M" that the module neither localized nor defined.
-- Such a name is nil at run time. Usage (from test/): lua checkglobals.lua [luac path]
-- Default: the luac next to the lua running this script
local luac = arg[1] or ((arg[-1] or "lua"):gsub("lua([^/\\]*)$","luac%1"))
local lfs = require("lfs")

local function filesIn(dir,out)
	for e in lfs.dir(dir) do
		if e ~= "." and e ~= ".." then
			local p = dir.."/"..e
			if lfs.attributes(p,"mode") == "directory" then
				filesIn(p,out)
			elseif e:match("%.lua$") then
				out[#out + 1] = p
			end
		end
	end
	return out
end

local list = filesIn("../src",{})
filesIn("../plugins",list)
local problems = 0
for _,file in ipairs(list) do
	local src = io.open(file):read("a")
	local envLine
	local n = 0
	for line in (src.."\n"):gmatch("(.-)\r?\n") do
		n = n + 1
		if line:match("^_ENV%s*=%s*M") then
			envLine = n
			break
		end
	end
	if envLine then
		local cmd = '"'..luac..'" -p -l -l "'..file..'" 2>&1'
		if package.config:sub(1,1) == "\\" then cmd = '"'..cmd..'"' end
		local p = io.popen(cmd)
		local listing = p:read("a")
		p:close()
		if not listing:find("main <",1,true) then
			print("Cannot list "..file.." with "..luac..": give the path of luac as the argument")
			os.exit(2)
		end
		local defined,used = {},{}
		for line,op,name in listing:gmatch("%[(%d+)%]%s+(%u+)%s[^\n]-_ENV \"([^\"]+)\"") do
			line = tonumber(line)
			if line > envLine then
				if op == "SETTABUP" then
					defined[name] = true
				elseif op == "GETTABUP" then
					used[name] = used[name] or line
				end
			end
		end
		for name,line in pairs(used) do
			if not defined[name] then
				print(file..":"..line..": global "..name.." is nil after _ENV = M")
				problems = problems + 1
			end
		end
	end
end
print(problems.." problem(s)")
os.exit(problems == 0 and 0 or 1)
