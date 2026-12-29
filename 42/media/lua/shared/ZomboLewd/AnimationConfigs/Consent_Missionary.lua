require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboLewd prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "Consent_Missionary",
	tags = {"Consent","NecroM2F"},
	actors = {
		{
			gender = "Female",
			stages = {
				{
					perform = "Consent_Missionary_F",
					duration = 1000
				}
			}
		},
		{
			gender = "Male",
			stages = {
				{
					perform = "Consent_Missionary_M",
					duration = 1000
				}
			}
		}
	}
})

