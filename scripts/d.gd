class_name D
extends RefCounted
## Static data tables and small helpers shared by every system.

const SY = ["ka","ro","vel","tan","ix","or","mu","zan","qe","dra","lo","sen","tha","vor","ny","el","gar","pho","rin","sul","ae","ko","bri","ust","yan","cor","dex","mi","ra","to","hel","is","quo","bel","ar","bo","zu","fli","pip"]
const FN = ["Zib","Plonk","Quill","Mabbo","Fizz","Gromble","Tibbet","Wuzzle","Pim","Norb","Yaya","Bloop","Dorrin","Snik","Oolo","Grizz","Twee","Kip","Bix","Mungo","Orla","Pemberly","Zazz","Hobb"]
const LN = ["Snorkwhistle","Bramblefoot","McGloop","Vonderpuff","Quasar","Mossbottom","Fizzlewick","Underhill","Ninetoes","Starbuckle","Puddlejump","Wobblesworth","Grimsby","Toadflax","Kettleburn"]

const GOODS = [
	{"id":"food","n":"Food","b":20,"c":0x8bd450},{"id":"water","n":"Water","b":14,"c":0x58a8ff},
	{"id":"ore","n":"Ore","b":28,"c":0x9a7b5c},{"id":"metal","n":"Metals","b":55,"c":0xb8c2cc},
	{"id":"tex","n":"Textiles","b":34,"c":0xe07ab8},{"id":"med","n":"Medicine","b":90,"c":0xff5a5a},
	{"id":"tech","n":"Electronics","b":120,"c":0x5ef0ff},{"id":"spice","n":"Spice","b":150,"c":0xffa030},
	{"id":"lux","n":"Luxuries","b":210,"c":0xffe066}]

