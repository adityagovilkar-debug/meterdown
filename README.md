# Meter Down · मीटर डाउन

A top-down racer. You drive an auto-rickshaw across Pune, from Hinjewadi to Wagholi, with six people in a
three-seater, and nobody follows the rules. The aim: be the best rickshaw driver in Pune, by any means necessary.
The streets, buildings, rivers, metro and one-ways come from the real map. 10 game pixels are 1 metre.

It was called Teen Chaki until December 2026. "Meter Down" is a working name. The folder is still `teen-chaki`.

## Play

Double-click **`Meter Down.bat`**.

To open it in the Godot editor instead, run this and press **F5**:

```powershell
godot-cli open "C:\Users\Aditya\Desktop\Aditya\Claude\teen-chaki" --mode Custom
```

| Key | Does |
| --- | --- |
| W A S D or arrows | drive, brake, steer (hold brake once stopped to reverse) |
| Space | handbrake slide (swing it right round from speed for a handbrake U-turn) |
| Shift | burst, uses up josh |
| H or E | horn: some people and vehicles ahead make way (not buses; and ₹50 a honk in a no-horn zone) |
| Q or K | kick whatever is right beside you (a SurgeCab too; the mama costs you ₹100 more) |
| C or G | shout for passengers (hold it while slow) |
| X or J | spit pan masala at the vehicle ahead |
| Z | drop a lit string of fire-crackers behind you (when you have some) |
| V | the driver's hand out of the side: whoever is close behind brakes, baffled |
| Tab | map of the area, then the whole city |
| O | the map turns with you (the rickshaw always points up), or north stays up; also in the pause menu |
| N | place names on or off |
| R | restart the run |
| Esc or P | pause |
| M | music on or off |
| F or F11 | full screen |

A gamepad is mapped too, but has not been tried.

### In a browser

The same game runs in a browser at **https://adityagovilkar-debug.github.io/meterdown/**, and inside the
Meter Down page on adityagovilkar.com. Differences from the desktop game:

- The city comes over the network as you drive, in 800 m blocks. The countdown waits (it shows …) until the
  streets round you have arrived.
- There is 40% less traffic and fewer people on foot (`WEB_SHARE` in `scripts/main.gd`). With the full crowd the
  browser managed only about 30 frames a second.
- The fonts come with the game (Inter and Tiro Devanagari Sanskrit, in `fonts/`), because a browser page cannot use
  the Windows ones. The few arrows and stars those fonts lack get plain stand-ins (`Game.TO` and the rest).
- No Quit button. The save (best times, the galla) stays in that browser.
- The first visit downloads about 30 MB (the engine and the map), then each block as you reach it.

## How it works

- Reach the chequered line at the red dot on the map before the clock beats you. Yellow chevrons on the road show the way.
- **Josh** fills up when you just miss other vehicles. Spend it on a burst: 104 km/h instead of 75.
- **Bumps** cost josh. Hard ones also wear out the rickshaw, and if it gives up the run is over.
- **People** always jump clear. Making them jump costs a little josh, on the road or the footpath. The footpath is a
  short cut like any other: it costs ₹50 only if a traffic mama sees you (see Pune rules).

### How it drives

- **Four gears**, changed up by themselves at 23, 42 and 61 km/h, with a moment of no pull and a drop in the engine
  note at each. 0 to 40 km/h takes about 1.3 s, 0 to 72 about 3.8 s. Every passenger past the first makes it slower
  to pick up and a little slower at the top: with six aboard, 60 km/h takes about 3.5 s and the top is 68.
- **Drum brakes**: a full stop from 72 km/h takes about 1.2 s and 12 m. Stamp on them above 43 km/h and the wheels
  lock: a screech, black rubber on the road, and less steering until it slows. The nose dips, the passengers lurch
  forward, and the one beside the driver or the two hanging off the sides may carry on without you (about one hard
  stop in four from top speed). Hold the brake once stopped and after a moment it goes backwards.
- **Corners**: below about 30 km/h it still turns on a coin. Faster, the tyres can hold only so much (about 2.3 g):
  at top speed a full turn is about 64° a second, so brake before a chowk, or throw it into a handbrake slide (Space),
  which swings the nose round on the way it is going. Hold a hard corner fast and the back steps out a little, and the
  inside wheels come up (two wheels).
- **The map turning with you** (O): the world comes round slowly to where the rickshaw points, so a quick swerve
  hardly moves it, and the rickshaw sits low on the screen with more road above it the faster you go. The corner map
  turns with it; the big Tab maps stay north up. Your choice is remembered.

### Six seats

- The fare who hired you sits in the middle of the bench (the ★ in the seat strip under the meter). Up to five more
  fit: one either side of them, one on the driver's edge, and two hanging off the sides.
- **People waving** at the kerb ahead have a yellow glow and a tag with what they pay and where to. Stop beside
  them and they climb in. Hold **C** while slow and the driver shouts the next stop out of the window: every second
  or two somebody on the footpath nearby comes running, or tells you what they think of a sixth seat.
- Each pays at their own stop (a pin in their colour; a dart round the rickshaw when it is off screen). Slow right
  down near it and they get out and pay. Drive past it and they jump out anyway.
- **Hurling:** swerve hard, crash or fly over a speed breaker and people fly out, those hanging off the sides
  first. They land, sit dazed for a moment, and then run back after you. Stop and wait, or drive off and lose them
  (and their fare). Each flight knocks 15% off what they pay, and they may just walk off.
