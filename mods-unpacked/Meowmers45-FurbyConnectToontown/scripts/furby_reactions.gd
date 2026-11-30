extends RefCounted
## Reaction events for the Grindworks bridge. Defaults and alternative
## voices come from the original Furby x Toontown action list.

const GAG_RANDOM_ACTIONS := [
	[39, 0, 0, 2],
	[39, 0, 0, 1],
	[39, 2, 4, 2],
	[39, 2, 5, 4],
	[39, 4, 1, 0],
]

const REACTION_EVENTS := [
	{
		"key": "population_up",
		"label": "Another Toon joins",
		"description": "A Toon joins your Grindworks multiplayer session.",
		"default": [32, 0, 0, 0],
		"choices": [
			{"label": "Love it!", "action": [32, 0, 0, 0]},
			{"label": "We did it!", "action": [41, 0, 0, 0]},
			{"label": "Yaaaas", "action": [30, 1, 1, 10]},
			{"label": "Success! Kah has it!", "action": [55, 2, 7, 2]},
			{"label": "Woo! Laughing", "action": [17, 0, 0, 2]},
			{"label": "A big laugh", "action": [45, 0, 2, 0]},
		],
	},
	{
		"key": "population_down",
		"label": "A Toon leaves",
		"description": "A Toon leaves your Grindworks multiplayer session.",
		"default": [37, 1, 0, 0],
		"choices": [
			{"label": "But, noooooooo", "action": [37, 1, 0, 0]},
			{"label": "Lah... kah no likey", "action": [20, 0, 0, 4]},
			{"label": "Hold me!", "action": [12, 1, 0, 5]},
			{"label": "Kah miss friends", "action": [36, 0, 1, 0]},
			{"label": "Ho-old me!", "action": [25, 0, 0, 4]},
			{"label": "Whimpering", "action": [37, 1, 0, 4]},
		],
	},
	{
		"key": "battle_start",
		"label": "A Cog battle starts",
		"description": "A new Cog battle begins on the current floor.",
		"default": [54, 0, 0, 1],
		"choices": [
			{"label": "Challenge accepted", "action": [54, 0, 0, 1]},
			{"label": "Let us get this party started", "action": [37, 0, 2, 2]},
			{"label": "Hey, old pal", "action": [30, 0, 1, 0]},
			{"label": "Waugh!", "action": [21, 0, 0, 0]},
			{"label": "Hey! Stop it", "action": [43, 0, 5, 0]},
			{"label": "A trumpet fart", "action": [19, 0, 0, 0]},
		],
	},
	{
		"key": "battle_end",
		"label": "The Cog battle ends",
		"description": "The last Cog on the floor is defeated.",
		"default": [11, 0, 0, 1],
		"choices": [
			{"label": "A big sigh", "action": [11, 0, 0, 1]},
			{"label": "Phew! Relieved giggle", "action": [20, 0, 0, 1]},
			{"label": "Phew, never again", "action": [11, 0, 0, 0]},
			{"label": "We did it!", "action": [41, 0, 0, 0]},
			{"label": "A sleepy sigh", "action": [25, 0, 0, 1]},
			{"label": "Kah be back", "action": [28, 0, 0, 0]},
		],
	},
	{
		"key": "species_mouse",
		"label": "Your Toon is a mouse",
		"description": "Easter egg: a mouse Toon makes the Furby squeak.",
		"default": [5, 3, 0, 2],
		"choices": [
			{"label": "Squeak!", "action": [5, 3, 0, 2]},
			{"label": "Squeak + giggle", "action": [51, 0, 0, 0]},
			{"label": "Excited squee", "action": [55, 2, 7, 7]},
			{"label": "Haaa, squish", "action": [39, 1, 8, 1]},
			{"label": "Wah do do (sing)", "action": [17, 0, 0, 3]},
			{"label": "A big laugh", "action": [45, 0, 2, 0]},
		],
	},
	{
		"key": "species_cat",
		"label": "Your Toon is a cat",
		"description": "Easter egg: a cat Toon makes the Furby meow.",
		"default": [1, 3, 0, 12],
		"choices": [
			{"label": "Meow, meow", "action": [1, 3, 0, 12]},
			{"label": "Mew mew meew", "action": [1, 3, 0, 10]},
			{"label": "Meow, meow, meow", "action": [74, 0, 5, 0]},
			{"label": "Got to be kitten kah", "action": [74, 0, 5, 1]},
			{"label": "Purring", "action": [74, 0, 5, 2]},
			{"label": "Think me cute?", "action": [30, 1, 0, 6]},
		],
	},
	{
		"key": "species_other",
		"label": "Your Toon is another species",
		"description": "A non-Mouse, non-Cat Toon makes the Furby play this reaction.",
		"default": [39, 3, 10, 0],
		"choices": [
			{"label": "Other species hello", "action": [39, 3, 10, 0]},
			{"label": "Hey, hey!", "action": [40, 0, 0, 0]},
			{"label": "Connected!", "action": [34, 0, 0, 0]},
			{"label": "Woo! Laughing", "action": [17, 0, 0, 2]},
			{"label": "Love it!", "action": [32, 0, 0, 0]},
			{"label": "A big laugh", "action": [45, 0, 2, 0]},
		],
	},
	{
		"key": "health_zero",
		"label": "Toon goes sad",
		"description": "Current laff reaches 0.",
		"default": [43, 0, 10, 0],
		"choices": [
			{"label": "Scared and sad", "action": [43, 0, 10, 0]},
			{"label": "Waugh!", "action": [21, 0, 0, 0]},
			{"label": "Unhappy crying", "action": [21, 0, 0, 1]},
			{"label": "Throwing a fit", "action": [37, 1, 0, 2]},
			{"label": "Whimpering", "action": [37, 1, 0, 4]},
			{"label": "Kah be back", "action": [28, 0, 0, 0]},
		],
	},
	{
		"key": "health_zero_followup",
		"label": "Sad reaction follow-up",
		"description": "Played five seconds after the Toon goes sad.",
		"default": [68, 0, 1, 0],
		"choices": [
			{"label": "Recovery line", "action": [68, 0, 1, 0]},
			{"label": "Phew, never again", "action": [11, 0, 0, 0]},
			{"label": "A big sigh", "action": [11, 0, 0, 1]},
			{"label": "We did it!", "action": [41, 0, 0, 0]},
			{"label": "Kah be back", "action": [28, 0, 0, 0]},
			{"label": "Connected!", "action": [34, 0, 0, 0]},
		],
	},
	{
		"key": "health_low",
		"label": "Health below 25%",
		"description": "Current laff drops below one quarter of maximum.",
		"default": [21, 0, 0, 1],
		"choices": [
			{"label": "Unhappy crying", "action": [21, 0, 0, 1]},
			{"label": "Whimpering", "action": [37, 1, 0, 4]},
			{"label": "Hold me!", "action": [12, 1, 0, 5]},
			{"label": "Why oo-nye scared?", "action": [43, 0, 3, 0]},
			{"label": "A worried whine", "action": [25, 0, 0, 4]},
			{"label": "Lah... kah no likey", "action": [20, 0, 0, 4]},
		],
	},
	{
		"key": "health_high",
		"label": "Health above 75%",
		"description": "Current laff climbs back above three quarters of maximum.",
		"default": [34, 0, 0, 3],
		"choices": [
			{"label": "Cheer!", "action": [34, 0, 0, 3]},
			{"label": "Singing cheer", "action": [17, 3, 0, 6]},
			{"label": "We did it!", "action": [41, 0, 0, 0]},
			{"label": "Woo! Laughing", "action": [17, 0, 0, 2]},
			{"label": "Love it!", "action": [32, 0, 0, 0]},
			{"label": "A big laugh", "action": [45, 0, 2, 0]},
		],
	},
	{
		"key": "health_full",
		"label": "Health reaches 100%",
		"description": "Current laff reaches maximum.",
		"default": [55, 2, 15, 0],
		"choices": [
			{"label": "Full health celebration", "action": [55, 2, 15, 0]},
			{"label": "We did it!", "action": [41, 0, 0, 0]},
			{"label": "Success! Kah has it!", "action": [55, 2, 7, 2]},
			{"label": "Legendary!", "action": [48, 0, 3, 1]},
			{"label": "Cheer!", "action": [34, 0, 0, 3]},
			{"label": "Singing cheer", "action": [17, 3, 0, 6]},
		],
	},
	{
		"key": "health_gain",
		"label": "Health increase of 30+",
		"description": "Current laff increases by at least 30 points.",
		"default": [39, 2, 3, 4],
		"choices": [
			{"label": "Big heal", "action": [39, 2, 3, 4]},
			{"label": "Yaaaas", "action": [30, 1, 1, 10]},
			{"label": "We did it!", "action": [41, 0, 0, 0]},
			{"label": "Woo! Laughing", "action": [17, 0, 0, 2]},
			{"label": "Cheer!", "action": [34, 0, 0, 3]},
			{"label": "Love it!", "action": [32, 0, 0, 0]},
		],
	},
	{
		"key": "item_used",
		"label": "An item is used",
		"description": "An item is applied to your Toon.",
		"default": [42, 0, 4, 0],
		"choices": [
			{"label": "Item reaction", "action": [42, 0, 4, 0]},
			{"label": "Yaaaas", "action": [30, 1, 1, 10]},
			{"label": "Success! Kah has it!", "action": [55, 2, 7, 2]},
			{"label": "We did it!", "action": [41, 0, 0, 0]},
			{"label": "Woo! Laughing", "action": [17, 0, 0, 2]},
			{"label": "Cheer!", "action": [34, 0, 0, 3]},
		],
	},
	{
		"key": "gag_used",
		"label": "A Gag is used",
		"description": "Your Toon uses a Gag in battle. The default picks one of five reactions at random.",
		"default": [39, 0, 0, 2],
		"choices": [
			{"label": "Random Gag reaction", "action": [39, 0, 0, 2]},
			{"label": "Gag reaction 2", "action": [39, 0, 0, 1]},
			{"label": "Gag reaction 3", "action": [39, 2, 4, 2]},
			{"label": "Gag reaction 4", "action": [39, 2, 5, 4]},
			{"label": "Gag reaction 5", "action": [39, 4, 1, 0]},
		],
	},
]


static func event(key: String) -> Dictionary:
	for entry: Dictionary in REACTION_EVENTS:
		if str(entry.key) == key:
			return entry
	return {}


static func default_reaction_actions() -> Dictionary:
	var defaults := {}
	for entry: Dictionary in REACTION_EVENTS:
		defaults[entry.key] = (entry.default as Array).duplicate()
	return defaults


static func _number_is_byte(part) -> bool:
	if part is int:
		return part >= 0 and part <= 255
	if part is float:
		return part == floorf(part) and part >= 0.0 and part <= 255.0
	return false


static func _valid_action(value) -> bool:
	if not value is Array or value.size() != 4:
		return false
	for part in value:
		if not _number_is_byte(part):
			return false
	return true


static func clean_reaction_actions(value) -> Dictionary:
	var cleaned := default_reaction_actions()
	if not value is Dictionary:
		return cleaned
	for key in value.keys():
		var action = value[key]
		if not cleaned.has(key) or not _valid_action(action):
			continue
		var chosen: Array = []
		for part in action:
			chosen.append(int(part))
		cleaned[key] = chosen
	return cleaned
