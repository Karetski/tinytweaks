-- Small pieces of UI that several places use.

local _, ns = ...

-- A check button with its label in the highlight font, as on the Edit Mode panels.
function ns:CreateCheckbox(parent, label)
	local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	box.Text:SetFontObject("GameFontHighlight")
	box.Text:SetText(label)
	return box
end

-- A box to type a number in. Enter calls commit(value, box), unless the text isn't a number; it, Escape and a click
-- elsewhere then leave the box, and refresh(box) shows the current value again.
function ns.CreateValueBox(parent, width, maxLetters, commit, refresh)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width, 20)
	box:SetAutoFocus(false)
	box:SetJustifyH("CENTER")
	box:SetMaxLetters(maxLetters)
	box:SetScript("OnEnterPressed", function(self)
		local value = ns.ParseNumber(self:GetText())
		if value then
			commit(value, self)
		end
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	box:SetScript("OnEditFocusLost", refresh)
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
