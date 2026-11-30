-- MM2 Trade Helper: live Supreme Values engine
-- Executor-side Luau module. Returns an API table; creates no UI and never
-- accepts, declines, sends, or modifies a trade.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Engine = {}
local CATEGORIES = {
    "uniques", "ancients", "vintages", "chromas", "godlies",
    "legendaries", "rares", "uncommons", "commons", "pets", "misc"
}
local VALUE_CATEGORIES = {
    uniques=true, ancients=true, vintages=true, chromas=true, godlies=true,
    legendaries=true, rares=true, uncommons=true, commons=true, pets=true, misc=true
}
local RARITY = {
    uniques="Unique", ancients="Ancient", vintages="Vintage", chromas="Godly",
    godlies="Godly", legendaries="Legendary", rares="Rare",
    uncommons="Uncommon", commons="Common", pets="Pet", misc="Misc"
}
local RARITY_BOOST = {
    Godly=0.04, Ancient=0.08, Chroma=0.06, Vintage=0.10, Unique=0.05
}
local BASE = "https://supremevalues.com/mm2/"
local player = Players.LocalPlayer
local state = {
    status="idle", error=nil, refreshing=false, updatedAt=0, updatedAtWall=0,
    fairPercent=5, valueMode="Supreme Values", duration=0, pages=0,
    entries=0, mapped=0, inventory=nil, trade=nil, lastScan=0, priceCoverageComplete=false
}
local values, byName, byImage, dbItems, dbPets = {}, {}, {}, {}, {}
local stopped = false
local playerInventoryCache, playerInventoryBusy, playerInventoryLastAttempt, playerInventoryErrors = {}, {}, {}, {}
local viewProfileModuleCache

