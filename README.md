# CF Wraith ARS 2X
The **Wraith ARS 2X** (Wraith Advanced Radar System) is a realistic police radar that takes heavy inspiration from the real Stalker DSR 2X radar system. It includes a plethora of features from the DSR 2X such as the new operator menu, to improve the realism and experience whilst using the newest instalment from the collection of Wraith radar systems. Previously with WraithRS, vehicle speeds were only displayed in the target window, with no priority to certain vehicles (such as large and slower vehicles, or smaller and faster vehicles). Each antenna displays its fastest live target and retains a five-second peak capture that can be locked. Alongside the new radar system is also a plate reader that scans in front and behind the patrol vehicle, a BOLO plate can also be set, but developers can also hook into the scanner to link it into other resources.

## Installation
Installing the Wraith ARS 2X into your FiveM can be done by following the listed steps below. 
1. Download the latest version of the resource from [here](https://github.com/WolfKnight98/wk_wars2x/releases)
2. Open the zip file and place the `cf_wars2x` folder into your server's resource folder
3. Open up your server configuration file and add `ensure cf_wars2x` to your resource start list 

It's now installed! When you boot your server you should see a Wraith ARS 2X message as well as the version check message. 

## Default key binds
Although these can be viewed ingame through the operator manual, the default key binds are listed below. 
| Action                    | Key                       | Description |
| ------------------------- | ------------------------- | ----------- |
| Open remote               | F5                        | Opens the remote control, this only works if you are the driver of a police vehicle (must have the vehicle class VC_EMERGENCY). |
| Close remote              | ESC or right mouse button | Closes the remote/all of the displayed UI elements, and returns focus to the game. |
| Lock/unlock front antenna | Numpad 8                  | Locks the current speed of the front antenna. If there is a fast speed displayed, the system will lock the fast speed. Otherwise it will lock the strong speed. When you lock a speed, the radar will audibly tell you which antenna is being locked, and the relative direction of the target compared to the patrol vehicle (e.g. "Front Closing"). |
| Lock/unlock rear antenna  | Numpad 5                  | Locks the current speed of the rear antenna. If there is a fast speed displayed, the system will lock the fast speed. Otherwise it will lock the strong speed. When you lock a speed, the radar will audibly tell you which antenna is being locked, and the relative direction of the target compared to the patrol vehicle (e.g. "Rear Away"). |
| Lock/unlock front plate   | Numpad 9                  | Locks the plate currently caught by the front plate reader, an audible beep will also be heard unless the plate reader audio option in the operator menu is changed. |
| Lock/unlock rear plate    | Numpad 6                  | Locks the plate currently caught by the rear plate reader, an audible beep will also be heard unless the plate reader audio option in the operator menu is changed. |
| Toggle keylock            | L                         | Toggles the keylock state. When enabled, none of the keybinds will work until keylock is toggled again. |

On the remote, press **AUTO** beside the front or rear antenna to enable SAME and OPP together for that antenna. Both indicator lights illuminate, and the AUTO button turns blue. The individual SAME and OPP buttons remain independent switches; pressing either changes only that direction on that antenna.

## Script configuration
All of the configuration for the Wraith ARS 2X is done inside the `config.lua` file, below is a copy of the configuration file. All of the options have comments to describe what they do, along with the available options you can set. You have the ability to change the key binds for the large and small key set, the default operator menu options, and the default UI element scale and safezone. 
```lua
-- Radar fast limit locking
-- When enabled, the player will be able to define a fast limit within the radar's menu, when a vehicle
-- exceeds the fast limit, it will be locked into the fast box. Default setting is disabled to maintain realism
CONFIG.allow_fast_limit = true

-- Radar only lock players with auto fast locking
-- When enabled, the radar will only automatically lock a speed if the caught vehicle has a real player in it.
CONFIG.only_lock_players = false

-- In-game first time quick start video
-- When enabled, the player will be asked if they'd like to view the quick start video the first time they
-- open the remote.
CONFIG.allow_quick_start_video = true

-- Allow passenger view
-- When enabled, the front seat passenger will be able to view the radar and plate reader from their end.
CONFIG.allow_passenger_view = true

-- Allow passenger control
-- Dependent on CONFIG.allow_passenger_view. When enabled, the front seat passenger will be able to open the
-- radar remote and control the radar and plate reader for themself and the driver.
CONFIG.allow_passenger_control = true

-- Set this to true if you use Sonoran CAD with the WraithV2 plugin
CONFIG.use_sonorancad = false

-- Sets the defaults of all keybinds
-- These keybinds can be changed by each person in their GTA Settings->Keybinds->FiveM
CONFIG.keyDefaults =
{
	-- Remote control key
	remote_control = "f5",

	-- Radar key lock key
	key_lock = "l",

	-- Radar front antenna lock/unlock Key
	front_lock = "numpad8",

	-- Radar rear antenna lock/unlock Key
	rear_lock = "numpad5",

	-- Plate reader front lock/unlock Key
	plate_front_lock = "numpad9",

	-- Plate reader rear lock/unlock Key
	plate_rear_lock = "numpad6"
}

-- Here you can change the default values for the operator menu, do note, if any of these values are not
-- one of the options listed, the script will not work.
CONFIG.menuDefaults =
{
	-- Should the system calculate and display faster targets
	-- Options: true or false
	["fastDisplay"] = true,

	-- Sensitivity for each radar mode, this changes how far the antennas will detect vehicles
	-- Options: 0.2, 0.4, 0.6, 0.8, 1.0
	["same"] = 0.6,
	["opp"] = 0.6,

	-- The volume of the audible beep
	-- Options: 0.0, 0.2, 0.4, 0.6, 0.8, 1.0
	["beep"] = 0.6,

	-- The volume of the verbal lock confirmation
	-- Options: 0.0, 0.2, 0.4, 0.6, 0.8, 1.0
	["voice"] = 0.6,

	-- The volume of the plate reader audio
	-- Options: 0.0, 0.2, 0.4, 0.6, 0.8, 1.0
	["plateAudio"] = 0.6,

	-- The speed unit used in conversions
	-- Options: mph or kmh
	["speedType"] = "mph",

	-- The state for automatic speed locking. This requires CONFIG.allow_fast_limit to be true.
	-- Options: true or false
	["fastLock"] = false,

	-- The speed limit required for automatic speed locking. This requires CONFIG.allow_fast_limit to be true.
	-- Options: 0 to 200
	["fastLimit"] = 60
}

-- Here you can change the default scale of the UI elements, as well as the safezone size
CONFIG.uiDefaults =
{
	-- The default scale of the UI elements.
	-- Options: 0.25 - 2.5
	scale =
	{
		radar = 0.75,
		remote = 0.75,
		plateReader = 0.75
	},

	-- The safezone size, must be a multiple of 5.
	-- Options: 0 - 100
	safezone = 20
}
```

## Suggestions
If there is an improvement that you think should be made, open a pull request with your modified code, I will then review your request and either accept/deny it. Code in a pull request should be well formatted and commented, it will make it much easier for others to read and understand. In the event that you want to suggest something, but don't know how to code, open an issue with the enhancement tag and then fully describe your suggestion. 

## Reporting issues/bugs
Open an issue if you encounter any problems with the resource, if applicable, try to include detailed information on the issue and how to reproduce it. This will make it much easier to find and fix. 
## Directional radar acquisition

`CONFIG.radarEngine` configures independent front and rear antenna positions and
profiles. K (24.150 GHz) and Ka (33.8, 34.7, and 35.5 GHz) have independently
editable beam widths, power, receiver sensitivity, range, and off-axis attenuation.
The different defaults are **gameplay approximations**, not calibrated equipment
specifications or claims of physical RF accuracy. There is no inherent K/Ka
superiority rule. The operator menu's same/opp sensitivity settings scale profile
range. Each antenna only reads vehicles on its own side of the patrol vehicle.
The orange display shows the current fastest eligible return; the red display holds the
fastest line-of-sight reading for five seconds, refreshed when a faster reading
is captured. Lock preserves the displayed captured speed until unlocked. Actual
range is limited by client vehicle streaming and collision availability. Existing
KVPs, UI, remote controls, locking, sync packets, plate reader,
Sonoran CAD and XS-PoliceSystem adapters are retained.

The engine samples the relative velocity along the antenna-to-target direction,
then adds the patrol vehicle's velocity along that same direction. The magnitude
is displayed as target speed; the relative radial sign determines closing or
receding. The antenna world position rotates with the cruiser, and its heading
controls the cone. Cosine error depends on the angle between target travel and the
actual antenna-to-target line, so an angled cruiser and road geometry affect the
reading without a separate cruiser-heading multiplier. A vehicle traveling off-axis
can read lower than its ground speed. Opposite mode selects targets closing on
the cruiser; same mode selects targets moving away, using relative radial motion.
When motion is nearly perpendicular to the line of sight, either mode accepts it:
the closing/receding sign can flip as a crossing vehicle passes the beam axis.
This is not a road-lane or road-graph model,
so tight bends, stopped or reversing vehicles and intersections need in-game
assessment. Direction modes now describe traffic movement rather than the old
fixed detection lines.

Two asynchronous, laterally separated shape tests check each eligible target.
One completed clear sample establishes partial visibility; both blocked samples
reject the target. Pending tests finish even when a vehicle moves, and refreshes
are started in pairs. A previous result is usable for at most 250 ms while a
refresh is pending; movement requests a refresh without canceling one already in
flight. Results taking longer than the cache lifetime are discarded. This bounded
cache can briefly retain a clear result after a vehicle moves behind an obstacle;
fully blocked completed tests clear it immediately. Current targets receive probe
priority. FiveM shape tests have limited range for some entity types, so distant
entity obstructions may not be detected even when the target is streamed in.

Signal strength includes size, distance, beam angle, profile characteristics
and obstruction; acquisition and release use separate thresholds. Each antenna
selects the fastest eligible live reading for orange and automatic locking. The red display is a historical five-second peak capture, not
a current-vehicle measurement; manual lock can preserve it. Automatic lock checks
the actual live target and locks that target’s speed. Live readings clear when
controls change, targets disappear, identity checks fail or the reading expires;
locked speeds remain in Wraith’s lock state.
Identity checks use entity existence, type, model and network ID when available;
recycling an unnetworked handle for the same model cannot be identified perfectly.

The operator menu's `dOP AUd` setting controls the live Doppler tone volume
(Off or levels 1–5). Front and rear live targets produce independent tones
based on the displayed measured speed and the configured frequency; historical fast
captures and locks do not continue to produce audio. Frequencies below 20 Hz are
muted and frequencies above 18 kHz are capped for audio playback. Existing saved
operator settings retain their values and receive the new default volume. If the
browser suspends audio, interact with the radar remote; audio startup errors are
reported in F8.

The default beam width is 30 degrees total, or 15 degrees on each side of the
antenna axis. This is separate from the angle between a target’s direction of travel
and the line to the antenna: near-perpendicular travel yields a small radial speed.

The fixed cone also checks target vehicle bounds when its center falls outside
the beam or overlaps the antenna origin. Edge and center samples allow a partially
intersecting vehicle to be detected, including very close following traffic; the
selected beam point is used for the radial speed calculation. A clear
line-of-sight sample remains required.

Admins can toggle `/radardebug` to compare each antenna's selected live target. The overlay shows plate, actual velocity magnitude, live radar
speed and the acute angle between target velocity and antenna-to-target line.
It also draws the horizontal cone preview in the world: cyan for the front antenna and orange for the rear, only while each is transmitting. The preview is capped at 250 metres for readability; the actual range can be longer and depends on the selected mode and sensitivity.
The engine's target line-of-sight checks are shown in green (clear), red (blocked), and yellow (pending). Collision-probe lines stop at the reported hit point; other visibility failures use a red line to the target. A short-lived result may be reused during a refresh.
Purple lines identify filtered candidates; the overlay lists up to three nearby blocked, pending, or filtered targets and their reasons. A moving target with no radial speed may be tracked as zero, with no direction indicated; this does not measure its ground speed.
Speeds use the radar's selected mph/km/h setting and are sampled at slightly
different instants; fast captures and locked historical speeds are not live
targets. The command requires one of the server ACE permissions
`command.radardebug`, `cf_admin.manage`, `group.admin`, or `admin`.

Discovery enumerates streamed vehicles once per `discoveryInterval` while the
radar is active and filters by range. The default 8 ms processing interval targets
approximately 120 updates per second, subject to client frame timing and workload;
discovery runs every 50 ms and LOS refreshes every 25 ms. Return processing runs at
`processingInterval`; obstruction probes start only after field and mode filtering,
are cached, and each antenna has its own rotating candidate queue and full
`maxProbesPerTick` allowance. With both transmitting, up to twice that number of
probe starts can occur per cycle. Each antenna also has its own cap on
outstanding handles, including abandoned tests awaiting completion.
Under dense traffic this bounds shape-test starts but can delay acquisition or
refresh enough for readings to disappear; tune the budget, intervals and cache
age together after profiling on the actual server and client hardware. This is a
work budget, not a measured performance guarantee.

Client resources can call `exports.cf_wars2x:GetRadarTransmissions()` to obtain a
local snapshot of the current vehicle's antennas. Entries include `vehicle`,
`antenna`, world `position` and `direction`, `band`, `frequencyGHz`, `power`,
`beamWidth`, `offAxis`, `range`, `sensitivity`, `profile`, and `transmitting`. This is local
client state, not a server-wide registry or network replication mechanism. The
snapshot does not require a target. `exports.cf_wars2x:SetRadarAntennaProfile(ant,
profile)` selects a configured profile locally and returns whether it was accepted;
this selection is not persisted or synchronized to passengers. Passenger clients
continue to compute their own live returns, while existing lock packets carry the
locking operator's reading to the other occupant.

### Validation and remaining live checks

Run `python3 tests/run.py` from the repository root with the Lua 5.4 shared library
installed. The offline suite uses mocked game natives and covers radial measurements,
traffic classification, signal thresholds, fastest-target selection, obstruction
categories and partial occlusion, acquisition and loss, separate antennas, bounded
probe scheduling in simulated dense traffic, Wraith lock behavior, and passenger
lock handlers. It does not simulate GTA collision behavior or establish real CPU
costs. The suite passed in the development environment.

No live FiveM validation has been performed. Before production, test stationary and
moving same/opposite traffic on straight and curved roads; closing and receding
readings and cosine error; adjacent lanes, two antennas, target entry/loss and
reacquisition; each profile and operator sensitivity; each obstruction category
including partially hidden targets and streamed vehicles; dense ambient traffic with
resmon; power, mode, lock, automatic lock, passenger join/control and reconnect;
and existing UI, ALPR, Sonoran and XS integrations. Tune collision materials,
beam profiles and processing budgets from observed behavior. Verify resource
restart, entity streaming/deletion and vehicle changes on the target FiveM build.
