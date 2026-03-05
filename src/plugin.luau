--!strict
-- Generates the .rbxmx plugin file that gets injected into Roblox Studio.
-- Replaces plugin.rs + rbx_dom_weak/rbx_xml with plain XML templating.

local PLUGIN_TEMPLATE = [[
-- run-in-roblox plugin
-- Injected into Roblox Studio at plugin level security.
-- Communicates with the local HTTP server started by the Lune process.

local PORT = {{PORT}}
local SERVER_ID = "{{SERVER_ID}}"
local BASE_URL = "http://localhost:" .. PORT

local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")

-- Verify we're talking to the right server instance
local ok, idOrErr = pcall(function()
	return HttpService:GetAsync(BASE_URL .. "/")
end)

if not ok or idOrErr ~= SERVER_ID then
	-- Wrong server or not running; bail out silently
	return
end

-- Notify the host that we've started
pcall(function()
	HttpService:PostAsync(BASE_URL .. "/start", "{}", Enum.HttpContentType.ApplicationJson)
end)

-- Buffer for log messages to batch-send
local messageBuffer = {}
local FLUSH_INTERVAL = 0.1

local function flushMessages()
	if #messageBuffer == 0 then
		return
	end
	local batch = messageBuffer
	messageBuffer = {}
	local json = HttpService:JSONEncode(batch)
	pcall(function()
		HttpService:PostAsync(BASE_URL .. "/messages", json, Enum.HttpContentType.ApplicationJson)
	end)
end

-- Connect to LogService to capture output
local logConnection = LogService.MessageOut:Connect(function(message, messageType)
	local level
	if messageType == Enum.MessageType.MessageOutput then
		level = "Print"
	elseif messageType == Enum.MessageType.MessageInfo then
		level = "Info"
	elseif messageType == Enum.MessageType.MessageWarning then
		level = "Warning"
	elseif messageType == Enum.MessageType.MessageError then
		level = "Error"
	else
		level = "Print"
	end

	table.insert(messageBuffer, {
		type = "Output",
		level = level,
		body = message,
	})
end)

-- Run the user's script (loaded as a child ModuleScript named "Main")
local Main = script:FindFirstChild("Main")
if Main then
	local mainFn = require(Main)
	local runOk, runErr = pcall(mainFn)
	if not runOk then
		table.insert(messageBuffer, {
			type = "Output",
			level = "Error",
			body = tostring(runErr),
		})
	end
else
	table.insert(messageBuffer, {
		type = "Output",
		level = "Error",
		body = "[run-in-roblox] Could not find Main ModuleScript child",
	})
end

-- Small delay to let any final log messages settle, then flush and stop
task.wait(FLUSH_INTERVAL)
logConnection:Disconnect()
flushMessages()

pcall(function()
	HttpService:PostAsync(BASE_URL .. "/stop", "{}", Enum.HttpContentType.ApplicationJson)
end)
]]

local function escapeXml(s: string): string
	s = s:gsub("&", "&amp;")
	s = s:gsub("<", "&lt;")
	s = s:gsub(">", "&gt;")
	s = s:gsub('"', "&quot;")
	s = s:gsub("'", "&apos;")
	return s
end

local function randomReferent(): string
	local hex = ""
	for _ = 1, 32 do
		hex ..= string.format("%X", math.random(0, 15))
	end
	return "RBX" .. hex
end

export type PluginOptions = {
	port: number,
	serverId: string,
	luaScript: string,
}

--- Builds the .rbxmx XML string for the run-in-roblox plugin.
--- Produces a Script (the plugin runner) containing a ModuleScript child (the user's code).
local function buildPluginXml(options: PluginOptions): string
	local pluginSource = PLUGIN_TEMPLATE:gsub("{{PORT}}", tostring(options.port))
		:gsub("{{SERVER_ID}}", options.serverId)

	local mainSource = string.format("return function()\n%s\nend", options.luaScript)

	local scriptReferent = randomReferent()
	local moduleReferent = randomReferent()

	local xml = table.concat({
		'<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime"',
		' xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"',
		' xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd"',
		' version="4">',
		'\n\t<Meta name="ExplicitAutoJoints">true</Meta>',
		"\n\t<External>null</External>",
		"\n\t<External>nil</External>",

		-- Outer Script (the plugin itself)
		string.format('\n\t<Item class="Script" referent="%s">', scriptReferent),
		"\n\t\t<Properties>",
		string.format('\n\t\t\t<ProtectedString name="Source">%s</ProtectedString>', escapeXml(pluginSource)),
		'\n\t\t\t<bool name="Disabled">false</bool>',
		'\n\t\t\t<Content name="LinkedSource"><null></null></Content>',
		'\n\t\t\t<token name="RunContext">0</token>',
		'\n\t\t\t<string name="Name">run-in-roblox-plugin</string>',
		'\n\t\t\t<int64 name="SourceAssetId">-1</int64>',
		'\n\t\t\t<BinaryString name="Tags"></BinaryString>',
		'\n\t\t\t<BinaryString name="AttributesSerialize"></BinaryString>',
		'\n\t\t\t<SecurityCapabilities name="Capabilities">0</SecurityCapabilities>',
		'\n\t\t\t<bool name="DefinesCapabilities">false</bool>',
		"\n\t\t</Properties>",

		-- Inner ModuleScript (user's code, wrapped in a function)
		string.format('\n\t\t<Item class="ModuleScript" referent="%s">', moduleReferent),
		"\n\t\t\t<Properties>",
		string.format('\n\t\t\t\t<ProtectedString name="Source">%s</ProtectedString>', escapeXml(mainSource)),
		'\n\t\t\t\t<Content name="LinkedSource"><null></null></Content>',
		'\n\t\t\t\t<string name="Name">Main</string>',
		'\n\t\t\t\t<int64 name="SourceAssetId">-1</int64>',
		'\n\t\t\t\t<BinaryString name="Tags"></BinaryString>',
		'\n\t\t\t\t<BinaryString name="AttributesSerialize"></BinaryString>',
		'\n\t\t\t\t<SecurityCapabilities name="Capabilities">0</SecurityCapabilities>',
		'\n\t\t\t\t<bool name="DefinesCapabilities">false</bool>',
		"\n\t\t\t</Properties>",
		"\n\t\t</Item>",

		"\n\t</Item>",
		"\n</roblox>",
	})

	return xml
end

return {
	buildPluginXml = buildPluginXml,
}
