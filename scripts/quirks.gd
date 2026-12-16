class_name Quirks
extends RefCounted
## Who your passengers are, beyond where they are going. Most are ordinary; some are not, and each of
## those wants something different from the ride, so a full rickshaw pulls you several ways at once:
##   Aaji        bargains the fare down before she gets in, and docks ₹5 for wild driving (at most every 2.5 s).
##               Drive her gently and she blesses you with a little extra. Thrown out, she walks back.
##   College boy wants speed, cheers every near miss and every flight (his own too), and tips for it.
##               They come in pairs, and will not be split up.
##   Sleepy kaka nods off as soon as he sits. Swerves and bumps do not move him, but he rolls onto
##               whoever is beside him, and shoves a hanger-on clean out. Honk at his stop to wake him,
##               or he sleeps past it and pays half. Thrown out, he goes on sleeping in the road.
##   Groom       late for his own wedding: a countdown to the muhurat. Get him there in time and he pays
##               double, plus ₹51 shagun. Flights do not bother him. Being late does.
##   Tourist     films the whole ride. Every near miss, flight, spit, kick and slap is more views, and
##               the views are the tip.
## Plain passengers sometimes bring luggage (see Luggage): a sack of onions, a crate of chickens, a sofa.

enum Kind { PLAIN, AAJI, BOYS, SLEEPER, GROOM, TOURIST }
enum Bag { NONE, ONIONS, CHICKENS, SOFA }

## Out of the total, how often each sort waves you down (in the order of Kind). The neighbourhood shifts it.
const ODDS: Array[float] = [36.0, 13.0, 13.0, 12.0, 9.0, 10.0]
## A plain passenger has luggage this often; then which (in the order of Bag, from ONIONS).
const BAG_ODDS := 0.45
const BAG_SHARE: Array[float] = [0.4, 0.35, 0.25]
## What luggage adds to the fare, in the order of Bag.
const BAG_FEE: Array[int] = [0, 10, 10, 30]

const LABEL: Array[String] = ["", "Aaji", "College boy", "Sleepy kaka", "Groom", "Tourist"]
const BAG_LABEL: Array[String] = ["", "Onion sack", "Chicken crate", "Sofa on the roof"]
## What they want, in a few words, for the tag over somebody waving.
const WANTS: Array[String] = ["", "Bargains. Hates wild driving", "Wants speed. Tips for thrills", "Sleeps. Honk at his stop", "Late for his own wedding!", "Filming you. Tips for chaos"]
const BAG_WANTS: Array[String] = ["", "Don't spill the onions", "Don't let the chickens out", "Sofa sticks out. Mind the corners"]

## What each sort of thing that happens is worth: views for a tourist's video, and thrills for college boys.
const VIEWS := {"near": 1500.0, "crash": 2500.0, "bump": 1000.0, "spit": 4000.0, "kick": 3000.0, "slap": 5000.0, "sofa": 4000.0, "fly": 1000.0, "spill": 6000.0, "swerve": 800.0,
	"tilt": 5000.0, "tilt_fly": 2000.0, "uturn": 6000.0, "breaker": 2500.0, "landed": 7000.0, "crackers": 4500.0, "dance": 3500.0, "beacon": 2000.0, "cows": 3000.0, "signal": 1500.0, "push": 2500.0}
const THRILL := {"near": 0.045, "crash": 0.03, "bump": 0.04, "spit": 0.07, "kick": 0.06, "slap": 0.10, "sofa": 0.08, "fly": 0.012, "spill": 0.05, "swerve": 0.03,
	"tilt": 0.10, "tilt_fly": 0.02, "uturn": 0.12, "breaker": 0.05, "landed": 0.10, "crackers": 0.09, "dance": 0.06, "beacon": 0.05, "cows": 0.04, "signal": 0.03}
## The things that make Aaji knock ₹5 off (a pile-up counts once).
const WILD: Array[String] = ["near", "crash", "bump", "spit", "kick", "slap", "sofa", "fly", "swerve", "tilt", "uturn", "breaker", "landed", "crackers"]

const TEES: Array[String] = ["#e0662c", "#2f8acb", "#d8305a", "#27a37a", "#f2c62a", "#7a4fd0"]
const BOYS_NAMES: Array[String] = ["Chintu", "Bunty", "Sunny", "Montya", "Golu", "Raju"]
const TOURIST_NAMES: Array[String] = ["Lars", "Emma", "Marco", "Sophie", "Tom", "Yuki"]
const BAG_NAMES: Array[String] = ["", "Kanda Mama", "Kombdi Kaka", "Sofa Dada"]


## Which sort of passenger waves you down here.
static func pick(zone: int, area: String) -> int:
	var w := ODDS.duplicate()
	match zone:
		City.Zone.PETH:
			w[Kind.AAJI] *= 2.0
		City.Zone.OFFICE, City.Zone.TOWERS:
			w[Kind.SLEEPER] *= 1.6
		City.Zone.CANTONMENT, City.Zone.CAMP:
			w[Kind.TOURIST] *= 2.0
		City.Zone.VILLAGE:
			w[Kind.GROOM] *= 1.6
	if area in ["Koregaon Park", "Camp", "Kalyani Nagar", "Pune Airport", "Pune Station"]:
		w[Kind.TOURIST] *= 3.0
	if area in ["Deccan Gymkhana", "University", "Shivajinagar", "Erandwane", "Model Colony", "Karve Nagar"]:
		w[Kind.BOYS] *= 2.0
	var total := 0.0
	for x in w:
		total += x
	var r := randf() * total
	for k in w.size():
		r -= w[k]
		if r <= 0.0:
			return k
	return Kind.PLAIN


