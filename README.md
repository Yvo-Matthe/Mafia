# Mafia: City of Families

A top-down real-time strategy game for PC. Up to four crime families (the
Corrados, Morettis, Bellinis and Vitales) fight over a big, scrolling city of
192 blocks and about 1,500 businesses, grouped into 48 districts and twelve
police precincts. Any family
can be run by a person, online, or by the computer, and families can team up.
Lean on bakeries, bars and casinos until they pay you protection, buy out the
best of them, run whole districts, recruit more muscle, keep the police off
your back (or on your payroll), and either rule the whole city or burn the
rival headquarters down.

This is a playable vertical slice built with **Godot 4.3** (GDScript, no paid
engine or assets; everything is drawn in code).

## Play it

**On Windows, no install:** download `Mafia.zip` from the
[windows-latest release](https://github.com/Yvo-Matthe/Mafia/releases/tag/windows-latest),
unzip it and double-click `Mafia.exe`. It is rebuilt automatically every time
`main` changes (see `.github/workflows/windows-build.yml`). Windows may show a
SmartScreen warning because the file isn't signed: click **More info**, then
**Run anyway**. Online play needs the host to allow Mafia through the Windows
firewall when asked.

**In a web browser (against the computer only):** the same workflow builds a
browser version, `Mafia-web.zip` in the same release. Put the unzipped files
on any web server (it needs no special server headers) and open `index.html`;
opening the file straight from disk does not work. To try it locally:
`python3 -m http.server` in the unzipped folder, then http://localhost:8000.
Online play is hidden there because browsers can't open the game's UDP
connections; use the Windows version for that. Saves and settings are kept in
the browser. Setting the repository variable `WEB_PAGES` to `on` (and Pages to
"GitHub Actions") also publishes it on GitHub Pages on every push to `main`.
To play it inside the Claude app, `python3 tools/make_artifact.py` turns
`export/web` into `export/artifact`, whose files can be a Claude artifact.

**From the source, any system:**

1. Install [Godot 4.3 or newer](https://godotengine.org/download) (standard
   build, not .NET).
2. Open Godot, choose **Import**, and pick this folder's `project.godot`.
3. Press **F5** (Run Project) and pick a mode on the title screen.

## Setting up a match

Both **Play against the computer** and **Host a game** open the lobby, which
has four seats, one per family. Each seat is **You**, a joined player,
**Computer**, **Open for a player** (online only) or **Empty**, and each
family picks a team. Families on the same team are allies: they don't fight,
don't take each other's districts, and win together. Some setups:

* 1 vs 1 against the computer (the default)
* Free-for-all against three computer families
* 2 vs 2: you and a friend against two computer families
* Three players and one computer family, everyone for themselves

Every family also gets a **colour** (ten to choose from; picking one another
family wears swaps the two), a **family name** and a **name for its boss**.
Leave a name box empty for the default family name or a random boss. Online,
the host sets up the computer families and each joined player picks their
own. The choices are kept in saved games.

## Online multiplayer (up to 4 players)

1. One player clicks **Host a game** (default port 7777). The lobby shows
   their local address. They play the blue Corrado family.
2. The others type that address into the box next to **Join** (add `:port`
   if the host changed it) and click **Join**. Each takes the next open seat.
3. The host sets the remaining seats and teams and clicks **Start the war**.
   Open seats nobody joined are left empty.

On the same home or office network this just works. Over the internet the
host must forward **UDP port 7777** on their router to their PC and share
their public IP address. A tool like Tailscale or ZeroTier avoids port
forwarding by putting both PCs on one virtual network.

The host's game runs the match, computer families included, and sends the
other players about 20 snapshots a second; their orders go back to the host.
If a player leaves mid-match, the computer takes over their family. If the
host leaves, the match ends. Online matches can't be paused.

## How to play

| Input | Action |
| --- | --- |
| Left-click / left-drag | Select a unit / box-select (Shift adds) |
| Right-click | Move, attack the enemy under the cursor, or send crew inside the business under it |
| Left-click a business | Show its details (owner, takings, takeover price) |
| T | Buy out the selected business |
| Left-click a middle lot | Start an illegal racket there (once you hold the whole block) |
| Left-click a police station or chief, then B | Bribe that precinct's chief (one of your crew must be next to him) |
| Left-click the prison, then B | Bail out your jailed crew (one of your crew must be at the gate) |
| Tab | Territory screen: income per district |
| A, then left-click | Attack-move (fight anything on the way) |
| S | Stop |
| F | Select your whole crew |
| 1 / 2 / 3 / 4 | Hire the lookout, thug, enforcer or gunman waiting in that fixed slot of the hiring board |
| 5 | Hire the hitman |
| C | Show or hide the hire menu |
| Click your HQ, then right-click | Set the rally point |
| Arrows, screen edge, middle-drag | Pan |
| Mouse wheel | Zoom |
| H or Space | Jump to your HQ |
| P | Pause (single player only) |
| F5 / F9 | Quick save / quick load |
| F10 | Save / load screen: a quick save and three slots |
| F8 | Sound on / off |
| R | After a match: play again (single player) or back to the menu (online) |

**Hidden families.** Nobody sees the whole board. Every headquarters stands
in a random district, at least three districts from the next, and stays off
your map until one of your crew walks near it. The streets are full of
ordinary people, and rival gangsters look just like them until one of your
crew is close enough to make them out: Enforcers spot them at 130, Thugs at
150, Gunmen at 260, the Hitman at 340 and the cheap, fast Lookout at 420
(the faint ring around a selected gangster), further with good Eyes, less
far against a rival with good Stealth. Allies share what they see, and a
gangster who fires a gun gives himself away to anyone within 450 for a few
seconds. Rival turf shows as
your crew last saw it, dimmed when it may be out of date. Computer families
play by the same rules and send lookouts out to find you.

**Day and night.** The city clock runs at the speed picked in the lobby: 0.5,
1 or 2 game minutes per real second (at 1, an hour takes a minute and a day 24
minutes). The streets are packed in the morning and evening rush, busy all day and almost empty in the dead of night, which makes gangsters easier to pick
out of the crowd, but everyone sees about a third less far. Every Sunday at
midnight *The City Gazette* sums up the week: who took what, who runs most
districts, the dead, the arrests and the rumours of bribes. Everything a
family earns is paid out on the hour.

**Police chiefs and the prison.** Each chief works inside his station from
7:00 to 19:00, walks home through the streets in the evening and spends the
night at home: a flat above one of the shops in his precinct, marked with a
small police sign that lights up while he's in. It is an ordinary building
you can lean on and take over; its panel tells you who lives upstairs. Indoors he can't be seen or shot, only
on the walk between. To bribe him, get one of your crew next to him or to
the door of the building he's in. Whose payroll a chief is on only
shows when one of your crew is close enough to watch him. A chief can be shot
to end a rival's deal, but the shooter is wanted at once and the precinct
waits 90 seconds for a new chief. Arrested gangsters sit in the city prison in
the middle of the map and walk home from its gate; bail them out early for
$250 a head with one of your crew at the gate. In the lobby, the police
difficulty sets how many cops walk each foot patrol: 1 on Easy, 2 on Medium,
4 on Hard.

**Blocks.** Every block is 3 x 3 lots: eight businesses facing the streets
around an empty lot in the middle. A few blocks give one of those spots
to a public building instead: a police station in the middle of every
precinct, the city prison, and City Hall. Nobody can take those over, so on
such a block the seven businesses are enough to open the middle lot. A
family's headquarters also takes a spot, but once it burns down the ruin
reopens as an ordinary business, free for anyone to take, and that block
needs all eight again. Businesses run from barbers ($40 an hour)
to casinos ($320+), and richer districts pay more.

**Taking over a business.** Select crew and right-click a business. They walk
to its front door and go inside, and while they are in there the takeover
meter fills at 12 points per second per gangster (up to 3). A free business
is yours once the meter is full; a rival's has to be drained to free first,
and one they bought out takes twice as long. Then your crew walk back out.
Gangsters inside can't be seen or shot from the street (the small hats on
the roof show who is in there), but rival crews inside the same building
shoot it out until one side is left. A business you took over pays you
protection, 40% of its takings, every hour.

