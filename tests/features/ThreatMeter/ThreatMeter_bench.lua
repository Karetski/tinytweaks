local H = require("features.ThreatMeter.helpers")

bench("threat update, meter showing, solo", function()
	return H.threatUpdate(0)
end)

bench("threat update, meter showing, 40-player raid", function()
	return H.threatUpdate(39, true)
end)
