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

SLASH_IGAMEMETER1 = "/igm"
SlashCmdList.IGAMEMETER = function(input)
    local key = input:lower():match("^%s*(%S*)")
    iGameMeterResults = iGameMeterResults or {}
    if key == "stop" then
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