# Planet types. c = colours seen from space (sea, land, land2, cap), g = ground, b = building palette
const PT = {
	"terran":{"n":"Terran","c":[0x2a6fdb,0x3fa34d,0x5dbb48,0xdfe7d6],"sea":0.48,"sky":0x8cc2ff,"g":0x5f9a48,"g2":0x4c8a3c,"water":true,"trees":["oak","pine","shroom"],"b":[0xd8d2c4,0x9fb3c8,0xe8c49a,0xc6e2f7,0xf7c6d9],"acc":0xffc23a,"prod":{"food":0.6,"water":0.7,"tex":0.8},"need":{"tech":1.25,"metal":1.15}},
	"desert":{"n":"Desert","c":[0x8a5a2a,0xe0b061,0xc98a3b,0xf3e1b0],"sea":0.28,"sky":0xf2b27a,"g":0xe0b061,"g2":0xd19a52,"water":false,"trees":["cactus","rock"],"b":[0xc98a5a,0xd9a066,0xe8c49a,0xd8b47a],"acc":0x3a7bd5,"prod":{"ore":0.7,"spice":0.55},"need":{"water":1.8,"food":1.4}},
	"ice":{"n":"Ice","c":[0x5f9fe0,0xe9f6ff,0xbfe3ff,0xffffff],"sea":0.4,"sky":0xd6ecff,"g":0xeef6ff,"g2":0xdbeaf7,"water":true,"trees":["snowpine","crystal"],"b":[0xeef6ff,0xd6e8f7,0xbfe3ff,0xa8c0d8],"acc":0x5ef0ff,"prod":{"water":0.5,"med":0.85},"need":{"food":1.5,"tex":1.35}},
	"lava":{"n":"Volcanic","c":[0xff5a1f,0x2b1a14,0x4a2a1c,0xffb02e],"sea":0.4,"sky":0x6a2a1c,"g":0x2b1a14,"g2":0x3a2a22,"water":false,"lava":true,"trees":["spike","rock"],"b":[0x2b2630,0x3a2f35,0x4a3a3a],"acc":0xff5a1f,"prod":{"ore":0.55,"metal":0.8},"need":{"food":1.5,"water":1.5,"lux":1.3}},
	"jungle":{"n":"Jungle","c":[0x1f6a7a,0x2f8a38,0x4aa040,0xc8e0a0],"sea":0.4,"sky":0x9fd8b0,"g":0x3a8a40,"g2":0x2f7a38,"water":true,"trees":["bigtree","shroom","pine"],"b":[0x6a8a4a,0x8aa05a,0xc9b27a,0x5a7a5a],"acc":0xffd24a,"prod":{"food":0.55,"spice":0.7,"med":0.8},"need":{"tech":1.3,"metal":1.3}},
	"ocean":{"n":"Ocean","c":[0x1c5ab8,0x2a7ad8,0x3fa34d,0xe0f0ff],"sea":0.85,"sky":0x9ad0f0,"g":0x8a9099,"g2":0x6a7079,"water":true,"ocean":true,"trees":["coral"],"b":[0xe6e9ee,0x9fb3c8,0xb9c4d0,0xc6e2f7],"acc":0xffc23a,"prod":{"water":0.4,"food":0.75},"need":{"metal":1.3,"ore":1.4}},
	"station":{"n":"Station","c":[0x4a5058,0x5a6068,0x3a4048,0x6a7078],"sea":0.0,"sky":0x05060a,"g":0x2a2e36,"g2":0x3a3f48,"water":false,"trees":[],"b":[0x4a5058,0x5a6068],"acc":0x6ff0ff,"prod":{"metal":0.9,"tech":0.9},"need":{"food":1.4,"water":1.4}},
	"barren":{"n":"Barren","c":[0x5a5048,0x8a8078,0x7a7068,0xb8b0a8],"sea":0.0,"sky":0xb8b0a8,"g":0x8a8078,"g2":0x7a7068,"water":false,"trees":["rock","crystal"],"b":[0x9fb3c8,0x6b7a8c,0xb9c4d0],"acc":0xffc23a,"prod":{"ore":0.5,"metal":0.75},"need":{"food":1.5,"water":1.6,"lux":1.2}},
	"gas":{"n":"Gas giant","c":[0xd9a066,0xf0d2a0,0xb5763c,0xfff0d0],"sky":0xf2c48a,"gas":true,"g":0xfff0dc,"g2":0xe8c4a0,"trees":[],"b":[0xe6e9ee],"acc":0xffc23a,"prod":{"tech":0.75,"lux":0.85},"need":{"food":1.3,"ore":1.3}},
	"core":{"n":"Core world","c":[0x1d4f8f,0x3a3f4a,0x50566a,0x9aa3b5],"sea":0.36,"sky":0xf0b48a,"g":0x55606a,"g2":0x4a4f58,"water":true,"trees":["oak"],"b":[0xd7d2c8,0x9fb3c8,0x6b7a8c,0xb9c4d0,0xe6e9ee],"acc":0xffc23a,"prod":{"tech":0.7,"lux":0.75,"med":0.8},"need":{"food":1.4,"water":1.2,"ore":1.3}}}
const PTK = ["terran","desert","ice","lava","jungle","ocean","barren","gas"]

const STARS = [{"n":"Yellow dwarf","c":0xffe27a},{"n":"Red dwarf","c":0xff6a4a},{"n":"Blue giant","c":0x8fc8ff},{"n":"White star","c":0xf4f7ff},{"n":"Orange star","c":0xffa648}]
const DANGER = ["Safe","Low risk","Pirate activity","Lawless"]

