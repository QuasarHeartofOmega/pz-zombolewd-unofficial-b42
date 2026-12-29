require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboWin prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "Defeat_Doggy",
	tags = {"Intercourse","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "Defeat_Doggy_F",
					duration = 1000
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "Defeat_Doggy_M",
					duration = 1000
				}
			}
		}
	}
})