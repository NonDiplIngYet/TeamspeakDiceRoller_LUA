local Statistics = {}

local startedAt = os.time()
local scopes = {}

local function sortedKeys(tableValue)
    local keys = {}
    for key in pairs(tableValue) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function newCounters()
    return {
        rollCommands = 0,
        individualDice = 0,
        successes = 0,
        failures = 0,
        criticalSuccesses = 0,
        criticalFailures = 0,
        partialSuccesses = 0,
        dice = {},
        systems = {},
    }
end

local function ensurePlayer(scope, uid, name)
    uid = uid or "unknown"
    local player = scope.players[uid]
    if not player then
        player = newCounters()
        scope.players[uid] = player
    end
    if name and name ~= "" then
        player.name = name
    end
    return player
end

local function addDice(counter, sides, values)
    for i = 1, #values do
        local value = values[i]
        local die = counter.dice[sides]
        if not die then
            die = {
                count = 0,
                sum = 0,
                minimum = nil,
                maximum = nil,
            }
            counter.dice[sides] = die
        end
        die.count = die.count + 1
        die.sum = die.sum + value
        if die.minimum == nil or value < die.minimum then die.minimum = value end
        if die.maximum == nil or value > die.maximum then die.maximum = value end
        counter.individualDice = counter.individualDice + 1
    end
end

local function addOutcome(counter, outcome)
    if not outcome then return end
    if outcome.success == true then
        counter.successes = counter.successes + 1
    elseif outcome.success == false then
        counter.failures = counter.failures + 1
    end
    if outcome.criticalSuccess then counter.criticalSuccesses = counter.criticalSuccesses + 1 end
    if outcome.criticalFailure then counter.criticalFailures = counter.criticalFailures + 1 end
    if outcome.partialSuccess then counter.partialSuccesses = counter.partialSuccesses + 1 end
end

local function ensureScope(scopeIdentity)
    if not scopes[scopeIdentity] then
        scopes[scopeIdentity] = newCounters()
        scopes[scopeIdentity].players = {}
    end
    return scopes[scopeIdentity]
end

