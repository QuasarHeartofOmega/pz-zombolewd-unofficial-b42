require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboWin prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "Defeat_KneeBJ",
	tags = {"Oral","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "Defeat_KneeBJ_F",
					duration = 1000
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "Defeat_KneeBJ_M",
					duration = 1000
				}
			}
		}
	}
})