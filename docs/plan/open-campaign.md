# Open campaign: Lintas Strait

Status: design only ([#351](https://github.com/adhikasp/ja2-pecel-bakwan/issues/351)).
No campaign, assets or release are included in this change.

## What the player does

Lintas is a fictional tropical strait where a broken ferry and an island-wide power outage have
cut three communities off from each other. You run a small contract crew hired by the harbour
cooperative. Keep the crew paid, reconnect the ferry and radio service, and move a relief convoy
before the reserve supply runs out. The port council and inland repair guild both have something the
crew needs; which agreement you make changes the deadline, budget, and ending.

The first slice is one island, four connected sectors and one complete arc, playable in one sitting.
The opening contract gives the crew two plausible ways to reopen the ferry: repair the coastal power
line with the guild, or buy a temporary generator from the port council. Neither is a scripted
dead end. The player can still finish after taking on a smaller reserve or leaving a settlement
unserved; the ending distinguishes those costs. This is a new campaign with its own story, not a
renaming, retelling or reskin of Arulco.

## First playable slice

| Content | Required for the slice | Leave for later |
| --- | --- | --- |
| Maps | Four original sectors: Salt Pier (arrival and ferry), Bell Market (contracts and supplies), Ridge Works (repair), and North Landing (convoy exit). Author tactical layouts, entry grids, traversal links, radar images, and strategic map labels together. | Other islands, procedural sectors, and a larger world map. |
| Crew and people | Four hireable crew members with distinct skills, rates, portraits, and original names; two named settlement contacts; a small shared set of civilian roles. The default contract can hire a complete starting team. | More recruit tiers, full portrait variations, and random factions. |
| Items and rules | A curated open set of items used by the contract, travel, repairs and field encounters, with original visuals and explicit shop/start inventory. Reuse engine mechanics; keep new game rules and compiled content in C++. | A full replacement for the original item catalogue or new classes of game mechanics. |
| Text | Original opening, hire offers, contract updates, route objectives, contact dialogue, and ending text in English with stable text keys. Reserve localization hooks but require no second language for the slice. | Languages, extra arcs, randomized dialogue, and an online dialogue provider. |
| Audio | Original ambience for each location, one music cue, and gameplay sounds used by this route. Text is the source of truth; voice barks are optional, recorded for this campaign and never required to understand an objective. | Full voice acting, adaptive score, and general-purpose sound replacement. |

Follow the [open-art clean-room and provenance policy](open-art.md) for illustrations, portraits,
textures and animation; apply the same origin-and-licence recording to maps, text and audio.
Content authors work from the game's formats and asset-slot contracts, not original maps, dialogue,
voices, identities, or frames. Keep source files and provenance together; a packaged asset without a
known origin is a failed gate rather than a fallback to the old game.

## Loading alongside the original campaign

- The front end lists only the installed campaigns it can validate and names any missing dependency.
  With an open package installed and no original files, it offers Lintas. With verified original
  files it can offer Arulco as a separate entry. No migration or change to the original campaign's
  behavior is part of the slice.
- Give each campaign a stable ID and a content revision. Starting a campaign selects its world,
  roster, text and audio roots before it creates the game state. Store the ID and revision in the
  save metadata, and resolve it before loading sectors. Reject unknown or incompatible content
  instead of silently opening a different campaign.
- Open mode checks a manifest of required content and a compatible open base set before entering
  a campaign. Resolve its assets inside that campaign and the explicitly shared open base set only.
  A real placeholder is fine during development if it is declared and allowed; do not fall back
  to a local original archive even if one is installed. A missing required final asset reports
  its slot. The original mode continues through the original-data loader and its existing art
  policy for explicitly new content. This narrows the per-slot fallback in [#340](https://github.com/adhikasp/ja2-pecel-bakwan/issues/340)
  for the open campaign, rather than trying to solve content selection inside individual screens.
- Separate **boot data**, **base art**, and **campaign content** in the validation and logs. The
  existing synthetic data fixtures are for testing, not a playable distribution. Use an empty
  original-data directory and no path to local originals for the no-originals end-to-end run.

## Implementation slices

File these slices as separate issues before implementation; this plan does not authorize starting
them or promising a release date. No new milestone until the first slice and dependencies are sized.

| Slice | Depends on | Proof it is done |
| --- | --- | --- |
| Campaign discovery, manifest and save identity | Existing base-set contract [#340](https://github.com/adhikasp/ja2-pecel-bakwan/issues/340) | Tests for open-only, originals-only, both installed, missing package, and wrong-campaign save; a missing open slot does not read original files. |
| First region and traversal | Discovery; placeholder set [#342](https://github.com/adhikasp/ja2-pecel-bakwan/issues/342); map art contract [#344](https://github.com/adhikasp/ja2-pecel-bakwan/issues/344) | The four sectors load and connect both ways as intended, with validated entry points, radar bounds and location IDs. |
| Crew, contracts and the ending | Discovery and traversal | Original roster, inventory, and dialogue cover both paths to the convoy; test budget, deadline and final outcome through ordinary inputs. |
| Art, text/audio packaging and provenance | Provenance gates [#341](https://github.com/adhikasp/ja2-pecel-bakwan/issues/341) and style target [#343](https://github.com/adhikasp/ja2-pecel-bakwan/issues/343) | Every required entry resolves to packaged open or approved shared open content; fail packaging on unresolved or unattributed content. |
| Playable no-originals acceptance run | The four slices above | In an isolated profile with no original data accessible, boot, select Lintas, hire, travel, save/reload, and finish the arc by each branch. Run the existing original-campaign smoke tests separately to show that its selection and load path still work. |

The deliverable beyond this plan is a complete small campaign that can be played from a clean install
with no original game files, not simply a menu that boots against placeholders.
