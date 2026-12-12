local frame = CreateFrame("Frame")
local samples, elapsed, slot
local function report(key, r)
    print(("iGameMeter %s: %.1f FPS | 1%% low %.1f | p99 %.1f ms | >33 ms: %d"):format(
        key, r.fps, r.low, r.p99, r.slow))
end

local function finish()
    frame:SetScript("OnUpdate", nil)
    table.sort(samples)
    local n, total, slow = #samples, 0, 0
    local count = math.ceil(n / 100)
    for i = n - count + 1, n do total = total + samples[i] end
    for i = n, 1, -1 do
        if samples[i] <= 0.033 then break end
        slow = slow + 1
    end
    local result = { fps = n / elapsed, low = count / total,
        p99 = samples[math.ceil(0.99 * n)] * 1000, slow = slow }
    iGameMeterResults[slot] = result
    report(slot, result)
    samples, slot = nil, nil
end

local function sample(_, delta)
    if delta <= 0 then return end
    elapsed = elapsed + delta
    samples[#samples + 1] = delta
    if elapsed >= 60 then finish() end
end

-- Each column preserves the slowest UI frame in a 100 ms window.
local graph
local function toggleGraph()
    if graph then
        if graph:IsShown() then graph:Hide() else graph:Show() end
        return
    end
    graph = CreateFrame("Frame", nil, UIParent)
    graph:SetSize(260, 96)
    graph:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 18, -140)
    local bg = graph:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.02, 0.03, 0.07, 0.86)
    local label = graph:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", 10, -6)
    local bars, buffer, cursor, duration, peak = {}, {}, 0, 0, 0
    for i = 1, 120 do
        local bar = graph:CreateTexture(nil, "ARTWORK")
        bar:SetPoint("BOTTOMLEFT", 10 + (i-1)*2, 8)
        bar:SetWidth(2)
        bars[i], buffer[i] = bar, 0
    end
    local guide = graph:CreateTexture(nil, "OVERLAY")
    guide:SetColorTexture(1, 1, 1, 0.85)
    guide:SetPoint("BOTTOMLEFT", 10, 8 + 1000/60)
    guide:SetSize(240, 1)
    graph:SetScript("OnUpdate", function(_, dt)
        duration, peak = duration + dt, math.max(peak, dt * 1000)
        if duration < 0.1 then return end
        cursor = cursor % 120 + 1
        buffer[cursor] = peak
        label:SetText(("Peak %.1f ms   |   guide 16.67 ms"):format(peak))
        for i, bar in ipairs(bars) do
            local ms = buffer[(cursor+i-1)%120+1]
            bar:SetHeight(math.max(0.1, math.min(66, ms)))
            if ms > 33.33 then bar:SetColorTexture(1, 0.28, 0.26)
            elseif ms > 18 then bar:SetColorTexture(1, 0.72, 0.18)
            else bar:SetColorTexture(0.26, 0.84, 0.9) end
        end
        duration, peak = 0, 0
    end)
end

SLASH_IGAMEMETER1 = "/igm"
SlashCmdList.IGAMEMETER = function(input)
    local key = input:lower():match("^%s*(%S*)")
    iGameMeterResults = iGameMeterResults or {}
    if key == "graph" then
        toggleGraph()
    elseif key == "stop" then
        frame:SetScript("OnUpdate", nil)
        samples, slot = nil, nil
        print("iGameMeter stopped.")
    elseif slot then
        print(("Sample %s: %.0f seconds left. /igm stop to cancel."):format(slot, 60 - elapsed))
    elseif key == "a" or key == "b" then
        samples, elapsed, slot = {}, 0, key
        print("iGameMeter: starting sample " .. key .. " (60 seconds).")
        frame:SetScript("OnUpdate", sample)
    else
        for _, name in ipairs({"a","b"}) do
            if iGameMeterResults[name] then report(name, iGameMeterResults[name]) end
        end
        print("Use /igm a or /igm b for a 60-second test.")
    end
end
