-- Takes the place of the game's own file: the disaster window never opens, so nothing has to close it.
-- (The game did not load a ReplaceUIScript for this context.) The disaster itself still happens.
print('SRBOT {"ev":"popup_hook","turn":-1,"t":0,"name":"NaturalDisasterPopup","ok":true}')
ContextPtr:SetHide(true)
