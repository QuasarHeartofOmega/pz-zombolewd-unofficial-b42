require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboWin prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "Defeat_MissionaryFear",
	tags = {"Intercourse","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "Defeat_MissionaryFear_F",
					duration = 1000
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "Defeat_MissionaryFear_M",
					duration = 1000
				}
			}
		}
	}
})