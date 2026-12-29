require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboWin prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "Defeat_DoggyDomination",
	tags = {"Intercourse","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "Defeat_DoggyDomination_F",
					duration = 1000
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "Defeat_DoggyDomination_M",
					duration = 1000
				}
			}
		}
	}
})
