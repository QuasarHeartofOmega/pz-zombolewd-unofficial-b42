require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboLewd prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "Consent_Doggy",
	tags = {"Consent","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "Consent_Doggy_F",
					duration = 1000
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "Consent_Doggy_M",
					duration = 1000
				}
			}
		}
	}
})
