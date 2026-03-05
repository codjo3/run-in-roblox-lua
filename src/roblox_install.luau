--!strict
-- Locates the Roblox Studio installation on the current OS.
-- Replaces the roblox_install Rust crate.

local process = require("@lune/process")
local fs = require("@lune/fs")

export type StudioInstall = {
	applicationPath: string,
	pluginsPath: string,
}

local function fileExists(path: string): boolean
	local ok, result = pcall(fs.metadata, path)
	return ok and result.kind == "file"
end

local function dirExists(path: string): boolean
	local ok, result = pcall(fs.metadata, path)
	return ok and result.kind == "dir"
end

--- Returns the path to the user's home directory.
local function homeDir(): string
	if process.os == "windows" then
		return process.env["USERPROFILE"] or process.env["HOMEDRIVE"] .. process.env["HOMEPATH"]
	else
		return process.env["HOME"] or error("Could not determine home directory")
	end
end

--- Locates Roblox Studio on macOS.
local function locateMac(): StudioInstall
	local appPath = "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio"
	if not fileExists(appPath) then
		error("Could not locate Roblox Studio at " .. appPath)
	end

	local home = homeDir()
	local pluginsPath = home .. "/Documents/Roblox/Plugins"

	if not dirExists(pluginsPath) then
		fs.writeDir(pluginsPath)
	end

	return {
		applicationPath = appPath,
		pluginsPath = pluginsPath,
	}
end

--- Locates Roblox Studio on Windows by checking common install paths.
local function locateWindows(): StudioInstall
	local localAppData = process.env["LOCALAPPDATA"] or error("LOCALAPPDATA not set")
	local robloxVersionsPath = localAppData .. "\\Roblox\\Versions"

	if not dirExists(robloxVersionsPath) then
		error("Could not find Roblox versions directory at " .. robloxVersionsPath)
	end

	local studioExe: string? = nil
	for _, entry in fs.readDir(robloxVersionsPath) do
		local candidate = robloxVersionsPath .. "\\" .. entry .. "\\RobloxStudioBeta.exe"
		if fileExists(candidate) then
			studioExe = candidate
			break
		end
	end

	if not studioExe then
		error("Could not find RobloxStudioBeta.exe under " .. robloxVersionsPath)
	end

	local home = homeDir()
	local pluginsPath = home .. "\\AppData\\Local\\Roblox\\Plugins"

	if not dirExists(pluginsPath) then
		fs.writeDir(pluginsPath)
	end

	return {
		applicationPath = studioExe :: string,
		pluginsPath = pluginsPath,
	}
end

--- Locates Roblox Studio on Linux via common compatibility tools.
--- Checks for Sober, Vinegar, and Grapejuice installs in that order.
local function locateLinux(): StudioInstall
	local home = homeDir()

	-- Vinegar and Grapejuice both install Studio into a Wine prefix with a
	-- versioned folder layout identical to Windows. Walk it to find the exe.
	local function findStudioExeInVersions(versionsPath: string): string?
		if not dirExists(versionsPath) then
			return nil
		end
		for _, entry in fs.readDir(versionsPath) do
			local candidate = versionsPath .. "/" .. entry .. "/RobloxStudioBeta.exe"
			if fileExists(candidate) then
				return candidate
			end
		end
		return nil
	end

	-- Sober (Flatpak) - most popular, but currently only supports the Player
	-- not Studio. Included in case that changes.
	local soberExe = home .. "/.var/app/org.vinegarhq.Sober/data/sober/run"
	local soberPlugins = home .. "/.var/app/org.vinegarhq.Sober/data/sober/exe/ExtraContent/studio_models"
	if fileExists(soberExe) then
		if not dirExists(soberPlugins) then
			fs.writeDir(soberPlugins)
		end
		return {
			applicationPath = soberExe,
			pluginsPath = soberPlugins,
		}
	end

	-- Vinegar (Flatpak) - Wine-based, supports Studio.
	local vinegarVersions = home
		.. "/.var/app/org.vinegarhq.Vinegar/data/vinegar/prefixes/studio/drive_c/users/steamuser/AppData/Local/Roblox/Versions"
	local vinegarPlugins = home
		.. "/.var/app/org.vinegarhq.Vinegar/data/vinegar/prefixes/studio/drive_c/users/steamuser/AppData/Local/Roblox/Plugins"
	local vinegarExe = findStudioExeInVersions(vinegarVersions)
	if vinegarExe then
		if not dirExists(vinegarPlugins) then
			fs.writeDir(vinegarPlugins)
		end
		return {
			applicationPath = vinegarExe,
			pluginsPath = vinegarPlugins,
		}
	end

	-- Grapejuice (legacy) - Wine-based Studio manager, largely superseded by Vinegar.
	local grapejuiceVersions = home
		.. "/.local/share/grapejuice/prefixes/studio/drive_c/users/steamuser/AppData/Local/Roblox/Versions"
	local grapejuicePlugins = home
		.. "/.local/share/grapejuice/prefixes/studio/drive_c/users/steamuser/AppData/Local/Roblox/Plugins"
	local grapejuiceExe = findStudioExeInVersions(grapejuiceVersions)
	if grapejuiceExe then
		if not dirExists(grapejuicePlugins) then
			fs.writeDir(grapejuicePlugins)
		end
		return {
			applicationPath = grapejuiceExe,
			pluginsPath = grapejuicePlugins,
		}
	end

	error(
		"Could not locate Roblox Studio on Linux. "
			.. "Checked Sober (~/.var/app/org.vinegarhq.Sober), "
			.. "Vinegar (~/.var/app/org.vinegarhq.Vinegar), "
			.. "and Grapejuice (~/.local/share/grapejuice). "
			.. "Please ensure one of these compatibility tools is installed and has launched Studio at least once."
	)
end

--- Locates Roblox Studio for the current platform.
local function locate(): StudioInstall
	if process.os == "macos" then
		return locateMac()
	elseif process.os == "windows" then
		return locateWindows()
	elseif process.os == "linux" then
		return locateLinux()
	else
		error(
			"Unsupported OS: "
				.. process.os
				.. ". Roblox Studio is only available on macOS, Windows, and Linux (via Sober, Vinegar, or Grapejuice)."
		)
	end
end

return {
	locate = locate,
}