const SHIPS = [
	{"id":"wayfarer","n":"Wayfarer corvette","p":42000,"spd":78,"turn":1.0,"cargo":48,"hull":180,"fuel":10,"guns":2,"walk":true,"d":"A proper little starship: get up from the helm and walk its bridge, bunks and cargo bay.","v":{"L":16,"W":3,"H":3,"wing":2,"wz":3,"wl":5,"eng":[-2,0,2],"col":0xc9d2dc,"acc":0x3a7bd5}},
	{"id":"ark","n":"Longhaul Ark","p":65000,"spd":66,"turn":0.85,"cargo":90,"hull":260,"fuel":12,"guns":2,"walk":true,"d":"Huge walkable freighter-yacht. Slow, tough, and your cargo bay is a room you can stroll through.","v":{"L":20,"W":4,"H":3,"wing":1,"wz":4,"wl":4,"eng":[-3,-1,1,3],"col":0xd9a066,"acc":0x2b2f3a}},
	{"id":"sparrow","n":"Sparrow","p":6000,"spd":90,"turn":1.6,"cargo":12,"hull":60,"fuel":6,"guns":1,"d":"Cheap, nimble starter shuttle. Small hold.","v":{"L":9,"W":1,"H":1,"wing":3,"wz":1,"wl":4,"eng":[0],"col":0xd9dde3,"acc":0xff6b3d}},
	{"id":"brick","n":"Brick","p":9000,"spd":70,"turn":1.3,"cargo":26,"hull":90,"fuel":7,"guns":1,"d":"A flying lunchbox. Ugly, cheap, surprisingly roomy.","v":{"L":6,"W":2,"H":2,"wing":0,"wz":0,"wl":0,"eng":[-1,1],"col":0xd9a066,"acc":0x3a3f48}},
	{"id":"mule","n":"Mule hauler","p":15000,"spd":72,"turn":1.15,"cargo":40,"hull":110,"fuel":8,"guns":1,"d":"Slow boxy freighter with a deep hold.","v":{"L":11,"W":2,"H":2,"wing":1,"wz":2,"wl":3,"eng":[-1,1],"col":0xc9a86a,"acc":0x5b6b7a}},
	{"id":"kestrel","n":"Kestrel","p":19000,"spd":140,"turn":2.2,"cargo":16,"hull":90,"fuel":8,"guns":2,"d":"Fast light fighter. Great for bounty hunting.","v":{"L":11,"W":1,"H":1,"wing":5,"wz":0,"wl":5,"eng":[-1,1],"col":0x4fa3ff,"acc":0xffffff}},
	{"id":"wayfarer","n":"Wayfarer","p":32000,"spd":105,"turn":1.55,"cargo":30,"hull":140,"fuel":14,"guns":2,"d":"Long-range explorer with big tanks.","v":{"L":13,"W":2,"H":2,"wing":3,"wz":2,"wl":5,"eng":[-1,1],"col":0x7bd389,"acc":0x2f3b45}},
	{"id":"corsair","n":"Corsair delta","p":38000,"spd":150,"turn":2.3,"cargo":14,"hull":110,"fuel":9,"guns":3,"d":"A wicked delta-wing striker. Pirates love them.","v":{"L":12,"W":1,"H":1,"wing":6,"wz":0,"wl":9,"taper":1.0,"eng":[-1,1],"col":0x2a2a30,"acc":0xff4a2a}},
	{"id":"puffin","n":"Puffin bubble-yacht","p":42000,"spd":115,"turn":1.9,"cargo":22,"hull":120,"fuel":12,"guns":2,"d":"Round, cheerful and absurdly comfortable.","v":{"L":10,"W":3,"H":3,"wing":2,"wz":3,"wl":3,"eng":[-1,1],"col":0xff9ec7,"acc":0x9ee7ff}},
	{"id":"hammerhead","n":"Hammerhead","p":48000,"spd":78,"turn":1.1,"cargo":70,"hull":180,"fuel":10,"guns":2,"d":"A broad-nosed bulk hauler.","v":{"L":13,"W":2,"H":2,"wing":1,"wz":3,"wl":4,"hammer":true,"eng":[-1,1],"col":0x6a7a5a,"acc":0xffd24a}},
	{"id":"catamaran","n":"Twinhull catamaran","p":52000,"spd":100,"turn":1.4,"cargo":55,"hull":160,"fuel":12,"guns":2,"d":"Two hulls, one bridge, twice the cargo bays.","v":{"L":14,"W":1,"H":1,"hulls":[-3,3],"wing":1,"wz":4,"wl":6,"eng":[-3,3],"col":0x9ee7ff,"acc":0x2b2f3a}},
	{"id":"bulwark","n":"Bulwark","p":56000,"spd":85,"turn":1.2,"cargo":60,"hull":260,"fuel":10,"guns":3,"d":"Armoured trader that can take a beating.","v":{"L":14,"W":3,"H":2,"wing":2,"wz":3,"wl":6,"eng":[-2,0,2],"col":0x8b93a1,"acc":0xffc23a}},
	{"id":"mantis","n":"Mantis","p":64000,"spd":160,"turn":2.4,"cargo":16,"hull":130,"fuel":10,"guns":3,"d":"Forward-swept wings and a hunter's temper.","v":{"L":12,"W":1,"H":1,"wing":4,"wz":3,"wl":6,"taper":-0.7,"eng":[-1,1],"col":0x5fae4a,"acc":0xe8e2d0}},
	{"id":"dragonfly","n":"Dragonfly racer","p":72000,"spd":210,"turn":2.4,"cargo":10,"hull":70,"fuel":10,"guns":2,"d":"Four slender wings and a huge engine. Very fast. Very fragile.","v":{"L":16,"W":1,"H":1,"wing":4,"wz":10,"wl":3,"wings2":[2,4,3],"eng":[0],"col":0x3fb7c9,"acc":0xc94f8a}},
	{"id":"leviathan","n":"Leviathan freighter","p":98000,"spd":76,"turn":0.95,"cargo":140,"hull":320,"fuel":16,"guns":2,"d":"Huge bulk carrier. Fortunes are made in this hold.","v":{"L":18,"W":3,"H":3,"wing":1,"wz":4,"wl":8,"eng":[-2,0,2],"col":0xb7653b,"acc":0xe8e2d0}},
	{"id":"nova","n":"Nova interceptor","p":135000,"spd":190,"turn":2.6,"cargo":24,"hull":200,"fuel":18,"guns":4,"d":"Military-grade speed and firepower.","v":{"L":15,"W":1,"H":1,"wing":6,"wz":0,"wl":7,"eng":[-1,0,1],"col":0x2b2f3a,"acc":0xff3d7f}},
	{"id":"halo","n":"Halo cruiser","p":160000,"spd":110,"turn":1.3,"cargo":50,"hull":240,"fuel":16,"guns":3,"d":"A luxury cruiser wrapped in a glowing ring.","v":{"L":14,"W":2,"H":2,"wing":2,"wz":4,"wl":4,"ring":6,"eng":[-1,0,1],"col":0xe8e8f0,"acc":0xffd27a}}]
