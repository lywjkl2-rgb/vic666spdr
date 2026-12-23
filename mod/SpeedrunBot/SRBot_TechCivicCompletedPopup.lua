-- Original popup plus one listener, so AUTO can close it the way its own button does.
include("TechCivicCompletedPopup")

local close = OnClose or Close
print('SRBOT {"ev":"popup_hook","turn":-1,"t":0,"name":"TechCivicCompletedPopup","ok":' .. tostring(close ~= nil) .. '}')

LuaEvents.SpeedrunBot_ClosePopups.Add(function()
	if close and not ContextPtr:IsHidden() then close() end
end)