**Buying out.** Click a business that pays you protection and press **T** (or
the button) to buy it out for two hours of its takings. From then on it pays
its full takings.

**Illegal rackets.** Hold all eight businesses around a block's middle lot
and the lot opens up to you (it shows "Open to the" and your family). Click
it and pick a racket:

| Racket | Cost | Pays per hour | Police raid risk per hour |
| --- | --- | --- | --- |
| Distillery | $1200 | $280 | 4% |
| Numbers Den | $1600 | $380 | 7% |
| Gambling Den | $2200 | $520 | 10% |

(Pay is before the district's wealth multiplier.) A racket only pays while
its family still holds the whole block. Each hour the police may send a
**raid squad**: four cops with red armbands walk from the precinct station
to the racket (you get a warning and a map ping, and the racket flashes
"RAID COMING"). Once they reach it they search the place for 12 seconds
(a red bar on the racket); then it shuts for 4 hours. Shoot the squad down
first and the racket stays open, but every gangster who shoots a cop is
wanted at once. If the precinct's chief is on your payroll, no raid comes,
and paying him while a squad is on its way calls it off. Click any cop on
the street to see his name, precinct and what he's doing (cops can't be
given orders). A family that takes over all eight buildings around a rival's racket
takes the racket too. Each family's home district starts with four whole
blocks, so the first rackets can open after the first payday.