const PIRV = [
	{"L":9,"W":1,"H":1,"wing":4,"wz":0,"wl":3,"eng":[0],"col":0x3a1d1d,"acc":0xff2a2a},
	{"L":11,"W":1,"H":1,"wing":5,"wz":0,"wl":8,"taper":1.0,"eng":[-1,1],"col":0x1e1a16,"acc":0xffa020},
	{"L":10,"W":1,"H":1,"wing":4,"wz":3,"wl":5,"taper":-0.7,"eng":[0],"col":0x402030,"acc":0xff3070}]
const POLV = {"L":11,"W":1,"H":1,"wing":4,"wz":2,"wl":5,"eng":[-1,1],"col":0xe8eef6,"acc":0x3a7bd5}

const FAC = {
	"lumen":{"n":"Order of the Lumen","hub":"Lumen Sanctum","cap":"Sunspire Temple","col":0x6ff0ff,"need":30,"power":"Ward","pd":"Heals you and makes you untouchable for a few seconds.","ranks":["Initiate","Lightbearer","Warden","Luminary"],"lore":"Keepers of the quiet light. They protect traders, feed the hungry and are deeply suspicious of anyone who kicks space-ducks.","robe":0xe8e2d0,"robe2":0x6ff0ff},
	"umbral":{"n":"Umbral Covenant","hub":"Umbral Shrine","cap":"The Black Citadel","col":0xff2040,"need":-30,"power":"Rend","pd":"A shockwave that hurls and hurts everyone around you.","ranks":["Shade","Hollow","Dread","Eclipse"],"lore":"Ambition is the only law. They reward the ruthless, and they have excellent capes.","robe":0x1a1418,"robe2":0xff2040}}