## Luggage for a plain passenger, or none. no_sofa: one is already on the roof.
static func pick_bag(no_sofa: bool) -> int:
	if randf() > BAG_ODDS:
		return Bag.NONE
	var r := randf()
	var b := Bag.ONIONS if r < BAG_SHARE[0] else (Bag.CHICKENS if r < BAG_SHARE[0] + BAG_SHARE[1] else Bag.SOFA)
	if b == Bag.SOFA and no_sofa:
		b = Bag.ONIONS
	return b


## Dress somebody for their part: four poses (Art.person) and what to call them.
static func dress(r: Variant, kind: int) -> void:
	var cloth := ""
	var second := ""
	var hair := "#1f1715"
	var pack := ""
	var skin := "#a9734f"
	match kind:
		Kind.AAJI:
			var pair: Array = Crowd.SARIS.pick_random()
			cloth = pair[0]
			second = pair[1]
			hair = "#e8e4d8"
			r.who = "Aaji"
		Kind.BOYS:
			cloth = TEES.pick_random()
			pack = Crowd.PACKS.pick_random()
			r.who = BOYS_NAMES.pick_random()
		Kind.SLEEPER:
			cloth = "#e8e2d2"
			hair = "#6f6a66"
			r.who = "Zopalu Kaka"
		Kind.GROOM:
			cloth = "#f3e2b0"           # a cream sherwani,
			second = "#c8342c"          # a red stole,
			hair = "#ff8a1c"            # and a saffron pheta, its tail behind
			r.who = "Navardev"
		Kind.TOURIST:
			cloth = ["#3fa7d6", "#f2f0ea", "#8fc26a"].pick_random()
			hair = ["#f0d68a", "#c9783a", "#e8c070"].pick_random()
			pack = "#e0662c"            # a backpack bigger than they are
			skin = "#e9b49a"            # and a sunburn
			r.who = TOURIST_NAMES.pick_random()
		_:
			return
	r.looks = []
	for k in 4:
		r.looks.append(Art.person(cloth, second, hair, k, pack, skin))


## Name and description for whoever carries this luggage.
static func bag_name(bag: int) -> String:
	return BAG_NAMES[bag]


## What a rider is called on the HUD: their sort, or their luggage.
static func label(r: Variant) -> String:
	if r.quirk != Kind.PLAIN:
		return LABEL[r.quirk]
	return BAG_LABEL[r.bag]


## One line on how a rider's quirk stands, for the list under the seats.
static func status(r: Variant) -> String:
	var parts := PackedStringArray()
	match r.quirk:
		Kind.AAJI:
			var pays := maxi(5, r.fare - r.cut)
			parts.append(("pays ₹%d, −₹%d for your driving" % [pays, r.cut]) if r.cut > 0 else "pays ₹%d. Calm so far: blessing +₹10" % pays)
		Kind.BOYS:
			parts.append("thrills %d%%  tip ₹%d" % [roundi(r.hype * 100.0), boys_tip(r)])
		Kind.SLEEPER:
			if r.missed:
				parts.append("slept past his stop! Half fare")
			elif r.asleep and r.state != 2:
				parts.append("asleep in the road. Honk!")          # 2: Seats.State.SEATED
			elif r.asleep:
				parts.append("asleep. Honk at his stop")
			else:
				parts.append("awake, for now")
		Kind.GROOM:
			if r.late:
				parts.append("LATE for the muhurat")
			else:
				parts.append("muhurat in %s  double fare + shagun" % Hud.clock(maxf(r.due, 0.0)).get_slice(".", 0))
		Kind.TOURIST:
			parts.append(Game.DOT + " REC %s views  tip ₹%d" % [views_text(r.views), tourist_tip(r)])
	match r.bag:
		Bag.ONIONS:
			parts.append(("%d onions on the road" % r.bag_loose) if r.bag_loose > 0 else ("%d onions squashed" % r.bag_lost if r.bag_lost > 0 else "onions all in the sack"))
		Bag.CHICKENS:
			parts.append(("%d chickens loose!" % r.bag_loose) if r.bag_loose > 0 else ("%d chickens ran off" % r.bag_lost if r.bag_lost > 0 else "chickens all in the crate"))
		Bag.SOFA:
			parts.append("sofa: %d knocks left" % maxi(0, Luggage.SOFA_HITS - r.bag_lost))
	return "  ".join(parts)


static func views_text(v: float) -> String:
	if v >= 100000.0:
		return "%.1f lakh" % (v / 100000.0)
	if v >= 1000.0:
		return "%.1fk" % (v / 1000.0)
	return str(roundi(v))


static func boys_tip(r: Variant) -> int:
	return int(snappedf(r.hype * 40.0, 5.0))


static func tourist_tip(r: Variant) -> int:
	return mini(150, int(snappedf(r.views / 1000.0, 5.0)))
