--!strict
-- place_runner.luau
-- Orchestrates: plugin file write → Studio launch → message loop → cleanup.
-- Replaces place_runner.rs.

local fs = require("@lune/fs")
local process = require("@lune/process")
local stdio = require("@lune/stdio")

local messageReceiver = require("./message_receiver")
local robloxInstall = require("./roblox_install")
local plugin = require("./plugin")

export type PlaceRunnerOptions = {
	port: number,
	placePath: string,
	serverId: string,
	luaScript: string,
}

type OutputLevel = messageReceiver.OutputLevel

local function colorize(level: OutputLevel, body: string): string
	if level == "Print" then
		return body
	elseif level == "Info" then
		return stdio.color("cyan") .. body .. stdio.color("reset")
	elseif level == "Warning" then
		return stdio.color("yellow") .. body .. stdio.color("reset")
	elseif level == "Error" then
		return stdio.color("red") .. body .. stdio.color("reset")
	end
	return body
end

--- Copies a place file into a temp location to avoid Studio .lock file issues.
local function copyToTemp(sourcePath: string): string
	-- Derive extension
	local ext = sourcePath:match("%.([^%.]+)$") or "rbxl"

	-- Resolve the actual temp directory from the environment rather than using
	-- the literal env var string as part of the path.
	local tempDir
	if process.os == "windows" then
		tempDir = process.env["TEMP"] or process.env["TMP"] or "C:\\Temp"
	else
		tempDir = process.env["TMPDIR"] or "/tmp"
	end

	local sep = if process.os == "windows" then "\\" else "/"
	local tempPath = tempDir .. sep .. "run-in-roblox-place." .. ext
	fs.copy(sourcePath, tempPath)
	return tempPath
end

--- Runs the place in Roblox Studio, streams output, and returns an exit code.
--- Returns 0 for clean run, 1 if any Error-level messages were received.
local function run(options: PlaceRunnerOptions): number
	local studio = robloxInstall.locate()

	-- Write plugin file
	local pluginFileName = string.format("run_in_roblox-%d.rbxmx", options.port)
	local pluginFilePath = studio.pluginsPath .. (process.os == "windows" and "\\" or "/") .. pluginFileName

	local pluginXml = plugin.buildPluginXml({
		port = options.port,
		serverId = options.serverId,
		luaScript = options.luaScript,
	})

	fs.writeFile(pluginFilePath, pluginXml)

	-- Start the message receiver (HTTP server)
	local receiver = messageReceiver.start({
		port = options.port,
		serverId = options.serverId,
	})

	-- Copy place to temp path
	local tempPlacePath = copyToTemp(options.placePath)

	-- Spawn Roblox Studio
	local studioProc = process.create(studio.applicationPath, { tempPlacePath })

	-- Ensure Studio is killed and temp files cleaned up no matter what
	local function cleanup()
		pcall(studioProc.kill, studioProc)
		pcall(receiver.stop, receiver)
		pcall(fs.removeFile, pluginFilePath)
		pcall(fs.removeFile, tempPlacePath)
		pcall(fs.removeFile, tempPlacePath .. ".lock")
	end

	-- Wait for the Start message (timeout 60s)
	local firstMessage = receiver:recvTimeout(60)

	if firstMessage == nil then
		cleanup()
		error("Timeout reached while waiting for Roblox Studio to come online")
	end

	if firstMessage.kind ~= "Start" then
		cleanup()
		error("Invalid first message received from Roblox Studio plugin: " .. firstMessage.kind)
	end

	-- Message loop
	local exitCode = 0

	while true do
		local msg = receiver:recv()

		if msg.kind == "Stop" then
			break
		elseif msg.kind == "Messages" then
			for _, robloxMsg in msg.messages do
				if robloxMsg.type == "Output" then
					print(colorize(robloxMsg.level, robloxMsg.body))
					if robloxMsg.level == "Error" then
						exitCode = 1
					end
				end
			end
		end
		-- "Start" mid-loop is ignored, matching the Rust behaviour
	end

	cleanup()

	return exitCode
end

return {
	run = run,
}