## Who sits at the top of each faction's sanctuary. The Lumen govern by council, the Umbral by one.
const LEADERS = {"lumen": ["High Luminary Aveline", "Luminary Odeth", "Luminary Kesra", "Luminary Brannoch", "Luminary Ysolde"],
	"umbral": ["Vharruk, the Dread Sovereign"]}
const MEMBER_LINES = {
	"lumen": ["May your light hold steady.", "The Wardens spar until the lamps burn low. Join them some time.",
		"Feed the hungry, guard the trader. Simple. Mostly.", "The council meets beneath the nine rays. Don't be late.",
		"I came here a dock rat. Now I'm a dock rat with a beam blade.", "Breathe in for four, out for four. You'll feel it."],
	"umbral": ["Ambition is the only law.", "Vharruk watches from the top of the spire. Always.",
		"Bleed in training so you don't bleed in battle.", "The capes are mandatory. Don't ask.",
		"Mercy is a debt. We don't borrow.", "One day I'll sit on that throne. One day."]}
const RULER_LINES = {"lumen": ["First Luminary! The light is with you.", "The council speaks of nothing but your campaign.", "Where do we march next, First Luminary?"],
	"umbral": ["Hail, Sovereign.", "Your will is the Covenant's will.", "The Lumen tremble at your name, Sovereign."]}

const WEAP = {
	"pistol":{"n":"Blaster pistol","p":900,"dmg":20,"rate":0.3,"d":"Reliable sidearm. Locks on to the nearest threat in front of you."},
	"rifle":{"n":"Blaster rifle","p":2800,"dmg":13,"rate":0.11,"d":"Rapid fire. Hold attack to spray bolts."},
	"blade":{"n":"Beam blade","p":4800,"dmg":34,"rate":0.36,"d":"A humming beam of light. Three-hit combos, block to deflect bolts, and parry strikes at the last moment."},
	"scatter":{"n":"Scatter blaster","p":3600,"dmg":9,"rate":0.7,"pellets":6,"d":"Six bolts in a wide spread. Brutal up close, useless far away."},
	"longshot":{"n":"Longshot rifle","p":5200,"dmg":55,"rate":1.1,"d":"Slow, heavy bolts that hit hard at any range. Zooms the view while aiming."}}
const WEAP_ORDER = ["none", "pistol", "rifle", "scatter", "longshot", "blade", "grenade"]
const WEAP_COL = {"none": 0x8a9099, "pistol": 0x6ff0ff, "rifle": 0x6fb0ff, "scatter": 0xffb04a, "longshot": 0xc58ae0, "blade": 0x7dff6a, "grenade": 0xff5a5a}

