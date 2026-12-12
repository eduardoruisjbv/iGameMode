local callback
function CreateFrame()
    return { SetScript = function(_, _, fn) callback = fn end }
end
SlashCmdList = {}
dofile("WoW/iGameMeter/iGameMeter.lua")
local cmd = SlashCmdList.IGAMEMETER
cmd("a")
while callback do callback(nil, 1/60) end
assert(math.abs(iGameMeterResults.a.fps - 60) < 0.001)
assert(math.abs(iGameMeterResults.a.low - 60) < 0.001)
cmd("b")
local i = 0
while callback do
    i = i + 1
    callback(nil, i % 25 == 0 and 0.05 or 0.01)
end
assert(math.abs(iGameMeterResults.b.low - 20) < 0.001)
assert(iGameMeterResults.b.p99 == 50)
cmd("a")
cmd("stop")
assert(not callback and iGameMeterResults.a.slow == 0)
local function noop() end
local widget = { SetPoint=noop,SetSize=noop,SetAllPoints=noop,SetColorTexture=noop,
    SetWidth=noop,SetHeight=noop,SetText=noop,IsShown=function() return true end,Hide=noop,
    SetScript=function(_,_,fn) callback=fn end }
function widget:CreateTexture() return self end
function widget:CreateFontString() return self end
function CreateFrame() return widget end
cmd("graph")
for i=1,1000 do callback(nil,1/60) end
callback(nil,0.2)
cmd("graph")