- The fare who hired you has to be aboard to finish. Leave them behind and the run is lost.
- Long flights are announced on the screen, and the five longest ever are kept, with who flew and on which street.

### Money

- The meter runs at roughly Pune rates: ₹26 for the first 1.5 km, then ₹17 a km. A good time earns a tip (30% for
  gold), less if the passenger is angry, nothing if they are furious.
- Shared fares are paid at each stop. Fines (the mama's, the no-horn zones, the towing van) come off the total.
- Some passengers pay extra or less for how you drove (see below): that shows up as **Passenger tips** on the
  results card.
- Everything goes into the **galla**, the cash box, shown on the stand. On a free ride it goes straight in.

### Pan masala

Pouches of pan masala lie in the road like the other pick-ups (five mouthfuls each; you start with three). **X**
spits at the nearest vehicle ahead: two-wheelers and rickshaws are shoved aside, cars a bit, buses and trucks
hardly at all. A miss leaves a red stain on the road that makes the next vehicle over it skid, and you too.

### Rival rickshaws

Rickshaws with red stripes and a saffron flag race you for people waving ("Rival coming!" on the tag, and a red
arrow at the edge of the screen while they are out of sight). Some of them are SurgeCab app cabs instead (see Pune
rules below). On a ride they come up from behind along your route:
slower than you flat out (about 58 km/h to your 75), but they do not stop for red lights, and they catch you
whenever you stop. One that gets there first haggles over the fare for two and a half seconds: stop beside them
in that time and the fare is yours. Spit on the rival or kick it out of the way and the haggling is over too.

### Tomorrow's paper

The results card comes with tomorrow's front page of the Pune Pipani, Pune's loudest newspaper, about the worst
(or best) thing you did: the longest flight, the most people crammed in, a bus spat on, a passenger left behind.

### Who gets in

About four in ten people waving are ordinary (and nearly half of those bring luggage). The rest are one of five sorts. Their tag says what they want before
you stop, and once aboard they get a line each in a list under the seat strip, which turns red and blinks when
something is going wrong. Their letter shows in the seat strip.

| Sort | What they do |
| --- | --- |
| **Aaji** (A) | Bargains the fare down to about 70% before she gets in. Then ₹5 off for wild driving: a near miss, a crash, a slap, a flight, or more than 65 km/h for three seconds (at most once every 2.5 s). Get her there calm and she blesses you: ₹10 extra. Thrown out, she walks back. She does not run. |
| **College boys** (B) | Always two, waving together; they need two free seats. They want speed: a thrills meter goes up with near misses, crashes, slaps, spits, flights and fast driving, and down when you dawdle. The tip is the thrill, up to ₹40 each. Flying out is the best part. |
| **Zopalu Kaka** (Z) | Falls asleep. On the bench he does not fly out: he rolls onto his neighbours on corners, and can shove a hanger-on off the side. At his stop, honk to wake him, or he sleeps past it and pays half. Thrown from a side seat, he sleeps where he lands: honk at him. |
| **Navardev** (G) | A groom in his pheta, late for his own wedding. The muhurat clock counts down from the moment he gets in. On time: double fare plus ₹51 shagun. Late: the plain fare, and a headline. |
| **Tourist** (T) | Films the whole ride. Views go up with everything mad you do (flights, spits, slaps, the sofa), and the tip goes with them, up to ₹150. Bored by a quiet ride. |

Which sort waves depends on the area: more Aajis in the peths, boys round Deccan, the university and Shivajinagar,
tourists in Koregaon Park, Camp and at the station and airport, sleepy kakas in office areas, grooms in the villages.

### Luggage

Nearly half of the ordinary passengers bring something, for ₹10 extra on the fare (₹30 for the sofa):

- **A sack of onions** (O) at the back. Throw its owner out, or crash hard, and onions roll all over the road. Drive
  over them slowly to pick them up; fast, you squash them and slide. Squashed onions skid traffic too. ₹2 off for
  each one lost.
- **A crate of chickens** (C). They get out the same way, but they wander and run from a fast rickshaw. Roll up
  slowly to catch them. ₹5 off for each one that gets away, ₹10 extra if you catch them all.
- **A sofa** (S) tied across the roof, sticking out past both sides. On corners it swings out and sweeps scooters,
  cycles and handcarts out of the way. Cars, buses and crashes knock it about (₹5 off each time): six knocks and it
  comes off. Its owner gets out to sit on it in the road and pays nothing. Only one sofa at a time; a full rickshaw with a sofa is slower.

The paper notices all of it: a groom on time or late, a viral video, onions across a road, chickens at large, a sofa
left on the street, a man who slept past his stop. And the tricks: metres on two wheels, a U-turn at a chowk, a
rickshaw-load that all landed back in their seats, passengers pushing to the pump, fire-crackers, a dhol-tasha crowd
in the road, a fake VIP, cows following, a hand signal nobody understood.

### Stops on the way

- **Tea stalls** (अमृततुल्य), **vada pav carts** and **public urinals** (मुतारी) stand at the kerb, with a sign over
  each and a dot on the little map. Stop beside one and wait for the ring to fill: the driver gets out and josh comes
  back. Vada pav gives the most. A cutting also makes near misses worth half as much again for 40 seconds.
- Tea has a price: the driver will need a urinal. When the bar above the dash fills (मुतारी शोधा!), no more bursts
  until you find one. The urinal gives josh back too, more the more he needed it.
- About 170 of the stalls and urinals are real, with their names from OpenStreetMap. The rest are made up, but each
  stays in the same place ride after ride.
- **Your passenger** hates every stop and shouts about it from the back seat (red bubbles: everyday Puneri swearing).
  The PASSENGER bar fills at stops, a little on hard crashes and fines, and empties slowly while you keep moving.
  If it fills up, the passenger gets out and walks, and the run is lost. Free ride has no passenger.

### Kick

Q kicks whatever is right beside you. Scooters, cycles, rival rickshaws and handcarts go flying, and the first kick
of each gives a little josh. Cars and tempos only get a dent. A bus or truck does not notice. Ambulances are left alone.

### Things in the road

Every few hundred metres something lies on the road ahead, on your side. Drive over it:

| Pick-up | Does | For |
| --- | --- | --- |
| निंबू-मिरची (lemon and chillies) | knocks do no harm | 20 s |
| प्रेशर हॉर्न (pressure horn) | the horn clears the road properly | 15 s |
| सीएनजी फुल्ल (full tank) | bursts cost no josh, even when you need a urinal | 12 s |
| जुगाड (wire and tape) | the rickshaw patched up | at once |
| दुपारी १ ते ४ (1 to 4 pm) | the whole city takes its afternoon nap and slows right down | 12 s |
| फटाक्यांची माळ (fire-crackers) | two strings; **Z** drops one behind you, lit. Whatever drives into it swerves, rival rickshaws too; people jump, cows bolt. A little josh for each | Z, up to 6 |
| ढोल-ताशा (dhol-tasha) | a loudspeaker on the roof, the music loud: traffic ahead moves over, and people near the road stop and dance, some of them in it | 14 s |
| लाल दिवा (red beacon) | a fake VIP light: everything ahead pulls over to the kerb and stops to let you by. Cows, buffalo and processions do not care | 12 s |
| गवताची पेंढी (bundle of grass) | every cow near enough follows you at a gallop, and a few come from round the corner behind. They get in the way of whoever is behind you. When it runs out they sit down wherever they are | 25 s |

### Tricks

No keys to learn for most of these: drive like a Pune rickshaw driver. They pay in josh, and in the passengers'
mood: the college boys love every one, the tourist films them, and Aaji takes ₹5 off for each.

- **Two wheels.** Hold a hard corner at more than 50 km/h for half a second and the inside wheels come up. Josh while
  you are up there; whoever sits on the high side may go over it. A quick flick of the wheel does not do it.
- **Handbrake U-turn.** Hold Space and swing it right round (about 140°) from 36 km/h or more. Josh, double at a
  chowk, and somebody always flies out.
- **Speed breaker flat out.** Over one at 54 km/h or more, everybody goes up in the air. If they all come down in
  their seats: सगळे परत जागेवर!, and josh. If not, they are in the road.
- **The hand signal (V).** It means nothing at all. Whoever is close behind brakes hard and pulls over to think.

### Out of CNG

Now and then (about one long ride in three, past 2.5 km; on a free ride, a chance every 4 km) the tank runs dry
partway. Everybody out and push, grumbling: the more of them the faster, except Aaji and a sleeping kaka, who stay
put. The chip on the left says how far the pump is and which way; it is on your route, 150 to 250 m on. Stop beside
the booth until the ring fills, then everybody back in, with a few free bursts to make up for it. A CNG cylinder
picked up from the road on the way fills it there and then. Nobody flies out while pushing.

### Pune rules

Nobody follows the rules, but some of them still count, and somebody may be watching.

- **Red lights and one-ways.** Going through a red light, or more than 14 m down a one-way the wrong way, is an
  offence. One-ways have white arrows on the road and a red no-entry disc at the wrong end; a chip says उलटी दिशा!
  while you are on one the wrong way. Nobody seen, nothing happens. A fake red beacon (the लाल दिवा pick-up) can be
  noticed too.
- **The footpath is a short cut.** Drive along it as much as you like: people jump out of the way and say what
  they think of you, and that is all. Only a mama who can see you fines you for it.
- **The traffic mama.** Four signals in ten have a mama standing at them (a मामा tag on the post, a blue square on the
  map); he sees 38 m. Elsewhere, now and then, one is already behind you on his bike (about one red light in three,
  one wrong way in two and a half, one beacon in two; never twice within 45 s). He whistles, gets on and comes after
  you, siren red and blue. Off the screen, a big dart at the edge points at him and says how far. On open roads his
  bike is quicker than you; in the narrow peth lanes he is slower, and that is where you lose him. He gives up 95 m
  behind, or 5 s out of sight, or after 55 s. If he stays beside you for most of a second he has you: you stop, he
  writes, and the fine is everything you did (₹100 red light, ₹150 wrong way, ₹200 beacon, ₹50 for driving on the
  footpath while he can see you: elsewhere the footpath costs nothing). Kicking him adds ₹100,
  spitting on him ₹50, hitting him ₹100. The hand signal (V) stops him once, puzzled. The fine comes off what the
  ride pays; on a free ride, out of the galla. Escapes and catches both make the paper.
- **SurgeCab.** White app cabs with magenta stripes and a roof sign race you for fares like the rival rickshaws, and
  more of them the newer the area (six in ten rivals among the flats, towers and IT parks, one or two in ten in the peths and
  villages). One that gets there first stands arguing about the OTP: stop beside them and the fare is yours. Spit on
  it and kick it like any rival.
- **Stray dogs.** A quarter of the dogs by the road go after a rickshaw that passes close, barking, for up to 7 s;
  after one gives up, the next waits at least 25 s. One that catches up grabs a dupatta (or a shirt) and pulls off
  whoever is hanging out on that side, or the one in the right-hand seat.
- **City buses.** They own the lane: they do not move over for your horn. Every half minute or so one swings in to
  the kerb for its stop, waits a few seconds and pulls out again, and whatever is beside it gets shoved.
- **No-horn zones.** 32 m round every hospital and school on the map, with a हॉर्न वाजवू नये board. Each honk in one
  costs ₹50; a chip says so while you are inside.
- **No parking and the towing van.** Every kilometre or so, a stretch of kerb (and some stalls) is no parking: red
  and white kerb, a sign. Stand still on it 5 s and the towing van is called. It comes from behind with its horn
  going, pulls up beside you and hooks you in under 3 s: drive off before then and you got away. Once hooked, it
  drags the rickshaw, passengers and all, at least 30 m, and that is ₹200. Red lights and one-ways it takes you
  through do not count against you.
- **Puddles.** After the rain, up to 14 puddles lie on the roads round you, half of them on your route; about a third
  are potholes full of water that jolt you. Through one faster than 32 km/h and whoever is on the footpath next to it
  gets splashed and says so.

### Long rides

- More on the road: bullock carts, tractors with sugarcane or bricks, fruit handcarts that stop where they like, an
  ambulance that everyone moves over for, the garbage tempo with its bell, buffalo herds, wedding bands and dhol-tasha
  processions on the smaller roads, school vans, and scooters with whole families on them.
- Rain now and then, after the first few minutes: the roads get slippery and everyone drives slower.

| Run | From → to | Length | Gold |
| --- | --- | --- | --- |
| First fare | Shaniwar Wada → Mandai | 1.1 km | 1:51 |
| Peth to Swargate | Appa Balwant Chowk → Swargate | 2.4 km | 4:45 |
| College crowd | Cafe Good Luck → Sancheti Chowk | 2.4 km | 4:29 |
| Station by 9:40 | Deccan Gymkhana → Pune Station | 5.1 km | 9:22 |
| Camp cutting | Pune Station → Swargate | 5.0 km | 8:48 |
| End to end | Nal Stop → Pune Station | 6.6 km | 12:20 |
| Table for four | Aundh → Balewadi High Street | 5.2 km | 11:17 |
| Late for stand-up | Shivaji Chowk, Hinjewadi → TCS Circle, Phase 3 | 7.7 km | 13:24 |
| Lake to library | Pashan Lake → University Chowk | 4.4 km | 7:40 |
| KP to the mall | German Bakery → Phoenix Marketcity | 4.8 km | 8:55 |
| Flight at 6:10 | Pune Station → Pune Airport | 7.5 km | 13:12 |
| Before the Shrewsbury runs out | Kothrud Stand → Kayani Bakery | 8.5 km | 15:33 |
| Shift change | Magarpatta City → EON IT Park | 7.9 km | 17:50 |
| Pashan to Kharadi | Pashan Gaon → EON IT Park | 20.1 km | 34:39 |
| Both ends of the city | TCS Circle, Hinjewadi → EON IT Park, Kharadi | 33.6 km | 56:48 |

**Pick your own ride** (कुठे जायचं?) goes from any of 148 places to any other, or from any road you click on the map
to any other. Wheel to zoom, drag to move. Each pair keeps its own best time.

**Free ride** has no clock.

Distances are real, so a ride right across the city takes as long as it sounds: half an hour or more.
On rides over 5 km the rickshaw takes less damage from each knock.

### Hills, highway, and what grows where

- **Hills are real**, from a satellite height map. The ground is shaded by them (lit from the north-west), and slopes
  change how the rickshaw drives: a climb takes speed and pulling power away, a descent gives some back and the
  rickshaw coasts further. Lorries and buses crawl up; scooters barely notice. A chip on the left says चढ or उतार
  and how steep it is. Steepest on the highway is about 8%, near Pashan; the hill roads of Bavdhan, Baner and
  Pashan hill go past 15%. Flat city streets read as flat: slopes under 2% are ignored, because the height map is
  only good to a metre or so.
- **The NH48 bypass** (Warje · Chandani Chowk · Bavdhan · Baner · Wakad) looks and drives like a highway: newer dark
  tar, white edge lines, a steel crash barrier on the outside and a concrete wall down the middle (both solid,
  with gaps where roads join), green signs overhead for Mumbai or Satara and the next suburbs, a lot more lorries,
  and no carts, cows or wedding bands.
- **Real land cover**, from a satellite map at 10 m: trees grow where there are trees (whole wooded hills now, not
  only beside roads), open ground is scrub, dry grass, fields or bare earth where it really is, and leaf litter
  lies under the trees. Built-up ground keeps the old dust.

### Flyovers

- **All 64 long flyovers are drivable**, 26.5 km of them: Karvenagar, Sinhagad Road, Solapur Road, Jagtap Dairy, the
  NH48 bypass ones and the rest. A flyover is a second level. Drive at its ramp, lined up with it, and the rickshaw
  goes up: about 110 m of ramp to the top, 5 m up, a climb of about 4.5% that slows you like a hill does, and the
  same back down at the far end.
- **Up on the deck** you only meet the parapets and whoever else is up there. No carts, cows, handcarts or bands go
  up. No stalls, no power-ups, no people to chase off a footpath. The deck stays solid round you, and the city
  below shows past its edges with traffic going under you.
- **Down below**, the deck turns to glass round the rickshaw, so you can always see the road under it. Its shadow
  lies to the south-east and darkens the traffic under it. The low end of each ramp is a wall and the pillars are
  solid, so you go round them; under the high part you drive straight through.
- Rides pick flyovers when they are quicker: the airport ride, Magarpatta to EON, and both long rides cross some.
  The yellow route arrows go up onto the deck with you.

## What is real and what is not

- Real: about 4,500 km of drivable roads with their one-ways and names, rivers, lakes, hills and their slopes, where
  trees, scrub, grass and fields are, parks, railway, the metro
  lines, 281,000 building outlines (161,000 from OpenStreetMap, 120,000 traced from satellite photos by Microsoft),
  about 9,600 named shops, offices, schools and temples, and all the landmarks.
- Flyovers are where the map puts them, but their height (5 m) and ramp length (110 m) are the same for all of them.
  River bridges and short humps are ordinary road; the two long underpasses are left out.
- Invented: about 59,000 small houses and sheds where neither source has an outline (mostly the old city and the
  settlements), building heights where the map has none, each single tree (only where they grow is real), parked
  vehicles, potholes, everything in the yards, the rude signboards, and what the highway signs say.
- In Hinjewadi only OpenStreetMap has buildings, so the far west is emptier than the real thing.
- The one-ways, signals, hospitals and schools are real; which signals have a mama, the no-parking stretches, the
  bus stops and the puddles are invented. SurgeCab is a made-up company.

## Numbers worth changing

| What | Where |
| --- | --- |
| Top speed, burst, push, grip | constants at the top of `scripts/player.gd` |
| Gears: where it changes up, how hard each pulls, the pause | `GEAR_TOP`, `GEAR_PULL`, `SHIFT`, `BURST_PULL` in `scripts/player.gd`; the engine note in `_engine_sound` in `scripts/main.gd` |
| Brakes: how hard, how quickly they bite, when they lock, the wait before reverse | `BRAKE`, `BRAKE_BITE`, `LOCK_SPEED`, `LOCK_STEER`, `REVERSE_WAIT` in `scripts/player.gd` |
| Cornering grip, the handbrake swing, how much the back steps out | `GRIP_TURN`, `TURN_RADIUS`, `SLIDE_GRIP`, `SETTLE_SLOW`, `SETTLE_FAST` in `scripts/player.gd` |
| Who goes flying when you stamp on the brakes | `LURCH`, `LURCH_SPEED`, `LURCH_STOP` in `scripts/seats.gd` |
| How fast the turning map comes round | `TURN_EASE`, `TURN_MOST` in `scripts/main.gd` (the screen turn itself is in `shaders/upscale.gdshader`) |
| How many vehicles, and the mix by neighbourhood | `amount`, `MIX` and `CLASS_WEIGHT` in `scripts/traffic.gd` |
| How many people, by neighbourhood | `amount` and `BUSY` in `scripts/crowd.gd` |
| **Everything anybody says** | `scripts/banter.gd`: just add a line to a list |
| How much people talk | `TALK` in `scripts/banter.gd`: the share of passing remarks shown, now 0.75 (a quarter fewer) |
| Stall josh, visit time, how many per km | `JOSH`, `VISIT`, `PER_KM` in `scripts/stalls.gd` |
| How fast the passenger loses patience, and the urinal | `TEMPER_AT_STALL`, `TEMPER_COOLS`, `PRESSURE_RISES` in `scripts/main.gd` |
| Power-ups: how long, how often | `LASTS`, `WEIGHT` in `scripts/pickups.gd`, `_gap` there for the spacing |
| Neighbourhoods, landmarks, runs, signboards | `_dev/places.py`, then rebuild the city |
| Medal times, the meter rate | `MEDAL`, `_fare` in `scripts/main.gd` (fines: `FINES` in `scripts/rules.gd`) |
| How easily people fly out, seat by seat | `HOLD`, `SWAY`, `BUMP` at the top of `scripts/seats.gd` |
| How fast they run back, when they give up, how many waving, how often a rival comes | `RUN`, `GIVE_UP`, `RIVAL_ODDS` and `_new_flaggers` in `scripts/seats.gd` |
| How hard a spit pushes each kind of vehicle | `spat_on` in `scripts/traffic.gd`; range and stains in `scripts/spit.gd` |
| How much a full rickshaw slows you | `load` in `_physics_process` in `scripts/player.gd` |
| What the paper says | `_paper` in `scripts/main.gd` |
| How often each sort waves, by area; how often people bring luggage | `ODDS`, `pick`, `BAG_ODDS`, `BAG_SHARE` in `scripts/quirks.gd` |
| Aaji's bargain and docking, the boys' thrills, the tourist's views | `_greet`, `event`, `_dock` in `scripts/seats.gd`; `THRILL`, `VIEWS`, `WILD`, `boys_tip`, `tourist_tip` in `scripts/quirks.gd` |
| What each sort pays in the end | `_fare_now` in `scripts/seats.gd` |
| The groom's muhurat (how much time he allows) | `GROOM_PACE`, `GROOM_SPARE` in `scripts/seats.gd` |
| How deeply the kaka sleeps, how far a honk reaches | `SLEEP_HOLD`, `WAKE_REACH` in `scripts/seats.gd` |
| How many onions and chickens, how slowly to pick them up | `ONIONS`, `CHICKENS`, `CATCH`, `CATCH_SPEED`, `STRAY` in `scripts/luggage.gd` |
| How wide the sofa is, how many knocks it takes, what it sweeps | `SOFA_HALF`, `SOFA_HITS`, `SWEEP_SPEED`, `_sofa` in `scripts/luggage.gd` |
| When the wheels lift on a corner | `TILT_SPEED`, `TILT_PULL`, `TILT_RISE` in `scripts/player.gd`; who goes over the high side: `HIGH_SIDE` in `scripts/seats.gd` |
| What counts as a U-turn, a breaker taken flat out, a tilt | `SPIN`, `SPIN_SPEED`, `BREAKER_FAST`, `TILT_MIN` in `scripts/tricks.gd` |
| Hand signal, fire-crackers, dhol, beacon reach | `HAND_REACH`, `HAND_WAIT`, `CRACKERS`, `FUSE`, `BURN`, `SCARE`, `DANCE_REACH`, `VIP_REACH` in `scripts/tricks.gd` |
| How fast cows follow grass, how many come | `COW_TROT` in `scripts/traffic.gd`; `COWS_CALLED` in `scripts/tricks.gd` |
| How often the tank runs dry, how far the pump is, how fast they push | `EMPTY_ODDS`, `EMPTY_RIDE`, `PUMP_NEAR`, `PUMP_FAR`, `FILL` in `scripts/tricks.gd`; `PUSHED` in `scripts/player.gd` |
| Crash damage | `_player.condition` in `scripts/main.gd` |
| How much hills slow you, or speed you up | `CLIMB`, `PULL` in `scripts/player.gd`; lorries in `_think` in `scripts/traffic.gd` |
| What counts as flat | `SLOPE_FLAT`, `SLOPE_REACH` in `scripts/city.gd` |
| How strongly hills are shaded | `relief` in `shaders/ground.gdshader` |
| Flyover height and ramp length | `tiles.FLYOVER_H` and `RAMP` in `_dev/build_city.py`, then rebuild the city |
| When you go up a ramp, or drop off a deck | `_check_level` in `scripts/player.gd` |
| How see-through a flyover is, and its shadow | `deck.gdshader` |
| The mama: how far he sees, how many posts, how fast, when he gives up, the fines | `NOTICE`, `POST_ODDS`, `POSTS_MOST`, `MAMA_TOP`, `MAMA_LANE`, `LOSE`, `LOSE_SIGHT`, `CHASE_MAX`, `FINES`, `ROAMING`, `ROAM_GAP` at the top of `scripts/rules.gd` |
| What counts as wrong way, the no-horn ring and fine | `WRONG_AFTER`, `ZONE_R`, `HORN_FINE`, `HOSPITAL`, `SCHOOL` in `scripts/rules.gd` |
| No parking: how often, how long, the van's wait, speed and fine | `NO_PARK_GAP`, `NO_PARK_HALF`, `STALL_NO_PARK`, `TOW_WAIT`, `TOW_HOOK`, `TOW_DRAG`, `TOW_AWAY`, `TOW_TOP`, `TOW_FINE` in `scripts/rules.gd` |
| Puddles: how many, how fast splashes, how far | `PUDDLES_MOST`, `PUDDLE_SPEED`, `SPLASH_REACH`, `HOLE_ODDS` in `scripts/rules.gd` |
| How many rivals are SurgeCabs, by area | `CAB_ODDS` in `scripts/seats.gd` |
| How many dogs chase, how fast, how long, the rest between | `dog_odds`, `DOG_RUN`, `DOG_NOTICE`, `DOG_LONG`, `DOG_GAP` in `scripts/crowd.gd` |
| How often buses stop | `stop_in` in `scripts/vehicle.gd` and `_think` in `scripts/traffic.gd` |

## Files

| Folder | Holds |
| --- | --- |
| `scripts/` | the game: `main` (flow, stops, kicks, power-ups, rain, money, the paper), `seats` (passengers: waving, boarding, flying out, running back, and what each sort does), `quirks` (the five sorts and the luggage: odds, names, looks, tips), `luggage` (onions, chickens and the sofa), `tricks` (two wheels, U-turns, breakers, the hand signal, fire-crackers, dhol, beacon, grass, out of CNG and the pump), `rules` (red lights, one-ways, the mama, no-horn zones, no parking and the towing van, puddles), `spit` (pan masala), `city` (road graph and routes), `streets` (drawing the city), `traffic`, `vehicle`, `crowd`, `agent`, `player`, `street_marks`, `trains` (the metro), `stalls` (tea, vada pav, urinals), `pickups` (things in the road), `banter` (all speech), `hud`, `picker` (choose a ride), `city_map` (the map pictures), `art` (all pictures, drawn in code), `game` (controls, saving, all sound, made in code) |
| `scenes/main.tscn` | the one scene |
| `shaders/` | ground, buildings, leaves, flyovers and metro, pixel upscale |
| `data/` | the built city, about 245 MB, including the heights (`terrain.bin`) and the land cover (`cover.bin`): do not edit by hand. The streets, buildings and trees are in `data/squares/`, one file per 800 m block (760 of them), with their index in `squares.bin` |
| `fonts/` | the fonts the browser version brings with it, with their licences (SIL Open Font License) |
| `export_presets.cfg`, `_dev/web.py` | the browser version: what goes in it, and the script that builds and publishes it |
| `_dev/` | the map extract and the scripts that build `data/` from it. `_dev/v1` keeps the source files of the first, small version |

Best times, the galla and the longest flights are kept in `%APPDATA%\Godot\app_userdata\Meter Down\save.cfg`.
The first time the game starts under its new name it copies the old Teen Chaki save there, and leaves the old one
where it is.

### Rebuilding the city

Needed only to change the map, the runs or the landmarks. Needs Python with `shapely`, `numpy`, `pillow` and `scipy`.
Takes about three and a half minutes. The folder at the end is for temporary files.

```powershell
cd _dev; python build_city.py "$env:TEMP\teen-chaki-work"
```

`fetch_osm.py` downloads fresh map data into `_dev/cache/` (needs `osmium` too). `fetch_terrain.py` downloads the
height map and the land cover for the map's area into `_dev/cache/` (needs `rasterio`; about 3 MB, done once);
`terrain.py` turns them into `data/terrain.bin` and `data/cover.bin`, and the full build runs it too. `stops.py` finds the real tea
stalls, vada pav places and toilets in it; run on its own it adds them to `data/city.json` without a full rebuild.

### Building the browser version

Needs Godot's standard 4.8 build (`3. Godot\Godot 4.8`): the .NET build cannot export to the web. Its web template,
`web_nothreads_release.zip` from Godot's official 4.8-stable export templates, goes in `_dev/web/templates/`
(kept out of git: 10 MB).

```powershell
python _dev/web.py build
python _dev/web.py deploy
```

`build` exports to `export/web/` and copies the city blocks next to it. `deploy` puts that on the `gh-pages` branch
and pushes it: GitHub Pages serves it a minute or two later. To try a build first on this PC, run `python _dev/serve_web.py` and open
http://localhost:8250. It gzips every file as GitHub Pages does; a plain `python -m http.server` does not, and that
hides trouble (the city blocks once failed only on the real site, because they arrived gzipped). The desktop game can also fetch
the blocks from there, as the browser does: `-- --stream http://127.0.0.1:8250/squares/`.

## Testing without playing

Switches go after `--`. The full list is at the top of `scripts/main.gd`. Test runs save nothing unless given `--save PATH`.

```bash
GODOT="/c/Users/Aditya/Desktop/Aditya/3. Godot/Godot 4.8 .NET/Godot_v4.8-stable_mono_win64_console.exe"
# let the test driver finish run 1
"$GODOT" --headless --path . -- --run 1 --auto --fast 4 --after 600 --report
# a ride between two places, by name
"$GODOT" --headless --path . -- --ride "Pashan Gaon|EON IT Park" --auto --fast 6 --after 4000 --report
# a screenshot at a real place
"$GODOT" --path . --resolution 1920x1080 -- --run 0 --geo 18.5195,73.8553 --after 4 --shot "C:/path/shot.png"
# driving feel on an empty highway: pull away, then stamp on the brakes; --every 0.25 traces four times a second
# (the trace shows heading, gear, the body's pitch and whether the wheels are locked); --turn-map turns the map
"$GODOT" --headless --path . -- --run 0 --geo 18.5540,73.7713,71 --traffic 0 --no-flaggers --seats 5 --hold accelerate@1-6 --hold brake@6-9 --trace --every 0.25 --after 10 --report
"$GODOT" --path . --resolution 1920x1080 -- --run 2 --auto --seats 3 --turn-map --after 14 --shot "C:/path/shot.png"
# on the highway, heading north; --trace prints the height and slope every half second
"$GODOT" --path . --resolution 1920x1080 -- --run 0 --geo 18.5540,73.7713,71 --hold accelerate --after 6 --trace --shot "C:/path/shot.png"
# the test driver stops at stalls now and then; or kicks whatever it can
"$GODOT" --headless --path . -- --run 4 --auto --stops --fast 6 --after 900 --report
"$GODOT" --headless --path . -- --run 1 --auto --kicks --after 60 --report
# up and over flyover N (0 to 49) and down the far side; --trace shows level=1 and the height while up there
"$GODOT" --path . --resolution 1920x1080 -- --deck 20 --auto --after 30 --trace --shot "C:/path/shot.png"
# five extra passengers and a hard crash at 7 s: watch them fly and run back
"$GODOT" --path . --resolution 1920x1080 -- --run 1 --auto --seats 5 --hurl 7 --no-flaggers --after 11 --shot "C:/path/shot.png"
# the test driver stops for people waving and spits at everything; the report adds seats and money lines
"$GODOT" --headless --path . -- --run 2 --auto --flag --spit --fast 4 --after 300 --report
# passengers of chosen sorts, in turn (0 plain, 1 Aaji, 2 college boys, 3 sleepy kaka, 4 groom, 5 tourist)
"$GODOT" --path . --resolution 1920x1080 -- --run 1 --auto --seats 5 --quirk 1,2,3,4,5 --no-flaggers --after 9 --shot "C:/path/shot.png"
# ordinary passengers with luggage (1 onions, 2 chickens, 3 sofa), thrown out at 3 s; --traffic 0 empties the roads
"$GODOT" --path . --resolution 1920x1080 -- --run 1 --auto --traffic 0 --seats 2 --bag 1,2 --hurl 3 --no-flaggers --after 5.5 --shot "C:/path/shot.png"
# everybody waving is a sleepy kaka; --honk makes the test driver honk to wake him at his stop
"$GODOT" --headless --path . -- --run 2 --auto --flag --quirk 3 --honk --fast 4 --after 420 --report
# Phase C: out of CNG at 3 s (pushing, the pump); a dhol-tasha (7), a red beacon (8) or grass (9) from the start
"$GODOT" --headless --path . -- --run 5 --auto --empty 3 --seats 3 --fast 4 --after 60 --report
"$GODOT" --path . --resolution 1920x1080 -- --run 5 --auto --power 7 --after 9 --shot "C:/path/shot.png"
# fire-crackers: the test driver drops them whenever something is close behind; --signal puts its hand out instead
"$GODOT" --headless --path . -- --run 5 --auto --crackers 6 --drop --fast 4 --after 60 --report
# a handbrake U-turn once it is going fast after 10 s; a speed breaker taken at 210 px/s (75 km/h) with six aboard
"$GODOT" --headless --path . -- --run 5 --auto --uturn 10 --seats 3 --fast 4 --after 50 --report
"$GODOT" --headless --path . -- --run 5 --seats 5 --breaker 210 --hold accelerate --traffic 0 --no-flaggers --after 6 --report
# up on two wheels: flat out on the highway, then hard left for half a second
"$GODOT" --headless --path . -- --run 0 --geo 18.5540,73.7713,71 --seats 5 --traffic 0 --hold accelerate --hold left@5-5.6 --after 9 --report
# the results card and the newspaper, after a crash and some spitting
"$GODOT" --path . --resolution 1920x1080 -- --run 1 --auto --seats 4 --hurl 6 --spit --finish 16 --after 18 --shot "C:/path/shot.png"
# the browser version's fonts and thinner traffic, on the desktop; the city fetched over HTTP as in a browser
"$GODOT" --path . --resolution 1920x1080 -- --run 3 --webfonts --web --after 5 --shot "C:/path/shot.png"
"$GODOT" --path . --resolution 1920x1080 -- --run 3 --auto --stream http://127.0.0.1:8250/squares/ --after 20 --shot "C:/path/shot.png"
# on the footpath at 1.2 s, holding the throttle: people jump, nobody fines you (add --mama red to have one watching)
"$GODOT" --headless --path . -- --run 3 --onfoot --hold accelerate --fast 4 --after 20 --report
# Phase D: a mama comes after you at 2 s (red, wrong or beacon); a mama at every signal; wrong way on a one-way
"$GODOT" --headless --path . -- --run 3 --auto --mama red --fast 4 --after 30 --report
"$GODOT" --headless --path . -- --run 5 --auto --post --fast 4 --after 120 --report
"$GODOT" --path . --resolution 1920x1080 -- --run 3 --wrong --hold accelerate --after 3.4 --shot "C:/path/shot.png"
# no parking where the rickshaw stands at 1 s, and the van; by a hospital or school, honking
"$GODOT" --headless --path . -- --run 3 --tow 1 --seats 2 --fast 4 --after 45 --report
"$GODOT" --headless --path . -- --run 3 --zone --after 4 --report
# puddles; every rival a SurgeCab; every dog after you; lots of buses (--mix 7: kind 7 is BUS in scripts/agent.gd)
"$GODOT" --headless --path . -- --run 5 --auto --puddles --fast 4 --after 100 --report
"$GODOT" --headless --path . -- --run 5 --auto --cab --rivals --flag --fast 4 --after 150 --report
"$GODOT" --headless --path . -- --run 3 --auto --dog --seats 4 --fast 4 --after 60 --report
"$GODOT" --headless --path . -- --run 5 --auto --mix 7 --fast 4 --after 90 --report
# parked at a stall, an angry passenger, in the rain, with a power-up, with a lot of one kind of vehicle
"$GODOT" --path . --resolution 1920x1080 -- --run 4 --stall 0 --temper 0.6 --rain --power 2 --mix 17 --after 4 --shot "C:/path/shot.png"
```

The report also counts the speech bubbles shown a minute (`--talk X` tries another share), and how many metres of the
ride's route go over flyovers. A `tricks:` line gives the best metres on two wheels, U-turns, clean landings over
breakers, vehicles swerving at fire-crackers, dancers, vehicles pulled over, cows following, people baffled by the
hand, and how far they pushed. A `rules:` line gives mama posts, chases, escapes, catches, fines, metres the wrong
way, no-horn fines, tows and getaways, puddles and splashes; a `streets:` line counts cabs beaten and lost, bus shoves
and dog grabs. With `--shot` it also says where the rickshaw is on the screen. Test runs silence every
sound a moment before quitting, so Godot's leak warnings at exit mean a real leak.

## Credit

Map data © OpenStreetMap contributors, and building outlines from Microsoft Global ML Building Footprints. Both are
under the Open Database License (ODbL).

Heights: Copernicus DEM GLO-30, © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018, provided under
COPERNICUS by the European Union and ESA; all rights reserved.

Land cover: © ESA WorldCover project 2021 / contains modified Copernicus Sentinel data (2021) processed by ESA
WorldCover consortium, under CC BY 4.0.

Fonts in the browser version: Inter (© The Inter Project Authors) and Tiro Devanagari Sanskrit (© The Indigo Project Authors),
both under the SIL Open Font License 1.1; the licences are in `fonts/` and, on the web, in `licenses/`.

Keep these credits, and the lines on the title screen, if the game is ever shared.