## Faction and sage powers. fac: "lumen"/"umbral" need that faction at rank >= r; "any" needs any faction; "sage" is taught by village sages.
const POWERS = {
	"push": {"n": "Kinetic Push", "fac": "any", "r": 0, "cost": 20, "col": 0x9ee7ff, "d": "Throws everyone in front of you off their feet."},
	"pull": {"n": "Kinetic Pull", "fac": "any", "r": 1, "cost": 15, "col": 0x9ee7ff, "d": "Yanks the enemy you're facing to your feet."},
	"throw": {"n": "Blade Throw", "fac": "any", "r": 2, "cost": 20, "col": 0xffffff, "d": "Hurl your beam blade in an arc. Needs a blade."},
	"ward": {"n": "Ward", "fac": "lumen", "r": 0, "cost": 35, "col": 0x6ff0ff, "d": "Heals you a little and makes you untouchable for a few seconds."},
	"mend": {"n": "Mend", "fac": "lumen", "r": 1, "cost": 30, "col": 0x7dff6a, "d": "Closes your wounds: +50 health."},
	"calm": {"n": "Quiet Mind", "fac": "lumen", "r": 2, "cost": 40, "col": 0xffe08a, "d": "Everyone nearby forgets why they were fighting for a while."},
	"lance": {"n": "Sunlance", "fac": "lumen", "r": 3, "cost": 45, "col": 0xfff0a0, "d": "A piercing beam of light through everything in a line."},
	"grip": {"n": "Choking Grip", "fac": "umbral", "r": 0, "cost": 30, "col": 0xff2040, "d": "Lift the enemy you're facing off the ground and squeeze."},
	"arc": {"n": "Storm Arc", "fac": "umbral", "r": 1, "cost": 35, "col": 0xb07dff, "d": "Lightning leaps between up to four enemies."},
	"rend": {"n": "Rend", "fac": "umbral", "r": 2, "cost": 40, "col": 0xff2040, "d": "A shockwave that hurls and hurts everyone around you."},
	"dread": {"n": "Dread", "fac": "umbral", "r": 3, "cost": 35, "col": 0x6a1a24, "d": "Terror: enemies around you drop their guard and run."},
	"dash": {"n": "Blink Dash", "fac": "sage", "r": 0, "cost": 15, "col": 0xffd27a, "d": "A burst of impossible speed in the direction you move."},
	"still": {"n": "Stillness", "fac": "sage", "r": 0, "cost": 30, "col": 0xa0f0c0, "d": "Time crawls for everyone but you for a few seconds."}}

## Skimmers sold at dealers: each looks different (Vox.skim_model) and drives differently.
const SKIMS = {
	"drifter": {"n": "Drifter", "p": 0, "spd": 36.0, "boost": 58.0, "acc": 26.0, "turn": 2.2, "hover": 1.2, "d": "The trusty runabout every pilot gets. Gentle boost."},
	"dart": {"n": "Dart GT", "p": 9000, "spd": 46.0, "boost": 92.0, "acc": 40.0, "turn": 2.6, "hover": 0.9, "d": "Low, sleek racer. Ferocious boost, twitchy steering."},
	"brick": {"n": "Bulwark Hauler", "p": 7000, "spd": 30.0, "boost": 46.0, "acc": 18.0, "turn": 1.6, "hover": 1.6, "d": "Armoured box on fans. Slow, but shrugs off crashes."},
	"bubble": {"n": "Bubbletop", "p": 6000, "spd": 38.0, "boost": 62.0, "acc": 30.0, "turn": 3.0, "hover": 1.4, "d": "Cheerful glass-domed city car. Turns on a credit chip."},
	"swoop": {"n": "Swoop Bike", "p": 12000, "spd": 52.0, "boost": 100.0, "acc": 46.0, "turn": 2.8, "hover": 1.0, "d": "Barely more than an engine with handlebars. Fastest thing on the ground."},
	"barge": {"n": "Royal Barge", "p": 20000, "spd": 34.0, "boost": 70.0, "acc": 22.0, "turn": 1.8, "hover": 2.0, "d": "Long gilded luxury barge. Everyone looks when you float past."}}

## Relics: one-off charms only village relic stalls sell.
const RELICS = {
	"lucky": {"n": "Lucky Bolt", "p": 2500, "d": "Traders like you: +8% when selling cargo."},
	"chart": {"n": "Old Star Chart", "p": 4000, "d": "Hidden lanes: +6 ly jump range."},
	"beads": {"n": "Prayer Beads", "p": 3000, "d": "Focus refills twice as fast."},
	"shim": {"n": "Grav Shim", "p": 3500, "d": "Rocket boots burn 40% less fuel."},
	"plate": {"n": "Ancestor Plate", "p": 5000, "d": "Take 20% less damage on foot."},
	"eye": {"n": "Glass Eye", "p": 4500, "d": "Your ship's cannons hit 10% harder."}}
