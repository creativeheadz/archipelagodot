class_name DiplomacyData
extends RefCounted
## Autonomous AI Island Culture templates & diplomatic relations (Design Bible Section 5.3).
## Faction colors are used ONLY on pennants, sail stripes, shield bosses, and UI badges.

enum Relation {
	NEUTRAL,
	TRADE_PACT,
	ALLIANCE,
	WAR,
	VASSAL,
}

const RELATION_LABELS := {
	Relation.NEUTRAL: "Neutral",
	Relation.TRADE_PACT: "Trade Pact",
	Relation.ALLIANCE: "Allied",
	Relation.WAR: "At War",
	Relation.VASSAL: "Vassal",
}

const CULTURE_TEMPLATES := [
	{
		"name": "Hanseatic Guild of Bergedorf",
		"leader": "Alderman Henrik Voss",
		"motto": "Fair Winds & Honest Coin",
		"color": Color("#387296"),
		"export": "cloth",
		"import": "fish",
	},
	{
		"name": "Sovereign Duchy of Valen",
		"leader": "Duchess Elena de Valen",
		"motto": "Iron, Salt, and Crown",
		"color": Color("#B88935"),
		"export": "salt",
		"import": "alcohol",
	},
	{
		"name": "Maritima Free Republic",
		"leader": "Consul Matteo Conti",
		"motto": "Every Harbor a Horizon",
		"color": Color("#468762"),
		"export": "tools",
		"import": "salt",
	},
	{
		"name": "Aurelian Scholars' League",
		"leader": "Magister Clara Lindqvist",
		"motto": "Light Beyond the Sea",
		"color": Color("#7A528C"),
		"export": "manuscripts",
		"import": "cloth",
	},
	{
		"name": "Solis Ironworks Syndicate",
		"leader": "Director Bram Kael",
		"motto": "Forged for Tomorrow",
		"color": Color("#A84B3C"),
		"export": "steel",
		"import": "wood",
	},
]


static func relation_label(rel: int) -> String:
	return str(RELATION_LABELS.get(rel, "Neutral"))


static func attitude_label(att: int) -> String:
	if att >= 80:
		return "Devoted"
	elif att >= 60:
		return "Friendly"
	elif att >= 40:
		return "Cordial"
	elif att >= 20:
		return "Wary"
	return "Hostile"


static func can_trade(rel: int) -> bool:
	return rel == Relation.TRADE_PACT or rel == Relation.ALLIANCE or rel == Relation.VASSAL