local function clean(v)
    return tostring(v or ""):gsub("[%c]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
end
local function norm(v)
    return string.lower(clean(v)):gsub("[^%w]", "")
end
local function assetId(v)
    local s = tostring(v or "")
    return s:match("rbxassetid://(%d+)")
        or s:match("[?&]id=(%d+)")
        or s:match("[?&][Aa]sset[Ii][Dd]=(%d+)")
        or s:match("(%d%d%d%d%d+)")
end
local function parseNumber(v)
    if v == nil then return nil end
    local s = tostring(v):gsub("[,%s]", "")
    local suffix = s:match("([kKmM])$")
    if suffix then s = s:sub(1, -2) end
    if s == "" or not s:match("^%d+%.?%d*$") then return nil end
    local n = tonumber(s)
    if suffix then
        local unit = suffix:lower()
        n = n * (unit == "k" and 1000 or 1000000)
    end
    return n
end
local function parseQuantity(v)
    local s = tostring(v or ""):gsub("[%s,]", "")
    local digits
    -- Lua patterns operate on bytes in common Roblox executors, so the
    -- UTF-8 multiplication sign (×) must be handled as a two-byte prefix
    -- or suffix rather than inside a character class.
    if s:sub(1, 2) == "×" then
        digits = s:sub(3)
    elseif s:sub(-2) == "×" then
        digits = s:sub(1, -3)
    else
        digits = s:match("^[xX](%d+)$")
            or s:match("^(%d+)[xX]$")
            or s:match("^(%d+)$")
    end
    if not digits or not digits:match("^%d+$") then return 1 end
    local n = tonumber(digits)
    if not n or n < 1 or n ~= n or n >= math.huge or n > 1000000 then return 1 end
    return math.floor(n)
end
local function decode(v)
    local s = tostring(v or "")
    s = s:gsub("<[^>]+>", " ")
        :gsub("&amp;", "&"):gsub("&quot;", '"')
        :gsub("&apos;", "'"):gsub("&#39;", "'"):gsub("&nbsp;", " ")
        :gsub("&lt;", "<"):gsub("&gt;", ">")
    return clean(s)
end
local function requestPage(url)
    local lastReason = "no HTTP method available"
    local function accept(response, source)
        local code
        if type(response) == "table" then
            code = tonumber(response.StatusCode or response.Status or response.status_code)
            local body = response.Body or response.body or response.ResponseBody
            if code and (code < 200 or code >= 300) then
                lastReason = source .. " returned HTTP " .. tostring(code)
                return nil
            end
            response = body
        end
        if type(response) ~= "string" then
            lastReason = source .. " returned " .. type(response) .. " instead of HTML"
            return nil
        end
        if #response < 1000 then
            lastReason = source .. " response too short (" .. tostring(#response) .. " bytes)"
            return nil
        end
        local lowerBody = response:lower()
        if lowerBody:find("_incapsula_resource", 1, true)
            or lowerBody:find("request unsuccessful", 1, true)
            or lowerBody:find("checking your browser", 1, true)
            or lowerBody:find("verify you are human", 1, true) then
            lastReason = source .. " was blocked by the site's browser-verification page"
            return nil
        end
        -- Do not require a particular CSS class here: Supreme can change its
        -- card markup independently of the page transport.
        return response
    end
    local candidates = {}
    if type(request) == "function" then table.insert(candidates, {"request", request}) end
    if type(http_request) == "function" then table.insert(candidates, {"http_request", http_request}) end
    if type(syn) == "table" and type(syn.request) == "function" then table.insert(candidates, {"syn.request", syn.request}) end
    if type(http) == "table" and type(http.request) == "function" then table.insert(candidates, {"http.request", http.request}) end
    for _, entry in ipairs(candidates) do
        local ok, response = pcall(entry[2], {
            Url=url, Method="GET",
            Headers={
                ["User-Agent"]="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                ["Accept"]="text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                ["Accept-Language"]="en-US,en;q=0.9",
                ["Cache-Control"]="no-cache"
            }
        })
        if ok then
            local body = accept(response, entry[1])
            if body then return body end
        else
            lastReason = entry[1] .. " failed: " .. tostring(response)
        end
    end
    local ok, response = pcall(function() return game:HttpGet(url) end)
    if ok then
        local body = accept(response, "game:HttpGet")
        if body then return body end
    else
        lastReason = "game:HttpGet failed: " .. tostring(response)
    end
    return nil, lastReason
end
local function parseCategory(category, html, out)
    -- Supreme's markup has changed several times. Locate cards by class
    -- fragments (not exact serialized HTML), then fall back to item headings.
    local starts = {}
    local cursor = 1
    local function collect(pattern)
        local pos = 1
        while true do
            local a = html:find(pattern, pos)
            if not a then break end
            starts[#starts+1] = a
            pos = a + 1
        end
    end
    collect([=[<div[^>]-class=["'][^"']*itemcolumn[^"']*["'][^>]*>]=])
    if #starts == 0 then
        collect([=[<[^>]-class=["'][^"']*itemhead[^"']*["'][^>]*>]=])
    end
    table.sort(starts)
    local unique = {}
    for _, pos in ipairs(starts) do
        if unique[#unique] ~= pos then unique[#unique+1] = pos end
    end

    local function textOf(fragment)
        return decode(fragment or "")
    end
    local function getName(card)
        local head = card:match([=[<[^>]-class=["'][^"']*itemhead[^"']*["'][^>]*>(.-)</[^>]+>]=])
        if head then
            local name = textOf(head):gsub("^[%s|·•]+", ""):gsub("[%s|·•]+$", "")
            if name ~= "" then return name end
        end
        local chosen = ""
        for anchor in card:gmatch([=[<a[^>]*>(.-)</a>]=]) do
            local candidate = textOf(anchor):gsub("^[%s|·•]+", ""):gsub("[%s|·•]+$", "")
            if candidate ~= "" and candidate:lower() ~= "view" then chosen = candidate end
        end
        if chosen ~= "" then return chosen end
        for heading in card:gmatch([=[<h[1-6][^>]*>(.-)</h[1-6]>]=]) do
            local candidate = textOf(heading)
            if candidate ~= "" then return candidate end
        end
        local alt = card:match([=[<img[^>]-alt=["']([^"']*)["']]=])
        return textOf(alt)
    end
    local function parseCard(card)
        local body = textOf(card)
        local tier = body:match("Value%s*%-%s*([x×]%s*[%d,%.]+%s+T%d+%s+[%a]+)")
        local rawValue = body:match("Value%s*%-%s*([%d][%d,%.]*[KkMm]?)")
        local value = not tier and parseNumber(rawValue) or nil
        if not value and not tier then
            value = parseNumber(card:match([=[data%-value=["']([^"']+)["']]=]))
        end
        local name = getName(card)
        local imageAlt = card:match([=[<img[^>]-alt=["']([^"']*)["']]=])
        local originMarkup = card:match([=[<[^>]-class=["'][^"']*itemorigin[^"']*["'][^>]*>(.-)</[^>]+>]=])
        local origin = textOf(originMarkup)
        if origin == "" then
            origin = body:match("Origin%s*%-?%s*(.-)%s*Change in Value") or ""
        end
        local stability = body:match("Stability%s*%-%s*(.-)%s+Demand") or "Unknown"
        stability = stability:gsub("%s*Item Stability.*", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if stability == "" then stability = "Unknown" end
        local demand = tonumber(body:match("Demand%s*%-%s*(%d+)"))
        local rarityScore = tonumber(body:match("Rarity%s*%-%s*(%d+)"))
        if (value and value > 0 or tier) and name ~= "" and not origin:lower():find("deletion", 1, true) then
            out[#out+1] = {
                category=category, name=name, value=value, tier=tier,
                image=textOf(imageAlt), origin=origin,
                stability=stability, demand=demand, rarityScore=rarityScore,
                year=card:match([=[data%-year=["'](%d%d%d%d)]=]) or origin:match("(%d%d%d%d)"),
                class=textOf(card:match("Class%s*%-%s*<b>(.-)</b>") or card:match([=[data%-class=["']([^"']+)["']]=]))
            }
            return 1
        end
        return 0
    end

    -- Primary delimiter used by the current Supreme site: every item row starts
    -- with its own /media/mm2<category>/ image. This survives card-layout/CSS changes.
    local iconTags = {}
    local iconPos = 1
    while true do
        local a, b = html:find("<[%a][^>]-/media/mm2[%a]+/[^>]*>", iconPos)
        if not a then break end
        iconTags[#iconTags+1] = {start=a, finish=b}
        iconPos = b + 1
    end
    if #iconTags > 0 then
        local iconCount = 0
        for i, icon in ipairs(iconTags) do
            local nextIcon = iconTags[i+1]
            local finish = nextIcon and nextIcon.start or (#html + 1)
            iconCount = iconCount + parseCard(html:sub(icon.start, finish - 1))
        end
        if iconCount > 0 then return iconCount end
    end

    local count = 0
    if #unique > 0 then
        for i, first in ipairs(unique) do
            local last = unique[i+1] or (#html + 1)
            count = count + parseCard(html:sub(first, last - 1))
        end
    else
        -- Last-resort fallback: cards without the old CSS classes. Split at
        -- item-name anchors and retain the following value/origin fields.
        local anchors = {}
        local pos = 1
        while true do
            local a, b, inner = html:find([=[<a[^>]*>(.-)</a>]=], pos)
            if not a then break end
            local label = textOf(inner)
            if label ~= "" then anchors[#anchors+1] = {start=a, finish=b, name=label} end
            pos = b + 1
        end
        for i, anchor in ipairs(anchors) do
            local nextAnchor = anchors[i+1]
            local finish = nextAnchor and nextAnchor.start or (#html + 1)
            local segment = html:sub(anchor.start, finish - 1)
            if segment:find("Value%s*%-") then
                count = count + parseCard(segment)
            end
        end
    end
    return count
end
local function splitName(raw)
    local s = clean(raw):gsub("%s*%[[^%]]*%]%s*$", "")
    local year
    local b, y = s:match("^(.-)%s*%((%d%d%d%d)%)%s*$")
    if b then s, year = clean(b), y end
    local kind
    b, y = s:match("^(.-)%s*%((Knife)%)%s*$")
    if not b then b, y = s:match("^(.-)%s*%((Gun)%)%s*$") end
    if not b then b, y = s:match("^(.-)%s+(Knife)$") end
    if not b then b, y = s:match("^(.-)%s+(Gun)$") end
    if b then s, kind = clean(b), y end
    return s, kind, year
end
local function loadDatabase()
    local folder = ReplicatedStorage:FindFirstChild("Database")
    local module = folder and folder:FindFirstChild("Sync")
    if not module then return nil, "ReplicatedStorage.Database.Sync missing" end
    local ok, data = pcall(require, module)
    if not ok or type(data) ~= "table" then
        return nil, "Database.Sync unavailable: " .. tostring(data)
    end
    local items = type(data.Item) == "table" and data.Item
        or (type(data.Weapons) == "table" and data.Weapons or nil)
    if not items then
        return nil, "Database.Sync has neither Item nor Weapons table"
    end
    return {Item=items, Pets=type(data.Pets) == "table" and data.Pets or {}}
end
local function displayName(kind, item)
    if kind == "Pet" then return clean(item.Name or item.ItemName) end
    local name = clean(item.ItemName or item.Name)
    local chromaFlag = item.Chroma
    local rarity = clean(item.Rarity):lower()
    local isChroma = chromaFlag == true or tostring(chromaFlag):lower() == "true"
        or tostring(chromaFlag) == "1" or rarity == "chroma"
    if isChroma and not name:lower():match("^chroma%s+") then name = "Chroma " .. name end
    local itemType = clean(item.ItemType)
    if itemType ~= "" and not name:lower():match("%s" .. itemType:lower() .. "$") then
        name = name .. " " .. itemType
    end
    return name
end
local function buildMapping(entries, database)
    local dbByCategory = {}
    local function add(kind, id, item)
        local candidate = {kind=kind, id=tostring(id), item=item}
        local names = {}
        local function addName(value)
            if value == nil then return end
            local name = clean(value)
            if name == "" then return end
            names[norm(name)] = name
            if kind ~= "Pet" then
                local base = splitName(name)
                names[norm(base)] = base
            end
        end
        addName(kind == "Pet" and (item.Name or item.ItemName) or item.ItemName or item.Name)
        if item.Name and item.Name ~= item.ItemName then addName(item.Name) end
        for key in pairs(names) do
            if key ~= "" then
                dbByCategory[key] = dbByCategory[key] or {}
                table.insert(dbByCategory[key], candidate)
            end
        end
    end
    for id, item in pairs(database.Item or {}) do if type(item)=="table" then add("Item", id, item) end end
    for id, item in pairs(database.Pets or {}) do if type(item)=="table" then add("Pet", id, item) end end

    local mapped, nameMap, imageMap = {}, {}, {}
    local function put(name, value, tier, category, key, source)
        if not value and not tier then return end
        local n = norm(name)
        if n == "" then return end
        local old = nameMap[n]
        if old == false then
            return -- once ambiguous, a name remains unresolved
        elseif old and (old.value ~= value or old.tier ~= tier) then
            nameMap[n] = false -- conflicting values are intentionally unresolved
        elseif old == nil then
            nameMap[n] = {
                name=name, value=value, tier=tier, category=category, dbKey=key,
                demand=source and source.demand,
                stability=source and source.stability,
                trendG=source and source.trendG,
                rarityScore=source and source.rarityScore,
                origin=source and source.origin
            }
        end
    end

    for _, entry in ipairs(entries) do
        local category = entry.category
        local base, kind, year = splitName(entry.name)
        local imageBase, imageKind, imageYear = splitName(entry.image)
        if imageKind then
            if kind and kind ~= imageKind then continue end
            kind = imageKind
        end
        if imageYear then
            if year and year ~= imageYear then continue end
            year = imageYear
        end
        local chroma = category == "chromas"
        if chroma then base = base:gsub("^Chroma%s+", ""):gsub("^C%.%s+", "") end
        if category == "pets" then base = base:gsub("^Pet%s+", "") end
        local candidates = dbByCategory[norm(base)] or {}
        local matches, seenCandidates = {}, {}
        for _, candidate in ipairs(candidates) do
            local candidateKey = candidate.kind .. ":" .. candidate.id
            if not seenCandidates[candidateKey] then
                seenCandidates[candidateKey] = true
                local item = candidate.item
                local chromaFlag = item.Chroma
                local rarity = clean(item.Rarity):lower()
                local isChroma = chromaFlag == true or tostring(chromaFlag):lower() == "true"
                    or tostring(chromaFlag) == "1" or rarity == "chroma"
                local itemType = clean(item.ItemType)
                local itemYear = clean(item.Year)
                local expected = RARITY[category]
                local valid = (candidate.kind == "Pet") == (category == "pets")
                    and isChroma == chroma
                    and (not kind or itemType == "" or itemType:lower() == kind:lower())
                    and (not year or itemYear == "" or itemYear == year)
                    and (category == "pets" or not expected or category == "chromas" or category == "misc"
                        or rarity == "" or rarity == expected:lower())
                if valid then matches[#matches+1] = candidate end
            end
        end
        if #matches == 1 then
            local candidate = matches[1]
            local display = displayName(candidate.kind, candidate.item)
            put(display, entry.value, entry.tier, category, candidate.id, entry)
            -- A Chroma and its normal counterpart can share the same base
            -- name; never publish the Chroma price under the normal alias.
            if chroma and base ~= display then
                put("Chroma " .. base, entry.value, entry.tier, category, candidate.id, entry)
            elseif not chroma and base ~= display then
                put(base, entry.value, entry.tier, category, candidate.id, entry)
            end
            -- Keep an ID-specific mapping even when a shared display name is
            -- ambiguous (most importantly: normal vs Chroma variants).
            local stabilityText = tostring(entry.stability or ""):lower()
            local trendGlyph = (stabilityText:find("rising", 1, true)
                or stabilityText:find("increasing", 1, true)
                or stabilityText:find("up", 1, true)) and "↑"
                or ((stabilityText:find("falling", 1, true)
                    or stabilityText:find("decreasing", 1, true)
                    or stabilityText:find("down", 1, true)) and "↓" or "▬")
            local mappedEntry = {
                name=display, value=entry.value, tier=entry.tier,
                category=category, dbKey=candidate.id, chroma=chroma,
                demand=entry.demand, stability=entry.stability,
                trendG=trendGlyph, rarityScore=entry.rarityScore, origin=entry.origin
            }
            mapped[candidate.kind .. ":" .. candidate.id] = mappedEntry
            local image = assetId(candidate.item.Image or candidate.item.ImageId or candidate.item.ImageID)
            if image and type(mappedEntry) == "table" then
                local imageKey = image .. "|" .. tostring(chroma)
                local previous = imageMap[imageKey]
                if previous and (previous.value ~= mappedEntry.value or previous.tier ~= mappedEntry.tier) then
                    imageMap[imageKey] = false
                elseif previous == nil then
                    imageMap[imageKey] = mappedEntry
                end
            end
        end
    end
    return mapped, nameMap, imageMap
end

function Engine.Load(force)
    if state.selfTestStatus and state.selfTestStatus ~= "passed" then
        state.status = "failed"
        state.error = "Engine self-test " .. tostring(state.selfTestStatus)
        return false, state.error
    end
    if state.status == "loading" or state.refreshing then return false, "already loading" end
    if not force and state.status == "ready" and os.clock() - state.updatedAt < 900 then return true end
    local hadValues = next(values) ~= nil
    local hadCompletePriceCoverage = state.priceCoverageComplete == true
    state.refreshing, state.error = true, nil
    if not hadValues then state.status = "loading" end
    local started = os.clock()
    local function failLoad(message)
        state.status = hadValues and "ready" or "failed"
        state.refreshing = false
        state.error = message
        state.duration = os.clock() - started
        return false, message
    end
    local entries, failed, pages = {}, {}, 0
    local parsedByCategory = {}
    local fetched, nextIndex = {}, 1
    local workers = {}
    for worker=1,4 do
        workers[worker] = task.spawn(function()
            while not stopped do
                local index = nextIndex
                nextIndex = nextIndex + 1
                local category = CATEGORIES[index]
                if not category then break end
                local html, err = requestPage(BASE .. category)
                fetched[index] = {html=html, error=err}
            end
        end)
    end
    local deadline = os.clock() + 50
    while not stopped do
        local complete = true
        for i=1,#CATEGORIES do if not fetched[i] then complete=false break end end
        if complete then break end
        if os.clock() > deadline then break end
        task.wait(0.1)
    end
    for i, category in ipairs(CATEGORIES) do
        local result = fetched[i]
        if result and result.html then
            pages = pages + 1
            if VALUE_CATEGORIES[category] then
                parsedByCategory[category] = parseCategory(category, result.html, entries)
            end
        else
            failed[#failed+1] = category .. ": " .. tostring(result and result.error or "timeout")
        end
    end
    if stopped then return failLoad("stopped") end
    if pages == 0 then
        return failLoad("Supreme Values did not return any usable category page: " .. table.concat(failed, "; "))
    end
    if #entries == 0 then
        local parsed = {}
        for category, count in pairs(parsedByCategory) do
            parsed[#parsed+1] = category .. "=" .. tostring(count)
        end
        table.sort(parsed)
        local sample = ""
        for _, result in pairs(fetched) do
            if result and result.html then
                sample = " | htmlBytes=" .. tostring(#result.html)
                    .. " itemcolumn=" .. tostring(result.html:find("itemcolumn", 1, true) ~= nil)
                    .. " itemhead=" .. tostring(result.html:find("itemhead", 1, true) ~= nil)
                    .. " valueText=" .. tostring(result.html:find("Value", 1, true) ~= nil)
                break
            end
        end
        return failLoad("Supreme pages loaded, but no item values were recognized. Parsed: "
            .. table.concat(parsed, ", ") .. sample)
    end
    local database, dbError = loadDatabase()
    if not database then return failLoad(dbError) end
    local newMapped, newNames, newImages = buildMapping(entries, database)
    local currentPriceCoverageComplete = #failed == 0
    for _, category in ipairs(CATEGORIES) do
        if not parsedByCategory[category] or parsedByCategory[category] <= 0 then
            currentPriceCoverageComplete = false
            break
        end
    end
    -- A previously complete set remains complete during a partial refresh
    -- because its last-good mappings are retained below.
    state.priceCoverageComplete = currentPriceCoverageComplete or hadCompletePriceCoverage
    -- If a category did not load or returned no usable cards, retain its last
    -- good mappings rather than making an entire group of inventory items lose
    -- their prices during a temporary source outage.
    if hadValues then
        for key, oldEntry in pairs(values) do
            if type(oldEntry) == "table"
                and (not parsedByCategory[oldEntry.category] or parsedByCategory[oldEntry.category] == 0)
                and newMapped[key] == nil then
                newMapped[key] = oldEntry
            end
        end
        for key, oldEntry in pairs(byName) do
            if type(oldEntry) == "table"
                and (not parsedByCategory[oldEntry.category] or parsedByCategory[oldEntry.category] == 0)
                and newNames[key] == nil then
                newNames[key] = oldEntry
            end
        end
        for key, oldEntry in pairs(byImage) do
            if type(oldEntry) == "table"
                and (not parsedByCategory[oldEntry.category] or parsedByCategory[oldEntry.category] == 0)
                and newImages[key] == nil then
                newImages[key] = oldEntry
            end
        end
    end
    local count = 0
    for _, mappedEntry in pairs(newMapped) do if type(mappedEntry) == "table" then count=count+1 end end
    if count == 0 then
        return failLoad("Supreme values were parsed, but no exact MM2 database records matched; refusing guessed values")
    end
    values, byName, byImage, dbItems, dbPets = newMapped, newNames, newImages, database.Item, database.Pets or {}
    local partialError = #failed > 0
        and ("Partial Supreme response (" .. pages .. "/" .. #CATEGORIES .. "): " .. table.concat(failed, "; "))
        or nil
    state.status, state.refreshing, state.error = "ready", false, partialError
    state.pages, state.entries, state.mapped = pages, #entries, count
    state.updatedAt, state.updatedAtWall, state.duration = os.clock(), os.time(), os.clock()-started
    return true, partialError
end

function Engine.GetValueByName(name)
    local entry = byName[norm(name)]
    if not entry then
        local cleaned = clean(name)
        if cleaned:lower():sub(1, 4) == "pet " then entry = byName[norm(cleaned:sub(5))] end
    end
    if entry == false then return nil, "ambiguous name" end
    if not entry then
        local base, kind = splitName(name)
        local candidates = byName[norm(base)]
        if candidates and candidates ~= false and (not kind or candidates.name:lower():find(kind:lower(), 1, true)) then entry=candidates end
    end
    if entry == false or not entry then return nil, "unmapped or ambiguous" end
    return entry.value, entry.tier, entry
end

function Engine.GetValueByTile(tile, name)
    local container = tile and tile:FindFirstChild("Container")
    local icon = container and container:FindFirstChild("Icon")
    local tags = tile and tile:FindFirstChild("Tags")
    local chromaTag = tags and tags:FindFirstChild("Chroma")
    local isChroma = chromaTag ~= nil and chromaTag.Visible == true
    local image = icon and assetId(icon.Image)
    if image then
        local imageEntry = byImage[image .. "|" .. tostring(isChroma)]
        if type(imageEntry) == "table" then return imageEntry.value, imageEntry.tier, imageEntry end
    end
    if isChroma then
        local chromaName = clean(name)
        if not chromaName:lower():match("^chroma%s+") then
            chromaName = "Chroma " .. chromaName
        end
        return Engine.GetValueByName(chromaName)
    end
    return Engine.GetValueByName(name)
end

function Engine.GetItemDatabase()
    local out, seen = {}, {}
    local categoryNames = {
        uniques="Uniques", ancients="Ancients", vintages="Vintage",
        chromas="Chromas", godlies="Godlies", legendaries="Legendaries",
        rares="Rares", uncommons="Uncommons", commons="Commons",
        pets="Pets", misc="Misc"
    }
    for key, entry in pairs(values) do
        if type(entry) == "table" and tonumber(entry.value) and tonumber(entry.value) > 0 and not seen[key] then
            seen[key] = true
            out[#out+1] = {
                name=entry.name, cat=categoryNames[entry.category] or entry.category,
                rarity=(entry.category == "chromas" and "Chroma") or RARITY[entry.category] or "Unknown",
                value=tonumber(entry.value) or 0, tier=entry.tier,
                demand=entry.demand or "Unknown",
                rarityScore=entry.rarityScore or "Unknown",
                trend=entry.stability or "Unknown",
                trendT=entry.stability or "Unknown",
                trendG=entry.trendG or "▬",
                origin=(entry.origin and entry.origin ~= "") and entry.origin or "Supreme Values"
            }
        end
    end
    table.sort(out, function(a,b)
        if a.cat ~= b.cat then return a.cat < b.cat end
        if a.value ~= b.value then return a.value > b.value end
        return a.name < b.name
    end)
    return out
end

local function formatValue(value)
    local number = tonumber(value) or 0
    local whole = math.floor(math.abs(number))
    local text = tostring(whole):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    local fraction = math.abs(number) - whole
    if fraction > 0 then
        local fractionText = string.format("%.15f", fraction):gsub("0+$", "")
        if fractionText ~= "" then text = text .. fractionText:sub(2) end
    end
    return (number < 0 and "-" or "") .. text
end

local function applyValueBadge(tile, value, quantity, tier)
    if not tile or not tile.Parent then return end
    local container = tile:FindFirstChild("Container")
    if not container then return end
    local badge = container:FindFirstChild("__MM2TH_LiveValueBadge")
    if not badge then
        badge = Instance.new("TextLabel")
        badge.Name = "__MM2TH_LiveValueBadge"
        badge.AnchorPoint = Vector2.new(1, 0)
        badge.Position = UDim2.new(1, -3, 0, 3)
        badge.Size = UDim2.fromOffset(62, 18)
        badge.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
        badge.BackgroundTransparency = 0.08
        badge.BorderSizePixel = 0
        badge.Font = Enum.Font.GothamBold
        badge.TextSize = 10
        badge.TextColor3 = Color3.fromRGB(231, 238, 250)
        badge.TextStrokeTransparency = 1
        badge.TextXAlignment = Enum.TextXAlignment.Center
        badge.TextYAlignment = Enum.TextYAlignment.Center
        badge.ZIndex = 100
        badge.Parent = container
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 5)
        corner.Parent = badge
        local stroke = Instance.new("UIStroke")
        stroke.Thickness = 1
        stroke.Transparency = 0.35
        stroke.Color = Color3.fromRGB(110, 125, 155)
        stroke.Parent = badge
    end
    badge.Visible = true
    if value then
        badge.Text = formatValue(value) .. ((quantity or 1) > 1 and (" ×" .. tostring(quantity)) or "")
        badge.TextColor3 = Color3.fromRGB(230, 240, 255)
    elseif tier then
        badge.Text = "TIER"
        badge.TextColor3 = Color3.fromRGB(255, 205, 120)
    else
        badge.Text = "N/A"
        badge.TextColor3 = Color3.fromRGB(255, 145, 155)
    end
end


local function updateTradeSummary(parent, tradeData)
    if not parent or not parent:IsA("GuiObject") then return end
    local label = parent:FindFirstChild("__MM2TH_LiveTradeSummary")
    if not label then
        label = Instance.new("TextLabel")
        label.Name = "__MM2TH_LiveTradeSummary"
        label.AnchorPoint = Vector2.new(0.5, 1)
        label.Position = UDim2.new(0.5, 0, 1, -8)
        label.Size = UDim2.new(0.9, 0, 0, 28)
        label.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
        label.BackgroundTransparency = 0.08
        label.BorderSizePixel = 0
        label.Font = Enum.Font.GothamBold
        label.TextSize = 12
        label.TextColor3 = Color3.fromRGB(235, 241, 250)
        label.TextWrapped = true
        label.ZIndex = 200
        label.Parent = parent
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = label
        local stroke = Instance.new("UIStroke")
        stroke.Thickness = 1
        stroke.Transparency = 0.3
        stroke.Color = Color3.fromRGB(100, 115, 145)
        stroke.Parent = label
    end
    if tradeData.mineCount == 0 or tradeData.theirCount == 0 then
        label.Text = "ОЖИДАНИЕ ПРЕДМЕТОВ С ОБЕИХ СТОРОН"
        label.TextColor3 = Color3.fromRGB(190, 200, 215)
        return
    end
    local incomplete = tradeData.mineKnown < tradeData.mineCount or tradeData.theirKnown < tradeData.theirCount
    if incomplete then
        label.Text = "НЕПОЛНАЯ ОЦЕНКА · ОТДАЁШЬ " .. formatValue(tradeData.mineTotal)
            .. " · ПОЛУЧАЕШЬ " .. formatValue(tradeData.theirTotal)
            .. " · НЕ ВСЕ ПРЕДМЕТЫ ОЦЕНЕНЫ"
        label.TextColor3 = Color3.fromRGB(255, 205, 120)
        return
    end
    local diff = tradeData.theirTotal - tradeData.mineTotal
    local base = math.max(tradeData.theirTotal, tradeData.mineTotal)
    local verdict = "FAIR"
    if base > 0 and math.abs(diff) > base * (tonumber(state.fairPercent) or 5) / 100 then
        verdict = diff > 0 and "WIN" or "LOSE"
    end
    label.Text = "ОТДАЁШЬ " .. formatValue(tradeData.mineTotal)
        .. "  ·  ПОЛУЧАЕШЬ " .. formatValue(tradeData.theirTotal)
        .. "  ·  " .. verdict .. (diff > 0 and " +" or " ") .. formatValue(diff)
    label.TextColor3 = verdict == "WIN" and Color3.fromRGB(120, 225, 170)
        or verdict == "LOSE" and Color3.fromRGB(255, 135, 145)
        or Color3.fromRGB(190, 205, 230)
end

function Engine.GetInventory()
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local moduleScript = modules and modules:FindFirstChild("InventoryModule")
    if not moduleScript then return {}, "InventoryModule missing" end
    local ok, module = pcall(require, moduleScript)
    if not ok or type(module) ~= "table" then return {}, "InventoryModule require failed" end
    local data = type(module.MyInventory)=="table" and module.MyInventory.Data or nil
    if type(data) ~= "table" then return {}, "MyInventory.Data missing" end

    local result, total, known, unknown = {}, 0, 0, 0
    local function scanNode(node, kind)
        if type(node) ~= "table" then return end
        local lookup = kind == "Pet" and dbPets or dbItems
        for itemKey, record in pairs(node) do
            if type(record) == "table" then
                local item = lookup[itemKey] or lookup[tostring(itemKey)]
                if not item and tonumber(itemKey) then item = lookup[tonumber(itemKey)] end
                local direct = values[(kind == "Pet" and "Pet:" or "Item:") .. tostring(itemKey)]
                local hasRecordFields = record.Amount ~= nil or record.amount ~= nil
                    or record.Quantity ~= nil or record.Frame ~= nil
                    or record.ItemName ~= nil or record.Name ~= nil
                local hasNestedTables = false
                for _, child in pairs(record) do
                    if type(child) == "table" then hasNestedTables = true break end
                end
                if hasRecordFields or ((item or type(direct) == "table") and not hasNestedTables) then
                    local name = item and displayName(kind, item)
                        or (type(direct) == "table" and direct.name)
                        or clean(record.ItemName or record.DisplayName or record.Name or itemKey)
                    if name == "" then name = "Unknown item (" .. tostring(itemKey) .. ")" end
                    local quantity = parseQuantity(record.Amount or record.amount or record.Quantity or 1)
                    local value, tier, meta
                    if type(direct) == "table" then
                        value, tier, meta = direct.value, direct.tier, direct
                    else
                        value, tier, meta = Engine.GetValueByName(name)
                    end
                    if typeof(record.Frame) == "Instance" and record.Frame:IsA("GuiObject") then
                        applyValueBadge(record.Frame, value, quantity, tier)
                    end
                    result[#result+1] = {
                        itemName=name, qty=quantity, value=value, tier=tier,
                        category=meta and meta.category, unknown=not value
                    }
                    total = total + ((tonumber(value) or 0) * quantity)
                    if value then known=known+quantity else unknown=unknown+quantity end
                else
                    scanNode(record, kind)
                end
            end
        end
    end
    scanNode(data.Weapons, "Item")
    scanNode(data.Pets, "Pet")
    table.sort(result, function(a, b)
        if a.itemName ~= b.itemName then return a.itemName < b.itemName end
        return a.qty < b.qty
    end)
    state.inventory = {items=result, total=total, known=known, unknown=unknown, count=known+unknown}
    return result
end

-- MM2's own ViewProfileModule calls this RemoteFunction to build another
-- player's visible profile inventory. Use that same public in-game profile
-- path; do not inspect arbitrary client/server state or guess hidden items.
local PLAYER_INVENTORY_CACHE_SECONDS = 30
local PLAYER_INVENTORY_RETRY_SECONDS = 25

local function resolveProfileTarget(target)
    if typeof(target) == "Instance" and target:IsA("Player") then
        return target
    end
    if type(target) == "string" then
        return Players:FindFirstChild(target)
    end
    return nil
end

local function getPlayerCacheKey(targetPlayer)
    return tostring(targetPlayer.UserId or targetPlayer.Name)
end

function Engine.GetCachedPlayerInventory(target)
    local targetPlayer = resolveProfileTarget(target)
    if not targetPlayer then return nil end
    return playerInventoryCache[getPlayerCacheKey(targetPlayer)]
end

function Engine.GetPlayerInventoryError(target)
    local targetPlayer = resolveProfileTarget(target)
    if not targetPlayer then return "Player not found" end
    local entry = playerInventoryErrors[getPlayerCacheKey(targetPlayer)]
    if entry then return entry.message end
    if not state.priceCoverageComplete then return "Supreme Values categories are incomplete" end
    return nil
end

local function resolveProfileDatabaseItem(lookup, kind, rawId)
    local id = tostring(rawId)
    local item = lookup[rawId] or lookup[id]
    if not item and tonumber(id) then item = lookup[tonumber(id)] end
    if item then return item, id end

    -- Some profile payloads use the display name where Database.Sync uses an
    -- internal key. Resolve only a unique database match; never guess between
    -- same-named normal/Chroma variants.
    local wanted = norm(id)
    local found, foundId
    if wanted ~= "" then
        for dbId, candidate in pairs(lookup) do
            if type(candidate) == "table" then
                local names = {}
                local function addCandidateName(candidateName)
                    if candidateName ~= nil and clean(candidateName) ~= "" then
                        names[#names+1] = candidateName
                    end
                end
                addCandidateName(kind == "Pet" and candidate.Name or candidate.ItemName)
                addCandidateName(candidate.Name)
                addCandidateName(displayName(kind, candidate))
                local matches = false
                for _, candidateName in ipairs(names) do
                    if norm(candidateName) == wanted then
                        matches = true
                        break
                    end
                end
                if matches then
                    if found and tostring(foundId) ~= tostring(dbId) then
                        return nil, id -- ambiguous database identity
                    end
                    found, foundId = candidate, dbId
                end
            end
        end
    end
    return found, foundId and tostring(foundId) or id
end

local function resolveProfileValue(kind, id, item)
    local prefix = kind == "Pet" and "Pet:" or "Item:"
    local direct = values[prefix .. tostring(id)]
    if type(direct) == "table" then
        return tonumber(direct.value) or 0, direct.tier, direct, true
    end

    local imageAmbiguous = false
    if item then
        local image = assetId(item.Image or item.ImageId or item.ImageID)
        if image then
            local chromaFlag = item.Chroma
            local rarity = clean(item.Rarity):lower()
            local chroma = chromaFlag == true or tostring(chromaFlag):lower() == "true"
                or tostring(chromaFlag) == "1" or rarity == "chroma"
            local imageEntry = byImage[image .. "|" .. tostring(chroma)]
            if type(imageEntry) == "table" then
                return tonumber(imageEntry.value) or 0, imageEntry.tier, imageEntry, true
            elseif imageEntry == false then
                imageAmbiguous = true -- continue to the stronger name/ID match
            end
        end
    end

    local names, seen = {}, {}
    local function addName(candidate)
        if candidate == nil then return end
        local name = clean(candidate)
        local key = norm(name)
        if name ~= "" and key ~= "" and not seen[key] then
            seen[key] = true
            names[#names+1] = name
        end
    end
    if item then
        addName(displayName(kind, item))
        addName(kind == "Pet" and item.Name or item.ItemName)
        addName(item.Name)
        if kind ~= "Pet" then
            local base = clean(item.ItemName or item.Name)
            local itemType = clean(item.ItemType)
            if itemType ~= "" then addName(base .. " " .. itemType) end
            local rarity = clean(item.Rarity):lower()
            local chroma = item.Chroma == true or tostring(item.Chroma):lower() == "true"
                or tostring(item.Chroma) == "1" or rarity == "chroma"
            if chroma then addName("Chroma " .. base) end
        end
    end
    addName(id)

    local ambiguous = imageAmbiguous
    for _, name in ipairs(names) do
        local value, tier, meta = Engine.GetValueByName(name)
        if type(meta) == "table" or value ~= nil then
            return tonumber(value) or 0, tier, meta, true
        end
        local directName = byName[norm(name)]
        local baseName = splitName(name)
        local baseEntry = byName[norm(baseName)]
        if directName == false or baseEntry == false then ambiguous = true end
    end
    -- A real MM2 database record absent from a complete Supreme category has
    -- no numeric listing and contributes zero. Ambiguous names are NOT zero:
    -- they remain unresolved until the exact ID/image mapping is fixed.
    if item and not ambiguous then return 0, nil, nil, true end
    return nil, nil, nil, false
end

local function addProfileInventoryItem(resultByName, kind, itemId, rawAmount, itemHint)
    local lookup = kind == "Pet" and dbPets or dbItems
    local item, resolvedId = resolveProfileDatabaseItem(lookup, kind, itemId)
    if not item and type(itemHint) == "table" then item = itemHint end
    local id = resolvedId or tostring(itemId)
    local amount = tonumber(rawAmount)
    if amount == nil and type(rawAmount) == "table" then
        amount = tonumber(rawAmount.Amount or rawAmount.amount
            or rawAmount.Quantity or rawAmount.quantity or rawAmount.Count or rawAmount.count)
    end
    if amount == nil then amount = 1 end
    if amount <= 0 then return end
    amount = math.max(1, math.floor(amount))

    local value, tier, meta, recognized = resolveProfileValue(kind, id, item)
    local name = (meta and meta.name) or (item and displayName(kind, item))
        or clean(itemId)
    if name == "" then name = "Unknown item (" .. tostring(itemId) .. ")" end

    -- Aggregate by canonical MM2 database ID. Duplicate stacks and separate
    -- profile sections for the same item are merged exactly once by quantity.
    local key = (kind == "Pet" and "Pet:" or "Item:") .. tostring(id)
    local existing = resultByName[key]
    if existing then
        existing.qty = existing.qty + amount
        if existing.unknown and recognized then
            existing.value, existing.tier, existing.category = value or 0, tier, meta and meta.category
            existing.unknown = false
        end
    else
        resultByName[key] = {
            itemName=name, qty=amount, value=recognized and (value or 0) or nil,
            tier=tier, category=meta and meta.category, unknown=not recognized,
            itemId=tostring(id), kind=kind
        }
    end
end

local function buildPlayerInventory(profile)
    if type(profile) ~= "table" or type(profile.Weapons) ~= "table"
        or type(profile.Weapons.Owned) ~= "table" then
        return nil, "MM2 returned an unexpected profile inventory format"
    end

    local aggregated = {}
    for itemId, amount in pairs(profile.Weapons.Owned) do
        addProfileInventoryItem(aggregated, "Item", itemId, amount)
    end
    if type(profile.Pets) == "table" and type(profile.Pets.Owned) == "table" then
        for itemId, amount in pairs(profile.Pets.Owned) do
            addProfileInventoryItem(aggregated, "Pet", itemId, amount)
        end
    end

    -- Unique/Evolution weapons are returned separately by MM2's profile API.
    if type(profile.Uniques) == "table" then
        for _, unique in pairs(profile.Uniques) do
            if type(unique) == "table" then
                local item, resolvedId
                if unique.BaseItem ~= nil then
                    item, resolvedId = resolveProfileDatabaseItem(dbItems, "Item", unique.BaseItem)
                end
                local itemId = resolvedId or unique.BaseItem
                if unique.EvoEquipped and item and type(item.Evo) == "table" then
                    local xp = tonumber(unique.XP) or 0
                    local stage = 1
                    for i = 2, math.min(4, #item.Evo) do
                        local required = tonumber(item.Evo[i] and item.Evo[i].XPRequired)
                        if required and xp >= required then stage = i end
                    end
                    local evo = item.Evo[stage]
                    if type(evo) == "table" and evo.ItemName then itemId = evo.ItemName end
                end
                if itemId ~= nil then
                    addProfileInventoryItem(aggregated, "Item", itemId, 1)
                end
            end
        end
    end

    local items, total, known, unknown = {}, 0, 0, 0
    for _, entry in pairs(aggregated) do
        items[#items+1] = entry
        if not entry.unknown then
            total = total + (tonumber(entry.value) or 0) * entry.qty
            known = known + entry.qty
        else
            unknown = unknown + entry.qty
        end
    end
    table.sort(items, function(a, b)
        if a.itemName ~= b.itemName then return a.itemName < b.itemName end
        return a.qty < b.qty
    end)
    return {
        items=items, total=total, known=known, unknown=unknown,
        count=known+unknown, status=unknown > 0 and "partial" or "ready"
    }
end

local function buildPlayerInventoryFromNative(generatedInventory)
    if type(generatedInventory) ~= "table" or type(generatedInventory.Data) ~= "table"
        or type(generatedInventory.Data.Weapons) ~= "table" then
        return nil, "MM2 native profile inventory has an unexpected format"
    end

    local aggregated = {}
    local function scanSections(sections, kind)
        if type(sections) ~= "table" then return end
        for _, section in pairs(sections) do
            if type(section) == "table" then
                for itemKey, itemData in pairs(section) do
                    if type(itemData) == "table" then
                        local itemId = itemData.DataID or itemKey
                        local quantity = itemData.Amount or itemData.amount or 1
                        addProfileInventoryItem(aggregated, kind, itemId, quantity, itemData)
                    end
                end
            end
        end
    end

    -- This is the exact inventory table MM2's ViewProfileModule creates for
    -- its own profile UI. It already contains stack Amounts and resolved Evo
    -- stages, so don't separately add the raw Uniques list a second time.
    scanSections(generatedInventory.Data.Weapons, "Item")
    scanSections(generatedInventory.Data.Pets, "Pet")

    local items, total, known, unknown = {}, 0, 0, 0
    for _, entry in pairs(aggregated) do
        items[#items+1] = entry
        if not entry.unknown then
            total = total + (tonumber(entry.value) or 0) * entry.qty
            known = known + entry.qty
        else
            unknown = unknown + entry.qty
        end
    end
    table.sort(items, function(a, b)
        if a.itemName ~= b.itemName then return a.itemName < b.itemName end
        return a.qty < b.qty
    end)
    return {
        items=items, total=total, known=known, unknown=unknown,
        count=known+unknown, status=unknown > 0 and "partial" or "ready",
        source="MM2 ViewProfileModule"
    }
end

local function getNativeViewProfileInventory(targetPlayer)
    if not targetPlayer then return nil end
    if not viewProfileModuleCache then
        local modules = ReplicatedStorage:FindFirstChild("Modules")
        local moduleScript = modules and modules:FindFirstChild("ViewProfileModule")
        if moduleScript and moduleScript:IsA("ModuleScript") then
            local ok, module = pcall(require, moduleScript)
            if ok and type(module) == "table" then
                viewProfileModuleCache = module
            end
        end
    end
    local module = viewProfileModuleCache
    local inventories = module and module.PlayerInventories
    local generated = type(inventories) == "table" and inventories[targetPlayer.Name] or nil
    if type(generated) == "table" and type(generated.Data) == "table" then
        return generated
    end
    return nil
end

local function recalculatePlayerInventoryTotal(inventory)
    if type(inventory) ~= "table" then return end
    local rawTotal, selectedTotal = 0, 0
    for _, item in ipairs(inventory.items or {}) do
        local value = tonumber(item.value)
        if not item.unknown then
            local quantity = math.max(1, tonumber(item.qty) or 1)
            local knownValue = math.max(0, value or 0)
            rawTotal = rawTotal + knownValue * quantity
            local selectedValue = knownValue
            if state.valueMode == "Rarity Weighted" and knownValue > 0 then
                local rarity = item.category == "chromas" and "Chroma" or RARITY[item.category]
                selectedValue = knownValue * (1 + (RARITY_BOOST[rarity] or 0))
            end
            selectedTotal = selectedTotal + selectedValue * quantity
        end
    end
    inventory.supremeTotal = rawTotal
    inventory.total = selectedTotal
    inventory.valueMode = state.valueMode
end

function Engine.GetPlayerInventory(target, force)
    if stopped then return nil, "engine stopped" end
    if state.status ~= "ready" then return nil, "Supreme Values are not ready" end
    if not state.priceCoverageComplete then
        return nil, "Supreme Values categories are incomplete; waiting for a full refresh"
    end
    local targetPlayer = resolveProfileTarget(target)
    if not targetPlayer then return nil, "player not found in this server" end

    local cacheKey = getPlayerCacheKey(targetPlayer)
    local now = os.clock()

    -- When the user has opened this player's official MM2 profile, consume
    -- the exact inventory object MM2 already generated for that screen.
    -- This includes the same stack amounts and equipped Evolution stage.
    local nativeProfile = getNativeViewProfileInventory(targetPlayer)
    if nativeProfile then
        local nativeOk, nativeInventory, nativeError = pcall(buildPlayerInventoryFromNative, nativeProfile)
        if nativeOk and nativeInventory then
            recalculatePlayerInventoryTotal(nativeInventory)
            nativeInventory.cachedAt = now
            nativeInventory.fetchedAt = os.time()
            nativeInventory.playerName = targetPlayer.Name
            nativeInventory.userId = targetPlayer.UserId
            playerInventoryCache[cacheKey] = nativeInventory
            playerInventoryErrors[cacheKey] = nil
            return nativeInventory
        elseif not nativeOk or nativeError then
            playerInventoryErrors[cacheKey] = {
                message="MM2 profile inventory parse failed: " .. tostring(nativeError or nativeInventory),
                at=now
            }
        end
    end

    local cached = playerInventoryCache[cacheKey]
    if not force and cached and now - (cached.cachedAt or 0) < PLAYER_INVENTORY_CACHE_SECONDS then
        return cached
    end

    -- The local player's inventory is already available through the existing
    -- inventory reader, so do not spend a profile RemoteFunction request on it.
    if targetPlayer == player then
        local ok, ownItems = pcall(Engine.GetInventory)
        if ok and type(ownItems) == "table" and type(state.inventory) == "table" then
            local own = {
                items=ownItems, total=state.inventory.total or 0,
                known=state.inventory.known or 0, unknown=state.inventory.unknown or 0,
                count=state.inventory.count or #ownItems,
                status=(state.inventory.unknown or 0) > 0 and "partial" or "ready"
            }
            recalculatePlayerInventoryTotal(own)
            own.cachedAt, own.fetchedAt = now, os.time()
            own.playerName, own.userId = targetPlayer.Name, targetPlayer.UserId
            playerInventoryCache[cacheKey] = own
            return own
        end
    end

    if playerInventoryBusy[cacheKey] then
        local started = os.clock()
        while playerInventoryBusy[cacheKey] and os.clock() - started < 12 do
            task.wait(0.1)
        end
        cached = playerInventoryCache[cacheKey]
        if cached then return cached end
        return nil, "profile scan already in progress"
    end
    if not force and playerInventoryLastAttempt[cacheKey]
        and now - playerInventoryLastAttempt[cacheKey] < PLAYER_INVENTORY_RETRY_SECONDS then
        if cached then return cached, "stale cache" end
        return nil, "profile scan cooldown"
    end

    playerInventoryBusy[cacheKey] = true
    playerInventoryLastAttempt[cacheKey] = now
    local callOk, profileOrError = pcall(function()
        local remotes = ReplicatedStorage:FindFirstChild("Remotes")
        local extras = remotes and remotes:FindFirstChild("Extras")
        local remote = extras and extras:FindFirstChild("GetFullInventory")
        if not remote or not remote:IsA("RemoteFunction") then
            error("MM2 Extras.GetFullInventory RemoteFunction missing")
        end
        -- This is the same argument used by MM2's own ViewProfileModule.
        return remote:InvokeServer(targetPlayer.Name)
    end)

    if not callOk then
        playerInventoryBusy[cacheKey] = nil
        local message = "profile inventory request failed: " .. tostring(profileOrError)
        playerInventoryErrors[cacheKey] = {message=message, at=os.clock()}
        return cached, message
    end
    if stopped then
        playerInventoryBusy[cacheKey] = nil
        return nil, "engine stopped"
    end
    if not targetPlayer.Parent then
        playerInventoryBusy[cacheKey] = nil
        return cached, "player left the server"
    end

    local buildOk, inventoryOrError, buildError = pcall(buildPlayerInventory, profileOrError)
    if not buildOk then
        playerInventoryBusy[cacheKey] = nil
        local message = "profile inventory parser failed: " .. tostring(inventoryOrError)
        playerInventoryErrors[cacheKey] = {message=message, at=os.clock()}
        return cached, message
    end
    if not inventoryOrError then
        playerInventoryBusy[cacheKey] = nil
        playerInventoryErrors[cacheKey] = {message=buildError or "profile inventory unavailable", at=os.clock()}
        return cached, buildError or "profile inventory unavailable"
    end

    recalculatePlayerInventoryTotal(inventoryOrError)
    inventoryOrError.cachedAt = os.clock()
    inventoryOrError.fetchedAt = os.time()
    inventoryOrError.playerName = targetPlayer.Name
    inventoryOrError.userId = targetPlayer.UserId
    playerInventoryCache[cacheKey] = inventoryOrError
    playerInventoryErrors[cacheKey] = nil
    playerInventoryBusy[cacheKey] = nil
    return inventoryOrError
end

local function isVisible(object)
    local current = object
    while current and current:IsA("GuiObject") do
        if not current.Visible then return false end
        current = current.Parent
    end
    if current and current:IsA("ScreenGui") then return current.Enabled end
    return current ~= nil
end
local function findTradeGui()
    local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
    if not playerGui then return nil end
    for _, guiName in ipairs({"TradeGUI", "TradeGUI_Phone"}) do
        local screen = playerGui:FindFirstChild(guiName)
        if screen and screen:IsA("ScreenGui") and screen.Enabled then
            local container = screen:FindFirstChild("Container")
            local trade = container and container:FindFirstChild("Trade")
            if trade and isVisible(trade) then return screen, container, trade end
            local yourOffer = screen:FindFirstChild("YourOffer", true)
            local theirOffer = screen:FindFirstChild("TheirOffer", true)
            if yourOffer or theirOffer then return screen, container or screen, screen end
        end
    end
    return nil
end
local function readTile(tile)
    local nameNode = tile:FindFirstChild("ItemName")
    local label = nameNode and (nameNode:FindFirstChild("Label", true) or nameNode)
    local name = label and (label:IsA("TextLabel") or label:IsA("TextButton")) and clean(label.Text) or ""
    if name == "" or name:find("^Loading") then name = nil end
    local container = tile:FindFirstChild("Container")
    local amountNode = container and container:FindFirstChild("Amount", true)
    local quantity = amountNode and parseQuantity(amountNode.Text) or 1
    return name, quantity
end
function Engine.RefreshInventoryTiles()
    if stopped then return 0 end
    local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
    if not playerGui then return 0 end
    local seen, updated = {}, 0
    for _, tile in ipairs(playerGui:GetDescendants()) do
        if tile:IsA("GuiObject") and not seen[tile] then
            local container = tile:FindFirstChild("Container")
            local icon = container and container:FindFirstChild("Icon")
            if icon and (icon:IsA("ImageLabel") or icon:IsA("ImageButton")) then
                local current, inInventory, inTrade = tile, false, false
                while current and current ~= playerGui do
                    local name = tostring(current.Name):lower()
                    if name:find("trade", 1, true) then inTrade = true break end
                    if name:find("inventory", 1, true) or name:find("itemgrid", 1, true) or name:find("viewprofile", 1, true) then
                        inInventory = true
                    end
                    current = current.Parent
                end
                if inInventory and not inTrade and isVisible(tile) then
                    seen[tile] = true
                    local name, quantity = readTile(tile)
                    local value, tier = Engine.GetValueByTile(tile, name)
                    applyValueBadge(tile, value, quantity, tier)
                    updated = updated + 1
                end
            end
        end
    end
    return updated
end

local function scanOffer(offer)
    local container = offer and offer:FindFirstChild("Container")
    if not container then return {}, 0, 0, 0 end
    local tiles, seen = {}, {}
    local function addTile(tile)
        if not tile or tile == container or seen[tile] or not tile:IsA("GuiObject") then return end
        local cardContainer = tile:FindFirstChild("Container")
        local icon = cardContainer and cardContainer:FindFirstChild("Icon")
        if not icon or not (icon:IsA("ImageLabel") or icon:IsA("ImageButton")) then return end
        seen[tile] = true
        tiles[#tiles+1] = tile
    end
    for _, child in ipairs(container:GetChildren()) do addTile(child) end
    for _, node in ipairs(container:GetDescendants()) do
        if node:IsA("ImageLabel") or node:IsA("ImageButton") then
            local current = node
            while current and current ~= container do
                if current:IsA("GuiObject") then
                    local cardContainer = current:FindFirstChild("Container")
                    local icon = cardContainer and cardContainer:FindFirstChild("Icon")
                    if icon and (icon:IsA("ImageLabel") or icon:IsA("ImageButton")) then
                        addTile(current)
                        break
                    end
                end
                current = current.Parent
            end
        end
    end
    local items, total, known, count = {}, 0, 0, 0
    for _, tile in ipairs(tiles) do
        if not tile.Parent or not isVisible(tile) then continue end
        local name, quantity = readTile(tile)
        local iconContainer = tile:FindFirstChild("Container")
        local icon = iconContainer and iconContainer:FindFirstChild("Icon")
        if not name and not icon then continue end
        local value, tier, meta = Engine.GetValueByTile(tile, name)
        applyValueBadge(tile, value, quantity, tier)
        local itemName = (meta and meta.name) or name or "Unknown item"
        items[#items+1] = {name=itemName, qty=quantity, value=value, tier=tier, category=meta and meta.category}
        count = count + quantity
        if value then
            local calculationValue = value
            if state.valueMode == "Rarity Weighted" then
                local rarity = meta and (meta.category == "chromas" and "Chroma" or RARITY[meta.category])
                calculationValue = value * (1 + (RARITY_BOOST[rarity] or 0))
            end
            total = total + calculationValue * quantity
            known = known + quantity
        end
    end
    return items, total, known, count
end

function Engine.GetTrade()
    local screen, container, trade = findTradeGui()
    if not screen then state.trade=nil return nil, "No active trade" end
    local yours = trade:FindFirstChild("YourOffer", true)
    local theirs = trade:FindFirstChild("TheirOffer", true)
    if not yours and container then yours = container:FindFirstChild("YourOffer", true) end
    if not theirs and container then theirs = container:FindFirstChild("TheirOffer", true) end
    if not yours or not theirs then state.trade=nil return nil, "Trade offers not found" end
    local mine, mineTotal, mineKnown, mineCount = scanOffer(yours)
    local theirItems, theirTotal, theirKnown, theirCount = scanOffer(theirs)
    state.trade = {
        mine=mine, theirs=theirItems, mineTotal=mineTotal, theirTotal=theirTotal,
        mineKnown=mineKnown, theirKnown=theirKnown, mineCount=mineCount, theirCount=theirCount
    }
    updateTradeSummary(trade:IsA("GuiObject") and trade or container, state.trade)
    return state.trade
end

function Engine.SetFairPercent(value)
    local percent = tonumber(value)
    if not percent then return false end
    state.fairPercent = math.clamp(percent, 0, 15)
    return true
end
function Engine.SetValuationSystem(value)
    if value ~= "Pure Value" and value ~= "Rarity Weighted" and value ~= "Supreme Values" then
        return false
    end
    state.valueMode = value
    for _, inventory in pairs(playerInventoryCache) do
        recalculatePlayerInventoryTotal(inventory)
    end
    return true
end
function Engine.GetStatus()
    local copy={}
    for k,v in pairs(state) do copy[k]=v end
    return copy
end
function Engine.SelfTest()
    assert(parseNumber("4,600") == 4600, "comma-separated value parsing failed")
    assert(parseNumber("0.025") == 0.025, "fractional value parsing failed")
    assert(parseNumber("1.5K") == 1500 and parseNumber("2M") == 2000000,
        "K/M value suffix parsing failed")
    assert(parseQuantity("× 3") == 3 and parseQuantity("×3") == 3 and parseQuantity("3×") == 3,
        "multiplication-sign stack parsing failed")
    assert(parseQuantity("x2") == 2 and parseQuantity("4x") == 4 and parseQuantity("x 5") == 5,
        "stack prefix/suffix parsing failed")
    assert(parseQuantity("0") == 1 and parseQuantity("-2") == 1, "invalid stack quantity fallback failed")
    local base, kind, year = splitName("Swirly Gun (2021)")
    assert(base == "Swirly" and kind == "Gun" and year == "2021", "weapon variant parsing failed")
    assert(assetId("rbxassetid://123456789") == "123456789", "asset ID parsing failed")
    assert(displayName("Item", {ItemName="Seer", Rarity="Chroma"}) == "Chroma Seer",
        "Chroma rarity display-name normalization failed")
    local fixtureItems = {}
    local fixtureHtml = [=[<div class="itemcolumn"><div class="itemhead">MM2TH Fixture Knife</div><span>Value - 123</span><span>Origin - Test</span></div>]=]
    assert(parseCategory("godlies", fixtureHtml, fixtureItems) == 1
        and fixtureItems[1].name == "MM2TH Fixture Knife"
        and fixtureItems[1].value == 123, "Supreme HTML card parser failed")
    local imageFixtureItems = {}
    local imageFixture = [=[<div class="card"><img src="/media/mm2godlies/fixture.png" alt="MM2TH Fixture Gun"><div class="itemhead">MM2TH Fixture Gun</div><span>Value - 321</span></div>]=]
    assert(parseCategory("godlies", imageFixture, imageFixtureItems) == 1
        and imageFixtureItems[1].value == 321, "Supreme image-path card parser failed")
    assert(Engine.SetValuationSystem("Rarity Weighted") and state.valueMode == "Rarity Weighted",
        "valuation mode setter failed")
    assert(Engine.SetValuationSystem("Supreme Values") and state.valueMode == "Supreme Values",
        "valuation mode reset failed")

    -- Verify the same profile parser used by the live player-list scanner,
    -- including duplicate counts, pets, unique items and unknown-value items.
    local savedValues, savedNames, savedItems, savedPets = values, byName, dbItems, dbPets
    local profileTestOk, profileTestError = pcall(function()
        values, byName = {}, {}
        values = {
            ["Item:Seer"]={name="Seer Knife", value=10, category="godlies"},
            ["Pet:Dog"]={name="Dog", value=5, category="pets"}
        }
        dbItems = {
            Seer={ItemName="Seer", ItemType="Knife", Rarity="Godly"},
            CommonKnife={ItemName="Basic", ItemType="Knife", Rarity="Common"}
        }
        dbPets = {
            Dog={Name="Dog", Rarity="Common"}
        }
        local profileInventory, profileError = buildPlayerInventory({
            Weapons={Owned={Seer=2, ["Basic Knife"]=3, CommonKnife=1}},
            Pets={Owned={Dog=3}},
            Uniques={{BaseItem="Seer"}}
        })
        assert(profileInventory and not profileError, "profile inventory fixture did not parse")
        assert(profileInventory.total == 45, "profile duplicate/unique total calculation failed")
        assert(profileInventory.known == 10 and profileInventory.unknown == 0,
            "known zero-value database items were not counted as resolved")
        assert(profileInventory.count == 10 and profileInventory.status == "ready",
            "fully resolved profile was not marked ready")
        assert(#profileInventory.items == 3, "profile ID/name aliases were not merged")
        local nativeProfileInventory, nativeProfileError = buildPlayerInventoryFromNative({
            Data={
                Weapons={
                    Current={
                        Seer={DataID="Seer", Amount=2, ItemName="Seer", ItemType="Knife", Rarity="Godly"},
                        ["Basic Knife"]={DataID="CommonKnife", Amount=4, ItemName="Basic", ItemType="Knife", Rarity="Common"},
                        UniqueSeer={DataID="Seer", Amount=1, ItemName="Seer", ItemType="Knife", Rarity="Godly"}
                    },
                    Classic={}, Christmas={}, Halloween={}
                },
                Pets={Current={Dog={DataID="Dog", Amount=3, Name="Dog", Rarity="Common"}}}
            }
        })
        assert(nativeProfileInventory and not nativeProfileError,
            "MM2 native ViewProfile inventory parser failed")
        assert(nativeProfileInventory.total == 45 and nativeProfileInventory.known == 10
            and nativeProfileInventory.unknown == 0,
            "native profile inventory total/stack aggregation failed")
        assert(#nativeProfileInventory.items == 3,
            "native profile inventory double-counted or failed to merge item IDs")
        local partialInventory = buildPlayerInventory({
            Weapons={Owned={Seer=2, Mystery=2}},
            Pets={Owned={Dog=3}}
        })
        assert(partialInventory and partialInventory.known == 5 and partialInventory.unknown == 2,
            "truly unresolved profile item detection failed")
        assert(partialInventory.status == "partial",
            "unresolved profile item status failed")
        local savedMode = state.valueMode
        state.valueMode = "Rarity Weighted"
        recalculatePlayerInventoryTotal(profileInventory)
        assert(math.abs(profileInventory.total - 46.2) < 0.000001,
            "profile total did not follow Trade Checker rarity weighting")
        state.valueMode = savedMode
        recalculatePlayerInventoryTotal(profileInventory)
        assert(profileInventory.total == 45,
            "profile total did not return to Supreme Values after mode reset")
    end)
    values, byName, dbItems, dbPets = savedValues, savedNames, savedItems, savedPets
    assert(profileTestOk, "profile inventory self-test failed: " .. tostring(profileTestError))
    return true
end
local selfTestOk, selfTestError = pcall(Engine.SelfTest)
state.selfTestStatus = selfTestOk and "passed" or ("failed: " .. tostring(selfTestError))

function Engine.Stop()
    stopped = true
    for key in pairs(playerInventoryCache) do playerInventoryCache[key] = nil end
    for key in pairs(playerInventoryBusy) do playerInventoryBusy[key] = nil end
    for key in pairs(playerInventoryLastAttempt) do playerInventoryLastAttempt[key] = nil end
    for key in pairs(playerInventoryErrors) do playerInventoryErrors[key] = nil end
    local playerGui = player and player:FindFirstChildOfClass("PlayerGui")
    if playerGui then
        for _, node in ipairs(playerGui:GetDescendants()) do
            if node.Name == "__MM2TH_LiveValueBadge" or node.Name == "__MM2TH_LiveTradeSummary" or node.Name == "__MM2TH_PlayerTotal" or node.Name == "__MM2TH_ProfileTotal" then
                pcall(function() node:Destroy() end)
            end
        end
    end
end

return Engine