const BLADEC = [0x6ff0ff,0x7dff6a,0xffd27a,0xb07dff,0xff3a3a,0xffffff]

const UPG = {
	"eng":{"n":"Engine tuning","d":"+12% top speed per level.","p":[4000,9000,16000]},
	"shd":{"n":"Shield booster","d":"+40 shield per level.","p":[5000,11000,20000]},
	"gun":{"n":"Cannon coils","d":"+25% cannon damage per level.","p":[4500,10000,18000]},
	"hold":{"n":"Cargo racks","d":"+25% cargo space per level.","p":[3000,7000,13000]},
	"tank":{"n":"Extra fuel tanks","d":"+2 fuel per level (+10 ly range).","p":[3500,8000,14000]},
	"rack":{"n":"Missile rack","d":"+2 missiles and +2 flares per level.","p":[4000,9000,15000]}}

const SPECIES = [
	{"k":"human","n":"Human","col":[0xf3d2b5,0xe0b088,0xc68a5f,0x8d5a3b,0x5e3a26],"s":[0.95,1.05],"w":4},
	{"k":"glorp","n":"Glorp","col":[0x7fd85a,0x5ac08a,0xa0e060],"s":[0.8,0.92],"w":2},
	{"k":"tusk","n":"Tuskling","col":[0xe8964a,0xd07a3a,0xb5763c],"s":[1.06,1.2],"w":2},
	{"k":"moth","n":"Mothkin","col":[0xb8b0c8,0xd8d0b8,0x9a9aa8],"s":[0.92,1.05],"w":2},
	{"k":"droid","n":"Droid","col":[0xb8c2cc,0xd9dde3,0xc9a86a],"s":[0.95,1.05],"w":2},
	{"k":"bulb","n":"Bulbian","col":[0xf7a6c9,0xc9a6f7,0xa6d9f7],"s":[0.74,0.86],"w":2},
	{"k":"crystal","n":"Shardling","col":[0x8ff0ff,0xc6a6ff,0xa6ffd0],"s":[1.04,1.14],"w":1},
	{"k":"saurian","n":"Saurian","col":[0x5a8a4a,0x8a9a3a,0x4a7a6a],"s":[1.02,1.15],"w":2},
	{"k":"fungi","n":"Myconid","col":[0xc84a3a,0x8a5ab0,0xd8a040],"s":[0.85,0.98],"w":2},
	{"k":"avian","n":"Aerin","col":[0x3a7bd5,0xe8e8e8,0xd8603a],"s":[0.9,1.02],"w":2},
	{"k":"squid","n":"Cephali","col":[0xc87ab0,0x7a9ad8,0xa0c8c0],"s":[0.95,1.08],"w":1}]
const SHIRT = [0xe04a4a,0x3a7bd5,0x2fae6a,0xf2c14e,0x8e5bd6,0xe8e8e8,0x2b2f3a,0xff8a3d,0x3fb7c9,0xc94f8a,0xffd2e8,0x9ee7ff]
const PANTS = [0x2b3245,0x4a3a2a,0x1d1d22,0x5a6a7a,0x6b4f3a,0x30402f,0x6a3a6a]

const VISIONS = ["In the quiet you see a star go out, and another light up to take its place.",
	"A voice like wind in wires: the balance is never still, only held.",
	"You glimpse a ship with no lights drifting past the rim. Then it's gone.",
	"Your breathing slows. Somewhere a door you didn't know was shut swings open.",
	"The sage hums. You feel lighter. Focus fully restored.",
	"A memory that isn't yours: a city of glass, singing as it falls."]
