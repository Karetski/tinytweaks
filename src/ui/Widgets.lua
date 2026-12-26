-- Small pieces of UI that several places use.

local _, ns = ...

-- A check button with its label in the highlight font, as on the Edit Mode panels.
function ns:CreateCheckbox(parent, label)
	local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	box.Text:SetFontObject("GameFontHighlight")
	box.Text:SetText(label)
	return box
end

-- A tooltip with a title and one wrapped line of white text, above the owner unless `anchor` says
-- otherwise.
function ns:ShowTooltip(owner, title, text, anchor)
	GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
	GameTooltip:SetText(title)
	GameTooltip:AddLine(text, 1, 1, 1, true)
	GameTooltip:Show()
end

function ns:Print(...)
	print("|cff66ccffTinyTweaks|r:", ...)
end
