class_name Palette
extends RefCounted
## Exact sRGB colour palette from docs/DESIGN_BIBLE.md Section 5 & Section 15.
## Rule: 60% nature, 30% building materials, <= 10% function accent.
## Forbidden: pure white, pure black, neon green or cyan anywhere in the world.

# Earth & Stone
const LOAM := Color("#8A6B4A")
const DRY_PATH := Color("#A68A63")
const SAND := Color("#D9C79A")
const WET_SAND := Color("#B9A67C")
const FIELDSTONE := Color("#8E8A80")
const ASHLAR := Color("#B8B1A2")
const CLIFF_SLATE := Color("#6F7377")
const COBBLE := Color("#7D7A73")

# Plants
const MEADOW := Color("#7C9A4E")
const SUN_MEADOW := Color("#A3A862")
const PASTURE := Color("#5E7F3F")
const FOREST_FLOOR := Color("#4B5E36")
const LEAF := Color("#557A3A")
const LEAF_LIGHT := Color("#7F9B48")
const PINE := Color("#3D5A3C")
const STRAW := Color("#B9A662")

# Water
const SHALLOWS := Color("#4FA3A1")
const SHELF := Color("#2F7F8E")
const SEA := Color("#1F5673")
const DEEP := Color("#173D57")
const FOAM := Color("#EAF2EC")

# Timber
const FRESH_OAK := Color("#B08A57")
const WEATHERED_OAK := Color("#5B4330")
const TARRED := Color("#3A2C22")
const SILVERED_BOARDS := Color("#8C8377")

# Walls
const LIME_PLASTER := Color("#E9DFC8")
const AGED_PLASTER := Color("#D4C5A5")
const OCHRE_WASH := Color("#D9B36C")
const ROSE_WASH := Color("#D6A48C")
const BRICK := Color("#9C5540")
const DARK_BRICK := Color("#7A4233")

# Roofs
const THATCH := Color("#C2A662")
const AGED_THATCH := Color("#8F7F52")
const CLAY_TILE := Color("#B5593C")
const AGED_TILE := Color("#96503A")
const DARK_TILE := Color("#7B4030")
const SLATE := Color("#56616B")
const WOOD_SHINGLE := Color("#7A6248")
const VERDIGRIS := Color("#6FA08C")

# Metal & Light
const IRON := Color("#4A4D52")
const BRASS := Color("#B8924A")
const STEEL := Color("#9BA3AB")
const WINDOW_GLOW := Color("#FFC56B")

# Function accents (<= 10% of surface: awnings, banners, shutters, signs, cloth)
const ACCENT_FOOD := Color("#A8402F")        # Madder red
const ACCENT_CRAFT := Color("#3F5F8C")       # Woad blue
const ACCENT_DRINK := Color("#C9962E")       # Ochre gold
const ACCENT_FARM := Color("#5F7A3A")        # Moss green
const ACCENT_MINING := Color("#B5622E")      # Rust
const ACCENT_HARBOR := Color("#2F7C7A")      # Sea teal
const ACCENT_FAITH := Color("#6B3F5E")       # Wine
const ACCENT_MILITARY := Color("#8E2A2A")    # Crimson
const ACCENT_MIL_DARK := Color("#2B2B2E")    # Dark iron/cloth

# UI Theme (Section 15)
const UI_OAK_DARK := Color("#1E1812")
const UI_OAK_PANEL := Color("#282017")
const UI_OAK_CARD := Color("#34291E")
const UI_PARCHMENT := Color("#EBDEC2")
const UI_PARCHMENT_DIM := Color("#BCAE92")
const UI_BRASS := Color("#BA924A")
const UI_BRASS_BRIGHT := Color("#ECC66C")
const UI_GOOD := Color("#8FBF6A")
const UI_BAD := Color("#D46A55")
const UI_WARN := Color("#E0A83C")
const UI_INFO := Color("#7FB3C8")


static func function_accent_for(def_id: String, category: String = "") -> Color:
	match def_id:
		"fisher", "hunter", "food_stall":
			return ACCENT_FOOD
		"weaver", "cloth_stall", "sheep_farm":
			return ACCENT_CRAFT
		"hop_farm", "brewery", "tavern":
			return ACCENT_DRINK
		"woodcutter":
			return ACCENT_FARM
		"stonemason", "ore_mine", "ore_smelter", "toolmaker", "brickworks", "charcoal_burner", "metal_forge", "salt_mine", "salt_works", "salt_stall":
			return ACCENT_MINING
		"warehouse", "harbor", "marketplace":
			return ACCENT_HARBOR
		"chapel", "academy", "data_tower", "solar_plant", "silicon_foundry", "chip_fab", "electronics_works", "tech_stall":
			return ACCENT_FAITH
		"barracks", "archery_range", "watchtower":
			return ACCENT_MILITARY
	match category:
		"food": return ACCENT_FOOD
		"gathering": return ACCENT_FARM
		"processing": return ACCENT_MINING
		"civic": return ACCENT_FAITH
		"military": return ACCENT_MILITARY
		"infrastructure": return ACCENT_HARBOR
	return ACCENT_HARBOR
