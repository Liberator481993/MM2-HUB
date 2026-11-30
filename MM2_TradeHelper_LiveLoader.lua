-- MM2 Trade Helper live loadstring entrypoint
-- Run:
-- loadstring(game:HttpGet("https://raw.githubusercontent.com/Liberator481993/MM2-HUB/feature/live-supreme-engine/MM2_TradeHelper_LiveLoader.lua"))()
local genv = (getgenv and getgenv()) or _G
-- Tear down the previous UI first so re-running the loadstring never leaves
-- duplicate windows, polling loops or stale inventory badges behind.
local previousUI = genv.MM2TH
if previousUI and type(previousUI.Destroy) == "function" then
    pcall(previousUI.Destroy)
end
local previousEngine = genv.MM2TH_LiveEngine
if previousEngine and type(previousEngine.Stop) == "function" then
    pcall(previousEngine.Stop)
end
local ROOT = "https://raw.githubusercontent.com/Liberator481993/MM2-HUB/feature/live-supreme-engine/"
local CACHE_BUSTER = "?v=20261130-player-profile-total-03"

local function fetchAndCompile(path)
    local source = game:HttpGet(ROOT .. path .. CACHE_BUSTER)
    if type(source) ~= "string" or #source < 100 then
        error("Downloaded source is empty: " .. path)
    end
    local compiler = loadstring or load
    if type(compiler) ~= "function" then
        error("Executor does not expose loadstring/load")
    end
    local chunk, compileError = compiler(source)
    if type(chunk) ~= "function" then
        error("Compile failed for " .. path .. ": " .. tostring(compileError))
    end
    return chunk
end

local engineOk, engineOrError = pcall(function()
    return fetchAndCompile("Modules/SupremeEngine.lua")()
end)
if engineOk and type(engineOrError) == "table" then
    genv.MM2TH_LiveEngine = engineOrError
else
    genv.MM2TH_LiveEngine = nil
    warn("[MM2TH] Supreme engine load failed: " .. tostring(engineOrError))
end

local uiOk, uiError = pcall(function()
    return fetchAndCompile("MM2_TradeHelper_UI.lua")()
end)
if not uiOk then
    warn("[MM2TH] UI load failed: " .. tostring(uiError))
    error(uiError)
end