const LINES = ["Fine day on {p}, isn't it?","The {g} here is the best in the sector. Probably.","My cousin flies a {s}. Never stops talking about it.","You a pilot? The cantina always has work.","I once ate a whole space-turnip. Regrets: none.","I've lived in {c} my whole life. Well, since Tuesday.","Fuel prices again! Unbelievable.","Mind the flying cars, they never look down.","Did you know Mothkin can hear colours?","My hat has a smaller hat inside it. For emergencies.","The droids are unionising. Good for them.","Glorps make excellent soup. To eat WITH, I mean!","I'm not saying the moon is cheese. I'm saying nobody has checked.","Pirates past the outer planets. Bring flares.","The tailor here sold me a hat that hums. I love it."]
const NICE = ["Bless your engines, friend!","You're that kind pilot everyone talks about!","The Lumen would be proud of you.","Free hugs for heroes. Not really. Okay, one."]
const MEAN = ["Stay away from me!","Guards! It's that pilot!","I know what you did...","Please don't hurt me!"]
const RUMORS = ["They say the Black Citadel pays triple for jobs nobody else will touch.","A merchant out past the gas giants sells flares for half price.","Distress calls aren't always honest. Keep your guns warm.","The Order of the Lumen only takes pilots with a kind record.","Leviathan freighters carry fortunes. Pirates know it too.","Ice worlds pay well for food. Desert worlds pay well for water."]

const ITEMS = ["lucky space-sock","grandma's teleporter remote","prize-winning moon melon","singing teapot","pet rock (very shy)","antique hover-skates","holo-photo album"]
const LOOT = ["jewelled navicomputer","crate of fine spice","prototype blaster","signed starball","vault keycard"]
const GANGS = ["Rusty Spanner gang","Moonmold vermin","Snarlback thugs","Grease Rats","Void Weasels"]
const QG = ["fetch","clear","rescue","bounty","medicine","donate","deliver"]
const QB = ["steal","hit","extort","sabotage","jailbreak","smuggle"]

# ---------------------------------------------------------------- helpers
static func ih(s:int, x:int, y:int, z:int) -> float:
	var h:int = (s ^ (x * 374761393) ^ (y * 668265263) ^ (z * 1274126177)) & 0xffffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0xffffffff
	h = (h ^ (h >> 16)) & 0xffffffff
	return float(h) / 4294967296.0

static func hs(t:String) -> int:
	return t.hash() & 0x7fffffff

static func col(h:int) -> Color:
	return Color8((h >> 16) & 255, (h >> 8) & 255, h & 255)

static func shade(c:int, k:float) -> int:
	var r = clampi(int(round(((c >> 16) & 255) * k)), 0, 255)
	var g = clampi(int(round(((c >> 8) & 255) * k)), 0, 255)
	var b = clampi(int(round((c & 255) * k)), 0, 255)
	return (r << 16) | (g << 8) | b

static func hexs(c:int) -> String:
	return "#%06x" % (c & 0xffffff)

static func rng(seed_v:int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	return r

static func ri(r:RandomNumberGenerator, a:int, b:int) -> int:
	return r.randi_range(a, b)

static func pick(r:RandomNumberGenerator, arr:Array):
	return arr[r.randi_range(0, arr.size() - 1)]

static func nm(r:RandomNumberGenerator, a:int = 2, b:int = 3) -> String:
	var n := ""
	var c = r.randi_range(a, b)
	for i in c:
		n += SY[r.randi_range(0, SY.size() - 1)]
	return n.substr(0, 1).to_upper() + n.substr(1)

static func who(r:RandomNumberGenerator) -> String:
	return pick(r, FN) + " " + pick(r, LN)

static func cr(n) -> String:
	var v = int(round(float(n)))
	var s = str(absi(v))
	var out := ""
	var k := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		k += 1
		if k % 3 == 0 and i > 0:
			out = "," + out
	return ("-" if v < 0 else "") + out + " cr"

static func fd(d:float) -> String:
	if d < 1000.0:
		return "%d m" % int(maxf(0.0, d))
	return "%.1f km" % (d / 1000.0)

static func good_by_id(id:String) -> Dictionary:
	for g in GOODS:
		if g.id == id:
			return g
	return GOODS[0]

static func ship_by_id(id:String) -> Dictionary:
	for s in SHIPS:
		if s.id == id:
			return s
	return SHIPS[0]
