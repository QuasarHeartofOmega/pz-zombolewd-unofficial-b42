require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboLewd prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "SitFuck_f2m",
	tags = {"Consent","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "SitFuckF",
					duration = 1000
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "SitFuckM",
					duration = 1000
				}
			}
		}
	}
})
