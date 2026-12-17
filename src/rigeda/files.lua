-- Path and file helpers. Paths are kept with forward slashes; Windows accepts them everywhere.

local lfs = require("lfs")

local ipairs = ipairs
local tostring = tostring
local table = table
local io = io
local os = os
local package = package

local M = {}
package.loaded[...] = M
_ENV = M

local WINDOWS = package.config:sub(1,1) == "\\"

-- Normalize a path: forward slashes, no "." parts, ".." resolved where it can be, no trailing slash
function norm(p)
	p = p:gsub("\\","/")
	local prefix = ""
	if p:match("^%a:/") then
		prefix,p = p:sub(1,3),p:sub(4)
	elseif p:match("^%a:$") then
		return p.."/"
	elseif p:sub(1,1) == "/" then
		prefix,p = "/",p:sub(2)
	end
	local parts = {}
	for part in p:gmatch("[^/]+") do
		if part == ".." and #parts > 0 and parts[#parts] ~= ".." then
			parts[#parts] = nil
		elseif part ~= "." and not (part == ".." and prefix ~= "") then
			parts[#parts + 1] = part
		end
	end
	local out = prefix..table.concat(parts,"/")
	if out == "" then
		return "."
	end
	return out
end

-- true for an absolute path (a drive letter or a leading slash)
function isAbs(p)
	return p:match("^%a:[/\\]") ~= nil or p:match("^[/\\]") ~= nil
end

-- Join path parts
function join(...)
	local t = {...}
	local out = t[1]
	for i = 2,#t do
		if isAbs(t[i]) then
			out = t[i]
		else
			out = out.."/"..t[i]
		end
	end
	return norm(out)
end

-- The current folder
function cwd()
	return norm(lfs.currentdir())
end

-- The absolute form of p; a relative p is taken relative to base (the current directory by default)
function abs(p,base)
	if isAbs(p) then
		return norm(p)
	end
	return join(base or cwd(),p)
end

local function same(a,b)
	if WINDOWS then
		return a:lower() == b:lower()
	end
	return a == b
end

-- The path of p relative to the folder base (both absolute). nil when there is none (another drive)
function rel(p,base)
	p,base = norm(p),norm(base)
	local pp,bp = {},{}
	local function split(s,t)
		local drive = s:match("^(%a:)/") or s:match("^(/)")
		t.root = drive
		for part in s:gmatch("[^/]+") do
			t[#t + 1] = part
		end
		if drive and drive ~= "/" then
			table.remove(t,1)
		end
	end
	split(p,pp)
	split(base,bp)
	if not pp.root or not bp.root or not same(pp.root,bp.root) then
		return nil
	end
	local i = 1
	while i <= #pp and i <= #bp and same(pp[i],bp[i]) do
		i = i + 1
	end
	local out = {}
	for _ = i,#bp do
		out[#out + 1] = ".."
	end
	for j = i,#pp do
		out[#out + 1] = pp[j]
	end
	if #out == 0 then
		return "."
	end
	return table.concat(out,"/")
end

-- true when there is a file or folder at p
function exists(p)
	return lfs.attributes(p,"mode") ~= nil
end

-- true when p is a folder
function isDir(p)
	return lfs.attributes(p,"mode") == "directory"
end

-- true when p is a file
function isFile(p)
	return lfs.attributes(p,"mode") == "file"
end

-- The modification time of a file (os.time seconds), or nil
function mtime(p)
	return lfs.attributes(p,"modification")
end

-- The name of the last part of the path
function name(p)
	return norm(p):match("([^/]+)$") or p
end

-- The folder part of the path
function dir(p)
	p = norm(p)
	return p:match("^(.*)/[^/]*$") or "."
end

-- The extension of a file name, without the dot ("" when none)
function ext(p)
	return name(p):match("%.([^%.]+)$") or ""
end

-- Make a folder and its parents. Returns true or nil,msg
function mkdirs(p)
	p = norm(p)
	if isDir(p) then
		return true
	end
	local parent = dir(p)
	if parent ~= p and parent ~= "." and not isDir(parent) then
		local ok,msg = mkdirs(parent)
		if not ok then
			return nil,msg
		end
	end
	local ok,msg = lfs.mkdir(p)
	if not ok and not isDir(p) then
		return nil,"Cannot make the folder "..p..": "..(msg or "")
	end
	return true
end

-- The entries of a folder, sorted. kind: "file", "directory" or nil for both
function list(p,kind)
	local out = {}
	if not isDir(p) then
		return out
	end
	for e in lfs.dir(p) do
		if e ~= "." and e ~= ".." and (not kind or lfs.attributes(p.."/"..e,"mode") == kind) then
			out[#out + 1] = e
		end
	end
	table.sort(out)
	return out
end

-- The files under a folder, with their paths relative to it, sorted
function tree(p)
	local out = {}
	local function walk(sub)
		local full = sub == "" and p or p.."/"..sub
		for _,e in ipairs(list(full)) do
			local r = sub == "" and e or sub.."/"..e
			if isDir(p.."/"..r) then
				walk(r)
			else
				out[#out + 1] = r
			end
		end
	end
	walk("")
	return out
end

-- The contents of a file (binary), or nil,msg
function readFile(p)
	local f,msg = io.open(p,"rb")
	if not f then
		return nil,msg
	end
	local s = f:read("a")
	f:close()
	return s
end

-- Write the string s to the file p (replacing it). Returns true or nil,msg
function writeFile(p,s)
	local f,msg = io.open(p,"wb")
	if not f then
		return nil,msg
	end
	f:write(s)
	f:close()
	return true
end

-- Copy the file src to dst, making dst's folder. Returns true or nil,msg
function copyFile(src,dst)
	local s,msg = readFile(src)
	if not s then
		return nil,"Cannot read "..src..": "..tostring(msg)
	end
	local ok
	ok,msg = mkdirs(dir(dst))
	if not ok then
		return nil,msg
	end
	ok,msg = writeFile(dst,s)
	if not ok then
		return nil,"Cannot write "..dst..": "..tostring(msg)
	end
	return true
end

-- Copy every file under the folder src into dst (binary files too). Returns true or nil,msg
function copyTree(src,dst)
	local ok,msg = mkdirs(dst)
	if not ok then
		return nil,msg
	end
	for _,r in ipairs(tree(src)) do
		ok,msg = copyFile(src.."/"..r,dst.."/"..r)
		if not ok then
			return nil,msg
		end
	end
	return true
end

-- Delete a folder and everything in it
function removeTree(p)
	if not exists(p) then
		return true
	end
	if isDir(p) then
		for _,e in ipairs(list(p)) do
			local ok,msg = removeTree(p.."/"..e)
			if not ok then
				return nil,msg
			end
		end
		return lfs.rmdir(p)
	end
	return os.remove(p)
end

return M
