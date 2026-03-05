--!strict

local fs = require("@lune/fs")
local process = require("@lune/process")
local stdio = require("@lune/stdio")

local placeRunner = require("./place_runner")

-- Parse args: --place <path> --script <path>
local args = process.args
local placePath: string? = nil
local scriptPath: string? = nil

local i = 1
while i <= #args do
	if args[i] == "--place" or args[i] == "-p" then
		i += 1
		placePath = args[i]
	elseif args[i] == "--script" or args[i] == "-s" then
		i += 1
		scriptPath = args[i]
	end
	i += 1
end

if scriptPath == nil then
	stdio.ewrite("Usage: run-in-roblox --script <path> [--place <path>]\n")
	process.exit(1)
end

if placePath == nil then
	stdio.ewrite("Error: --place is required\n")
	process.exit(1)
end

-- Read the script
local scriptContents = fs.readFile(scriptPath :: string)

-- Generate a unique server ID
local function randomHex(bytes: number): string
	local result = ""
	for _ = 1, bytes do
		result ..= string.format("%02x", math.random(0, 255))
	end
	return result
end

math.randomseed(os.clock() * 1e9)
local serverId = "run-in-roblox-" .. randomHex(16)

local exitCode = placeRunner.run({
	port = 50312,
	placePath = placePath :: string,
	serverId = serverId,
	luaScript = scriptContents,
})

process.exit(exitCode)