**Districts.** Hold more than half the businesses in a district and you run
it: it shows your colour and pays a district bonus ($300 to $750, before the 80% income cut) every hour.
Families start with no turf, just their HQ and $1500. The **Territory** screen (Tab)
lists every district with who runs it, your protected and owned businesses,
rival holdings and what it earns you, plus a breakdown of your income.
Everything pays every hour on top of your HQ's base income ($500). Every hourly earning is then cut to 80% (INCOME_MULT in game_data.gd).

**Units.**

| Unit | Cost | HP | Damage | Range | Notes |
| --- | --- | --- | --- | --- | --- |
| Thug | $900 | 80 | 8 | short | Cheap and fast, good for grabbing blocks |
| Enforcer | $1800 | 230 | 14 | short | Slow, soaks damage |
| Gunman | $2700 | 70 | 32 | long | Fragile, hits hard from range |
| Lookout | $600 | 45 | 4 | short | Weak, but spots rivals from far off |
| Hitman | $9000 | 110 | 110 | very long (380) | The special: see below |

(Cost is the base price; better skills cost more on top.)

**The hitman.** Next to the hiring board, every headquarters has one hitman
offering his services (key **5**). He is a seasoned contract killer: every
skill at least 3 and Shooting at least 4, whatever your reputation, so he
costs $12000 or more to hire and draws one and a half times the usual wage,
about $5000 a day. A family keeps one hitman at a time, and he can't be
promoted. He shoots from 380, more than twice as far as a gunman, and one
hit kills most gangsters, but long shots don't always land: a Shooting 5
hitman lands 85% of his shots up close and 45% at full range (Shooting 4:
77% and 37%). A missed shot's tracer ends next to the target. Select him and
right-click a **police chief** or a **rival boss** to put out a contract: he
walks into range and keeps shooting until the job is done, and hits on a
chief or a boss do half as much damage again (a chief goes down in one hit,
a boss in about three). Killing a chief makes him wanted at once, and he is
fragile up close, so get him out after the job. The computer families don't
hire hitmen yet.

Headquarters have 2500 HP and a small gun that shoots units close by. Idle
crew only fight other gangsters; to hit a headquarters, order an attack on it
or attack-move past it.

**Police.** Every precinct (2 x 2 districts) has a station in the middle and
cops on the beat. Each kill gives the gangster who made it heat (a cop kill
counts double), shown as pips over its head; heat cools off by one kill every
90 seconds. At **3** the gangster is **wanted** (flashing red and blue ring):
two cops go to search the spot where it was last seen. At **5** it is
**hunted**: four cops track it wherever it goes. Cops only shoot wanted
gangsters and anyone who shoots a cop (which makes you wanted at once). A
gangster the cops bring down is **arrested**, not killed: it sits in jail for
60 seconds (still counting toward your crew cap) and then walks out of your
HQ again.

