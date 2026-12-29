require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboWin prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "za_chokedoggy",
	tags = {"Intercourse","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "ZaChokedoggyF",
					duration = 750
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "ZaChokedoggyM",
					duration = 750
				}
			}
		}
	}
})
