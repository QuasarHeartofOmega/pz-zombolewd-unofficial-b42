require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboWin prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "za_headz",
	tags = {"Intercourse","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "ZaHeadzF",
					duration = 750
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "ZaHeadzM",
					duration = 750
				}
			}
		}
	}
})
