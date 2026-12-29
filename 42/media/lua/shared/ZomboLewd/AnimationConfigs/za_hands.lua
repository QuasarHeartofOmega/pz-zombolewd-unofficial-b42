require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboLewd prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "za_hands",
	tags = {"Intercourse","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "ZaHandsF",
					duration = 750
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "ZaHandsM",
					duration = 750
				}
			}
		}

	}
})
