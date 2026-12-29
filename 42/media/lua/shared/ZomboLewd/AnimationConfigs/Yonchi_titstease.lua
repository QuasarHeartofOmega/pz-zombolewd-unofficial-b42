require "ZomboLewd/ZomboLewdConfig" --- Always include this at the top to forceload ZomboWin prior to this animation file

table.insert(ZomboLewdAnimationData, {
	prefix = "ZomboLewd_",
	id = "Yonchi_titstease",
	tags = {"Mast"},
	actors = {
		{
			gender = "Female",
			stages = {
                {
					perform = "yonchi_titstease",
					duration = 1000
				}
			}
		}
	}
})