local function commit(record)
    if not record or not record.context or not record.context.scopeIdentity then return end
    if record.context.chatType ~= "channel" and record.context.chatType ~= "private" then return end
    if not record.userUID or record.userUID == "" then return end
    if not record.dice or #record.dice == 0 then return end

    local scope = ensureScope(record.context.scopeIdentity)
    local player = ensurePlayer(scope, record.userUID, record.userName)

    scope.rollCommands = scope.rollCommands + 1
    player.rollCommands = player.rollCommands + 1

    local grouped = {}
    for i = 1, #record.dice do
        local die = record.dice[i]
        if die and die.sides and die.value then
            local sides = tonumber(die.sides)
            local value = tonumber(die.value)
            if sides and sides > 0 and value then
                if not grouped[sides] then grouped[sides] = {} end
                grouped[sides][#grouped[sides] + 1] = value
            end
        end
    end
    for sides in pairs(grouped) do
        local values = grouped[sides]
        addDice(scope, sides, values)
        addDice(player, sides, values)
    end

    local system = record.system or "generic"
    scope.systems[system] = (scope.systems[system] or 0) + 1
    player.systems[system] = (player.systems[system] or 0) + 1

    if record.outcomes then
        for i = 1, #record.outcomes do
            addOutcome(scope, record.outcomes[i])
            addOutcome(player, record.outcomes[i])
        end
    elseif record.outcome then
        addOutcome(scope, record.outcome)
        addOutcome(player, record.outcome)
    end
end

local systemNames = {
    dsa4 = "DSA 4.1",
    sr5 = "Shadowrun 5",
    coc = "Call of Cthulhu",
    kat = "KatharSys / Degenesis",
    bitd = "Blades in the Dark",
    pbta = "Powered by the Apocalypse",
    generic = "Generic",
}

local function formatPercent(successes, failures)
    local denominator = successes + failures
    if denominator == 0 then return "N/A" end
    return string.format("%.1f %%", successes * 100 / denominator)
end

local function formatDuration(seconds)
    local duration = math.max(0, math.floor(seconds))
    local hours = math.floor(duration / 3600)
    local minutes = math.floor((duration % 3600) / 60)
    if hours > 0 then
        return hours .. " Stunden, " .. minutes .. " Minuten"
    end
    return minutes .. " Minuten"
end

local function formatDice(counter)
    local result = ""
    local sides = {}
    for size in pairs(counter.dice) do sides[#sides + 1] = tonumber(size) end
    table.sort(sides)
    for i = 1, #sides do
        local size = sides[i]
        local die = counter.dice[size]
        local average = die.sum / die.count
        local expected = (size + 1) / 2
        result = result .. "\n  W" .. size .. ": " .. die.count .. " Würfel"
        result = result .. "\n    Durchschnitt: " .. string.format("%.2f", average)
        result = result .. "\n    Erwartungswert: " .. string.format("%.2f", expected)
        result = result .. "\n    Minimum: " .. tostring(die.minimum)
        result = result .. "\n    Maximum: " .. tostring(die.maximum)
    end
    return result
end

local function formatSystems(counter)
    local entries = {}
    local keys = sortedKeys(counter.systems)
    for i = 1, #keys do
        local key = keys[i]
        entries[#entries + 1] = "  " .. (systemNames[key] or key) .. ": " .. counter.systems[key] .. " Würfe"
    end
    if #entries == 0 then return "  Keine" end
    return table.concat(entries, "\n")
end

local function formatMe(scopeIdentity, uid, name)
    local scope = scopes[scopeIdentity]
    local player = scope and scope.players[uid]
    if not player or player.rollCommands == 0 then
        return "Für dich liegen noch keine Würfelstatistiken vor."
    end

    local text = "=== Persönliche Würfelstatistik ===\n"
    text = text .. "Spieler: " .. (name or player.name or "Unbekannt")
    text = text .. "\n\nWürfe insgesamt: " .. player.rollCommands
    text = text .. "\nEinzelwürfel: " .. player.individualDice
    text = text .. "\n\nProben:"
    text = text .. "\n  Erfolge: " .. player.successes
    text = text .. "\n  Fehlschläge: " .. player.failures
    text = text .. "\n  Erfolgsquote: " .. formatPercent(player.successes, player.failures)
    text = text .. "\n  Kritische Erfolge: " .. player.criticalSuccesses
    text = text .. "\n  Patzer: " .. player.criticalFailures
    text = text .. "\n  Teilerfolge: " .. player.partialSuccesses
    text = text .. "\n\nWürfelstatistik:"
    text = text .. formatDice(player)
    text = text .. "\n\nSpielsysteme:\n" .. formatSystems(player)
    text = text .. "\n\nStatistik seit Addon-Start."
    return text
end

local function formatSession(scopeIdentity)
    local scope = scopes[scopeIdentity]
    if not scope or scope.rollCommands == 0 then
        return "Für diese Session liegen noch keine Würfelstatistiken vor."
    end

    local players = {}
    for uid, player in pairs(scope.players) do
        if player.rollCommands > 0 then
            players[#players + 1] = { uid = uid, player = player }
        end
    end
    table.sort(players, function(a, b)
        if a.player.rollCommands ~= b.player.rollCommands then
            return a.player.rollCommands > b.player.rollCommands
        end
        if a.player.name and b.player.name and a.player.name ~= b.player.name then
            return a.player.name:lower() < b.player.name:lower()
        end
        return a.uid < b.uid
    end)

    local text = "=== Sessionstatistik ==="
    text = text .. "\n\nLaufzeit: " .. formatDuration(os.time() - startedAt)
    text = text .. "\nSpieler: " .. #players
    text = text .. "\nWürfe insgesamt: " .. scope.rollCommands
    text = text .. "\nEinzelwürfel: " .. scope.individualDice
    text = text .. "\n\nProben:"
    text = text .. "\n  Erfolge: " .. scope.successes
    text = text .. "\n  Fehlschläge: " .. scope.failures
    text = text .. "\n  Erfolgsquote: " .. formatPercent(scope.successes, scope.failures)
    text = text .. "\n  Kritische Erfolge: " .. scope.criticalSuccesses
    text = text .. "\n  Patzer: " .. scope.criticalFailures
    text = text .. "\n  Teilerfolge: " .. scope.partialSuccesses
    text = text .. "\n\nWürfelstatistik:" .. formatDice(scope)
    text = text .. "\n\nSpielerübersicht:"
    for i = 1, #players do
        local entry = players[i]
        local player = entry.player
        text = text .. "\n  " .. (player.name or "Unbekannt") .. ": " .. player.rollCommands .. " Würfe"
        text = text .. " | " .. player.individualDice .. " Würfel"
        text = text .. " | " .. player.successes .. " Erfolge"
        text = text .. " | " .. player.failures .. " Fehlschläge"
        text = text .. " | " .. player.criticalSuccesses .. " kritische"
        text = text .. " | " .. player.criticalFailures .. " Patzer"
    end
    text = text .. "\n\nSpielsysteme:\n" .. formatSystems(scope)
    text = text .. "\n\nStatistik seit Addon-Start."
    return text
end

Statistics.commit = commit
Statistics.formatMe = formatMe
Statistics.formatSession = formatSession

return Statistics
