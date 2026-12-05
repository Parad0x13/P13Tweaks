"""Regenerate Features/RotationData.lua: every class's trainer damage spells, from the WoW Forever client's own tables.

    python tools/gen_rotation_data.py <dbd folder>          # writes Features/RotationData.lua
    python tools/gen_rotation_data.py <dbd folder> --check  # only compares with the current file

<dbd folder> holds the WoWDBDefs definitions (github.com/wowdev/WoWDBDefs, definitions/*.dbd) for the tables in
db2.FDID. Read-only on the game folder.

Which spells: the class's skill lines (SkillLine category 7, not pets/mounts/runes), learned from the trainer or known
from the start (SkillLineAbility.AcquireMethod 0 or 2). Talent spells (Talent.SpellRank, TraitDefinition) and every
higher rank of a talent spell (same name) are left out. Only spells that deal damage, or that give rage
outside combat (Charge), are kept.

What the game files do NOT hold (server-side formulas) is left out and listed in the panel: paladin seals/Judgement,
Execute's extra damage per spare rage, mob armour.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import db2

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Features", "RotationData.lua")
SKIP_LINES = ("Pet -", "Mounts", "Companions", "Engraving", "Runes", "Meditation", "Explorer Imp", "Beast Training")
FORM_BATTLE, FORM_STEALTH = 1 << 16, 1 << 29          # ShapeshiftMask bits (form id - 1): Battle Stance 17, Stealth 30
ATTR0_NEXT_SWING, ATTR0_PASSIVE, ATTR0_STEALTH_ONLY = 0x4, 0x40, 0x20000
ATTR0_NOT_IN_COMBAT = 0x10000000
ATTR1_CHANNEL = 0x4 | 0x40
ATTR2_NO_FORM_NEEDED = 0x80000
ATTR2_BEHIND_TARGET = 0x100000
WEAPON_ANY_MELEE, DAGGER, RANGED = 173555, 1 << 15, (1 << 2) | (1 << 3) | (1 << 18)


def main():
    dbd = sys.argv[1]
    c = db2.Client()
    T = {n: c.table(n, dbd) for n in db2.FDID}

    def by_spell(t):
        out = {}
        for r in T[t].values():
            if r.get("DifficultyID", 0) == 0:
                out.setdefault(r["SpellID"], r)
        return out
    names = T["SpellName"]
    lv, misc, cd, cat = by_spell("SpellLevels"), by_spell("SpellMisc"), by_spell("SpellCooldowns"), by_spell("SpellCategories")
    shape, aurares, equip = by_spell("SpellShapeshift"), by_spell("SpellAuraRestrictions"), by_spell("SpellEquippedItems")
    target_res = by_spell("SpellTargetRestrictions")
    power = {}
    for r in T["SpellPower"].values():
        power.setdefault(r["SpellID"], []).append(r)
    eff = {}
    for r in T["SpellEffect"].values():
        if r["DifficultyID"] == 0:
            eff.setdefault(r["SpellID"], []).append(r)
    cast = {k: v["Base"] for k, v in T["SpellCastTimes"].items()}
    dur = {k: v["Duration"] for k, v in T["SpellDuration"].items()}

    talent = set()
    for r in T["Talent"].values():
        talent.update(s for s in r["SpellRank"] if s)
        if r.get("SpellID"):
            talent.add(r["SpellID"])
    talent.update(r["SpellID"] for r in T["TraitDefinition"].values() if r.get("SpellID"))

    lines = {k: v for k, v in T["SkillLine"].items()
             if v.get("CategoryID") == 7 and not str(v.get("DisplayName_lang", "")).startswith(SKIP_LINES)}
    sla = [a for a in T["SkillLineAbility"].values() if a["SkillLine"] in lines]
    prev = {a["Spell"]: a["SupercedesSpell"] for a in sla if a.get("SupercedesSpell")}
    line_class = {}
    for a in sla:
        if a["ClassMask"]:
            line_class.setdefault(a["SkillLine"], set()).update(
                cl for cl in range(1, 12) if a["ClassMask"] & (1 << (cl - 1)))

    talent_names = {names[t]["Name_lang"] for t in talent if t in names}

    def from_talent(s):
        if names.get(s, {}).get("Name_lang") in talent_names:
            return True    # higher ranks of a talent spell are trained, but only after taking the talent
        seen = set()
        while s and s not in seen:
            if s in talent:
                return True
            seen.add(s)
            s = prev.get(s)
        return False

    def damage_parts(s):
        """[(kind, values)] of what the spell does to the target, from its effects."""
        parts = []
        for e in sorted(eff.get(s, []), key=lambda e: e["EffectIndex"]):
            ef, au, bp = e["Effect"], e["EffectAura"], e["EffectBasePointsF"]
            per_lvl, var = e["EffectRealPointsPerLevel"], e["Variance"]
            if ef == 2:
                parts.append(("d", dict(b=bp, v=var, pl=per_lvl, pr=e["EffectPointsPerResource"], apc=e["BonusCoefficientFromAP"])))
            elif ef in (17, 58):
                parts.append(("w", dict(add=bp)))
            elif ef == 121:
                parts.append(("w", dict(add=bp, norm=1)))
            elif ef == 31:
                parts.append(("wp", dict(pct=bp)))
            elif ef in (6, 35) and au == 3 and e["EffectAuraPeriod"]:
                parts.append(("dot", dict(t=bp, p=e["EffectAuraPeriod"], pl=per_lvl)))
            elif ef == 6 and au == 23 and e["EffectTriggerSpell"]:
                trig = [x for x in eff.get(e["EffectTriggerSpell"], []) if x["Effect"] == 2]
                if trig:
                    parts.append(("tick", dict(t=trig[0]["EffectBasePointsF"], p=e["EffectAuraPeriod"], pl=trig[0]["EffectRealPointsPerLevel"])))
            elif ef == 3 and aurares.get(s, {}).get("TargetAuraState") == 2 and bp:
                parts.append(("d", dict(b=bp, v=0, pl=0, pr=0, apc=0)))   # Execute: base damage only
            elif ef == 30 and e["EffectMiscValue"][0] == 1:
                parts.append(("rage", dict(n=bp / 10)))
            elif (ef == 30 and e["EffectMiscValue"][0] == 4) or ef == 80:
                parts.append(("cp", dict(n=max(1, bp))))
        return parts

    out_classes = {}
    for a in sla:
        s = a["Spell"]
        if a.get("AcquireMethod") not in (0, 2) or from_talent(s):
            continue
        classes = [cl for cl in range(1, 12) if a["ClassMask"] & (1 << (cl - 1))] if a["ClassMask"] \
            else sorted(line_class.get(a["SkillLine"], ()))
        m = misc.get(s, {})
        attr = m.get("Attributes", [0] * 17)
        if attr[0] & ATTR0_PASSIVE:
            continue
        L = lv.get(s, {})
        level = L.get("BaseLevel") or L.get("SpellLevel") or 0
        if not level:
            continue
        if target_res.get(s, {}).get("TargetCreatureType"):
            continue           # only some creature types (Exorcism: undead/demons): not a general rotation spell
        parts = damage_parts(s)
        kinds = {k for k, _ in parts}
        if not kinds & {"d", "w", "wp", "dot", "tick"} and not ("rage" in kinds and attr[0] & ATTR0_NOT_IN_COMBAT):
            continue
        pw = sorted(power.get(s, []), key=lambda r: r["OrderIndex"])
        main = next((r for r in pw if r["PowerType"] != 4), None)
        needs_cp = any(r["PowerType"] == 4 for r in pw)
        sh = shape.get(s, {}).get("ShapeshiftMask", [0, 0])[0]
        eq = equip.get(s)
        rec = dict(id=s, n=names.get(s, {}).get("Name_lang", "?"), l=level, ml=L.get("MaxLevel") or 0,
                   s=m.get("SchoolMask", 1))
        ct = cast.get(m.get("CastingTimeIndex"), 0)
        if attr[1] & ATTR1_CHANNEL:
            rec["ch"] = dur.get(m.get("DurationIndex"), 0)
        elif ct > 0:           # (hunter shots read -1000000: they use the ranged weapon, no cast)
            rec["ct"] = ct
        c_ = cd.get(s, {})
        rec["g"] = c_.get("StartRecoveryTime", 0)
        if c_.get("RecoveryTime") or c_.get("CategoryRecoveryTime"):
            rec["cd"] = max(c_.get("RecoveryTime", 0), c_.get("CategoryRecoveryTime", 0))
            if cat.get(s, {}).get("Category"):
                rec["cat"] = cat[s]["Category"]
        if main:
            rec["pt"] = main["PowerType"]
            if main["ManaCost"]:
                rec["c"] = main["ManaCost"] / 10 if main["PowerType"] == 1 else main["ManaCost"]
            if main["PowerCostPct"]:
                rec["cpct"] = main["PowerCostPct"]
        if needs_cp:
            rec["fin"] = 1     # rogue finisher; for any other class this means a proc (Overpower after a dodge)
        if attr[0] & ATTR0_NEXT_SWING:
            rec["ns"] = 1
        if attr[2] & ATTR2_BEHIND_TARGET:
            rec["bh"] = 1      # from behind the target (Backstab, Shred): solo only as a Stealth opener
        if attr[0] & ATTR0_NOT_IN_COMBAT or attr[0] & ATTR0_STEALTH_ONLY or (sh and sh & FORM_STEALTH and not sh & ~FORM_STEALTH):
            rec["op"] = 1      # only before the fight starts (out of combat / from Stealth)
        if sh and not attr[2] & ATTR2_NO_FORM_NEEDED:
            rec["form"] = sh   # needs one of these stances/forms
        ar = aurares.get(s, {})
        if ar.get("TargetAuraState") == 2:
            rec["ex"] = 1      # target below 20% health
        elif ar.get("TargetAuraState") or ar.get("CasterAuraState"):
            rec["proc"] = 1    # needs a proc/reaction (dodge, block, parry...): not planned
        if main and main["PowerType"] == -2:
            continue           # costs your own health (Health Funnel heals the pet)
        if eq and eq.get("EquippedItemClass") == 4:
            continue           # needs a shield: no gear assumed
        if eq and eq.get("EquippedItemClass") == 2:
            sub = eq.get("EquippedItemSubclass", 0)
            rec["eq"] = "r" if sub & RANGED and not sub & ~RANGED & WEAPON_ANY_MELEE else "d" if sub == DAGGER else "m"
        if not (rec["g"] or main and (main["ManaCost"] or main["PowerCostPct"]) or rec.get("cd") or attr[0] & ATTR0_NEXT_SWING):
            if rec.get("eq") == "r" and [k for k, _ in parts] == ["w"]:
                rec["auto"] = 1    # Auto Shot: the ranged auto attack
            else:
                continue       # no cost, no cooldown: a proc of a buff (Lightning Shield, Touch of Weakness), not a button
        du = dur.get(m.get("DurationIndex"), 0)
        for k, v in parts:
            if k in ("dot",):
                v = dict(v, n=max(1, du // v["p"]) if du > 0 else 1)
            if k == "tick":
                v = dict(v, n=max(1, rec.get("ch", du) // v["p"]))
            rec.setdefault("fx", []).append((k, v))
        for cl in classes:
            out_classes.setdefault(cl, {})[s] = rec

    def lua(v):
        if isinstance(v, float):
            return ("%.4f" % v).rstrip("0").rstrip(".") or "0"
        if isinstance(v, str):
            return '"%s"' % v.replace("\\", "\\\\").replace('"', '\\"')
        return str(v)
    out = ["-- Generated by tools/gen_rotation_data.py from the WoW Forever client (build %s). Do not edit by hand.\n" % c.version,
           "-- Trainer damage spells per class (talents left out). Keys: id, n name, l level learned, ml level the numbers\n",
           "-- stop growing, s school mask, ct cast ms, ch channel ms, g global cooldown ms, cd cooldown ms, cat shared\n",
           "-- cooldown category, pt power type (0 mana, 1 rage, 3 energy), c cost, cpct cost in % of base mana, fin combo\n",
           "-- finisher (or proc), ns on next swing, bh from behind, op only before combat/in Stealth, form needed stance mask, ex target\n",
           "-- below 20%%, proc needs a reaction, eq weapon (m melee, d dagger, r ranged), fx effects:\n",
           "--   d direct {b average, v variance, pl per level, pr per combo point, apc attack power coefficient}\n",
           "--   w weapon damage + add (norm = normalized speed), wp weapon %%, dot {t per tick, p period, n ticks, pl},\n",
           "--   tick channel {t per tick, p period, n ticks, pl}, rage {n gained}, cp {n combo points}\n",
           "local _, ns = ...\nns.RotationData = {\n"]
    for cl in sorted(out_classes):
        out.append("[%d] = {\n" % cl)
        for s, r in sorted(out_classes[cl].items(), key=lambda kv: (kv[1]["l"], kv[1]["n"], kv[0])):
            fields = []
            for k, v in r.items():
                if k == "fx":
                    fx = ", ".join("{ %s%s }" % (lua(kind), "".join(", %s = %s" % (a, lua(b)) for a, b in vals.items() if b))
                                   for kind, vals in v)
                    fields.append("fx = { %s }" % fx)
                elif v or k == "id":
                    fields.append("%s = %s" % (k, lua(v)))
            out.append("{ %s },\n" % ", ".join(fields))
        out.append("},\n")
    out.append("}\n")
    text = "".join(out)
    if "--check" in sys.argv:
        cur = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
        print("up to date" if cur == text else "DIFFERENT from the current file")
        return
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("wrote", OUT, {cl: len(v) for cl, v in out_classes.items()})


main()
