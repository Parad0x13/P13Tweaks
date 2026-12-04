-- P13Tweaks: data for the leveling plan (LevelPlan.lua). Plans themselves aren't written by hand:
-- LevelPlanQuests.lua (quests + mobs) and LevelPlanGrind.lua (mobs only) work them out in game from
-- QuestieDB for whatever character you're on.
--
-- Plan steps (what the generators return):
-- step = { title, milestone = "text" (optional), tasks = { task, ... } }
-- task = { kind, q = questID, name = quest name, npc = "who", map = uiMapID, at = { x, y } (0-100 on map),
--          text = override line, level = level needed, optional = true (never blocks the step),
--          item = itemID (an "accept" whose quest starts from an item: says to right-click it once you have it) }
-- kinds: "accept" (in your log or done), "turnin" (done), "complete" (objectives finished, or done),
--        "train" (spell = spellID known, or a class trainer opened at `level` or higher), "level" (that level)
-- Every task is checked against the character's real state, so the plan picks up wherever you are.
local ADDON_NAME, ns = ...

-- Class milestones: level -> what you get (offered as goals, and as training stops in generated plans).
-- From the Character Progression data; the 8 and 10 ones are not confirmed on Forever.
ns.LevelMilestones = {
    MAGE = { [4] = "Frostbolt", [6] = "Fire Blast", [8] = "Polymorph", [10] = "Frost Nova" },
}
