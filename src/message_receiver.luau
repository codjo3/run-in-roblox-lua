--!strict
-- Hosts a small HTTP server that the in-Studio plugin posts messages to.
-- Replaces message_receiver.rs (hyper + mpsc channels).

local net = require("@lune/net")
local task = require("@lune/task")
local serde = require("@lune/serde")

export type OutputLevel = "Print" | "Info" | "Warning" | "Error"

export type RobloxMessage = {
	type: "Output",
	level: OutputLevel,
	body: string,
}

export type MessageKind = "Start" | "Stop" | "Messages"

export type Message = { kind: "Start" } | { kind: "Stop" } | { kind: "Messages", messages: { RobloxMessage } }

export type MessageReceiverOptions = {
	port: number,
	serverId: string,
}

export type MessageReceiver = {
	--- Blocking receive - yields until a message arrives.
	recv: (self: MessageReceiver) -> Message,
	--- Non-blocking receive with timeout in seconds. Returns nil on timeout.
	recvTimeout: (self: MessageReceiver, timeout: number) -> Message?,
	--- Shut down the HTTP server.
	stop: (self: MessageReceiver) -> (),
}

--- Creates and starts the HTTP server, returning a MessageReceiver handle.
local function start(options: MessageReceiverOptions): MessageReceiver
	-- Simple blocking queue built on a table + a flag polled with task.wait.
	-- Lune doesn't have native blocking channels, so we poll at a tight interval.
	local queue: { Message } = {}
	local stopped = false

	local serverId = options.serverId

	local handle = net.serve(options.port, function(request)
		local path = request.path
		local method = request.method

		if method == "GET" and path == "/" then
			return {
				status = 200,
				body = serverId,
			}
		elseif method == "POST" and path == "/start" then
			table.insert(queue, { kind = "Start" })
			return { status = 200, body = "Started" }
		elseif method == "POST" and path == "/stop" then
			table.insert(queue, { kind = "Stop" })
			return { status = 200, body = "Finished" }
		elseif method == "POST" and path == "/messages" then
			local ok, decoded = pcall(function()
				return serde.decode("json", request.body) :: { RobloxMessage }
			end)
			if ok and decoded then
				table.insert(queue, { kind = "Messages", messages = decoded })
			end
			return { status = 200, body = "Got it!" }
		else
			return { status = 404, body = "Not found" }
		end
	end)

	local receiver: MessageReceiver = {} :: any

	function receiver:recv(): Message
		while true do
			if #queue > 0 then
				return table.remove(queue, 1) :: Message
			end
			task.wait(0.01)
		end
	end

	function receiver:recvTimeout(timeout: number): Message?
		local elapsed = 0
		local interval = 0.01
		while elapsed < timeout do
			if #queue > 0 then
				return table.remove(queue, 1) :: Message
			end
			task.wait(interval)
			elapsed += interval
		end
		return nil
	end

	function receiver:stop()
		if not stopped then
			stopped = true
			handle.stop()
		end
	end

	return receiver
end

return {
	start = start,
}