**Precinct zones.** Every precinct's border is a dashed blue band down the
street (in the paying family's colour when a chief is bought), with name
plates in its corners. The minimap shows the zones and their numbers, and the
line above the minimap names the precinct under your mouse.
Police stations, the prison, banks, City Hall (white front with columns)
and the State House (dome, in the governor's payer's colour once you know it)
all have an icon on the minimap.

**Bribes.** Click a police station (or a chief's house) and press **B** to
put its chief on your payroll ($1,800) for a game day, plus 8 hours for every
Talk point of your best talker in that precinct (96 hours at most: Talk 3
buys two days, a Fixer more than three). Press **N** (or tick the box in the panel)
to keep him on the payroll: when the deal runs out, your family pays again by
itself, as long as you have the money and haven't shot his men. While he's paid, his cops leave your gangsters
alone in that precinct, even wanted ones, and kills there add no heat. A
chief on a rival's payroll can be bought away for double. Shooting one of his
cops ends the deal, and he won't take your money again for 90 seconds.
Computer families pay off the chief when one of their gangsters is hunted.

**City Hall: mayors, the governor and elections.** The precincts are grouped
into wards of about four (Small map 1 ward, Medium 2, Large 3, Extra large 5),
each with a mayor who works at City Hall by day and walks home at night, like
the chiefs. Meet a mayor with one of your crew and pay him ($9,000, 48 hours
plus Talk) and every precinct in his ward treats you as if its chief were
paid: no arrests, no heat, no raids. The governor works at the State House
across the block and covers the whole city in one deal (1.25 x a mayor for
every ward, 72 hours). Every 4 days at noon each ward elects its mayor: most
votes (campaign gifts given at City Hall, $1,000 each, plus 1,500 per district
you run in the ward) puts your own man in until the next election, and nobody
can buy him. At City Hall you can also buy a week's **trade licence** (+25%
takings of businesses you own) or **building permit** (-25% on buy-outs) with
clean money. Click a rival's racket to **tip off the police** ($800): a raid
squad goes at once, unless its family pays the chief, mayor or governor there.

Chiefs, mayors and the governor only show on the map while your crew can see
them, and the shop they live above looks like any other until one of your
Lookouts walks close by. Computer families buy trade licences, back their
man in the election, pay the mayor of their home ward and (Medium and Hard)
tip off the police about your rackets. Help > City Hall explains it all.

**Winning.** A family whose boss is killed is out: its crew scatters and
its businesses go free. In the lobby, under **How to win**, each way to win
has its own switch, and the first goal any side reaches ends the war:

* **Last family standing**: kill every rival boss.
* **City control**: your side runs 50, 60, 75 or 100% of the 48 districts.
* **Fortune**: your side holds $50,000, $100,000 or $250,000 in cash.
* **Godfather by date**: the highest score after 1, 2 or 4 weeks wins. The
  score is cash plus $1,000 per reputation point. The Sunday newspaper prints
  the race every week.

Allies add up for every goal. The line under the top bar shows how close you
are. By default Last family standing and 100% City control are on. Even with
Last family standing off, a side with no rivals left wins. If you are knocked
out while allies fight on, you can keep watching.

**Computer families.** You are always the Corrados. Each computer family recruits continuously, defends its HQ, sends
crews of 1 to 2 into the most valuable businesses near them
(preferring ones that would complete a block or tip a district), opens the
best racket it can afford in every whole block it holds, spends spare cash
buying out the businesses it protects, and after six minutes launches an all-out assault on the
nearest enemy HQ once it has 22 men.

## Sound

Click one of your gangsters and he answers ("Yeah, boss?"); give him an order
and he confirms it ("On my way.", "Let 'em have it!", "Let's have a word with
the owner."). Each gangster keeps one of four Italian-accented voices; the boss has
his own deep voice, cops tell you to move along and chiefs ask what you want. Clicking a
building plays its own sound: a shop bell, the bank's till, a police whistle at
a station, the clank of the prison gate, a crate on a back lot and a knock on
your HQ door. Under it all the city hums: real street recordings of traffic
and people by day, and a quieter city with crickets at night.

**Game > Settings: controls and sound** has a slider for all sound, crew
voices, building clicks and street noise; **F8** (or **Game > Sound on / off**)
mutes everything. The choice is kept in `settings.cfg`.

The crew voices are spoken by the Kokoro speech model (`tools/make_voices.py`;
edit its `LINES` table to change what they say), the street noise is real
recordings (`tools/make_street.py`) and the building clicks are synthesised
(`tools/make_sounds.py`). Sources and licences are in `sounds/CREDITS.md`.

## Saving and loading

Press **F10** (or the **Save / Load** button at the top right) to save the
match into one of three slots or the quick save slot, or to load one. **F5**
quick saves and **F9** loads the quick save at any time. From the title screen,
**Load a saved game** lists the same slots. A loaded match starts paused, with
the camera where you left it; press **P** to carry on.

A save keeps everything: money, every business and its extortion meter,
district control, headquarters damage and recruit queues, every gangster and
cop with its orders and heat, who is in jail and which police chiefs are on
whose payroll. Saves are small JSON files in a `saves` folder inside the game
folder: next to `Mafia.exe`, or in the project folder when run from Godot.
Settings go beside them in `settings.cfg`. So the whole game, saves
included, is one folder you can copy to another PC or a USB stick. The load
screen shows the exact folder. If the game folder can't be written to (for
example under Program Files), the game falls back to Godot's user folder
(`%APPDATA%\Godot\app_userdata\Mafia City of Families` on Windows). Saves
from older versions, which lived there, are copied into the game folder the
first time the game starts. The game also no longer writes log files or a
shader cache there.

In an online match only the host can save. Loading a saved online match plays
it on this computer, with the computer running the other players' families.

## Project layout

```
project.godot          Engine settings (Compatibility renderer for wide PC support)
scenes/menu.tscn       Title screen (entry scene): single player, host, join
scenes/main.tscn       A match
scripts/net.gd         Autoload: lobby seats, teams, and host / client session state
scripts/menu.gd        Title screen, connecting and the match lobby
scripts/game_data.gd   All balance numbers, unit stats, city layout, business types, districts
scripts/main.gd        City building, input, orders, income, victory and network sync
scripts/district.gd    One district of 2 x 2 blocks: lays out the 3 x 3 lots, who runs it
scripts/business.gd    One business: front door, crew inside, takeover meter, buy-out, drawing
scripts/backlot.gd     A block's middle lot: unlocks with the whole block, illegal rackets, raids
scripts/unit.gd        Movement, targeting, combat and heat for one soldier
scripts/cop.gd         A cop: only goes after wanted gangsters, arrests instead of killing
scripts/police.gd      Precincts, stations, bribes and the manhunt for wanted gangsters
scripts/chief.gd       A police chief: office by day, home at night, bribes at the door
scripts/official.gd    A mayor or the governor (a chief who works at City Hall / the State House)
scripts/city_hall.gd   Wards, mayors, the governor, permits, tip-offs and elections
scripts/hq.gd          Recruitment queue, rally point, HQ defense
scripts/rival_ai.gd    Computer-run family
scripts/save_game.gd   Save slots on disk and starting a saved match
scripts/game_paths.gd  Where saves and settings live (the game folder)
scripts/hud.gd         Top bar, recruit panel, business panel, territory screen, end screen
scripts/minimap.gd     Clickable city overview
scripts/sfx.gd         Autoload: crew voices, building clicks, street noise, volume settings
sounds/                Sound files; sources and licences in sounds/CREDITS.md (tools/make_*.py)
scripts/overlay.gd     Selection box and order markers
```

## Exporting a build

In Godot: **Editor > Manage Export Templates > Download**, then
**Project > Export**, pick the Windows Desktop or Web preset (or add a macOS
or Linux one), and click **Export Project**. From the command line:
`godot --headless --export-release "Web" export/web/index.html` (needs the
`web_nothreads_release.zip` export template).

## Testing without a screen

Running with `--autoplay` puts an AI in charge of your family too and prints
the result:

```
godot --headless --fixed-fps 60 --path . -- --autoplay
# AUTOPLAY: Moretti opened a Gambling Den in Harlem Heights at 240s
# AUTOPLAY: The cops raided the Moretti Gambling Den in Harlem Heights: shut for 4 hours at 540s
# AUTOPLAY RESULT: winner=The Moretti Family after 624s (...) districts: ..., Moretti 1 (47 businesses, 47 owned, 4 whole blocks, 4 operations, $6814/hour)
```

`--win=last,control=60,fortune=100000,godfather=2` switches on only the named
ways to win, with any target (for example `--win=fortune=30000
--clock-speed=20` ends with `AUTOPLAY RESULT: ... made a fortune`).

Add `--sound-test` to click a gangster, the boss and each kind of building and
give a few orders 3 seconds in, printing the sound each one played
(`AUTOPLAY: sound test: order move -> res://sounds/voices/v4/move_2.ogg`).

Add `--politics-test` (with any `--map-size=0..3`) to list the wards, then
bribe a mayor and the governor, buy permits, campaign, hold an election and
tip off the police 8 seconds in (`AUTOPLAY: politics: ...`).

Add `--wanted-test` to make every gangster hunted two minutes in, which
exercises the police and arrests (`AUTOPLAY: police arrested ...`).

Add `--hitman-test` to have the first family's hitman go after the nearest
police chief and the second family's hitman after the first family's boss, 20
seconds in (`AUTOPLAY: ... hitman hit ...` / `missed ...`).

Add `--save-test` to quick save 90 seconds in (or 90 seconds after loading)
and quit; `--load=quick` (or `1`, `2`, `3`) starts from a save, so the two
together check that a save comes back exactly (`AUTOPLAY: saved ...` and
`AUTOPLAY: loaded save ...` print the same numbers).

`--slots=you,ai,ai,ai` sets the seats (`ai`, `open` or `closed` after the
first) and `--teams=0,0,1,1` the teams, for single player or hosting.

To test online play on one machine, start a host and one or more clients in
separate terminals. Under `--autoplay` the host starts once every open seat
is filled, the computer plays the host's family, and a simple test bot on
each client sends its orders over the network:

```
godot --headless --path . -- --host --autoplay --slots=you,open,ai,ai --teams=0,0,1,1
godot --headless --path . -- --join=127.0.0.1 --autoplay
# NET: host applied 507 orders from joined players
```
