import re, sys
src = open(sys.argv[1]).read()
rows = []
for m in re.finditer(r'^\s*\[(\d+)\] = \{ name = "(Enchant [^"]+)"(.*)$', src, re.M):
    spell, name, rest = int(m.group(1)), m.group(2), m.group(3)
    r = re.search(r'\br = \{ ((?:\{ \d+, \d+ \},? ?)+)\}', rest)
    if not r: continue
    mats = re.findall(r'\{ (\d+), (\d+) \}', r.group(1))
    scroll = re.search(r'\bscroll = (\d+)', rest)
    train = re.search(r'\btrain = (\d+)', rest)
    rows.append((name, spell, int(scroll.group(1)) if scroll else 0, int(train.group(1)) if train else 0, mats))
rows.sort()
out = ["-- Reagents for every Enchanting recipe in WoW Forever, generated from the",
       "-- game client's own profession data (DB2). Don't edit by hand.",
       "-- [enchant name] = { spellID, formula itemID (0: taught by trainers), skill, itemID, count, ... }",
       "local _, ns = ...", "", "ns.ENCHANT_MATS = {"]
for name, spell, scroll, train, mats in rows:
    flat = ", ".join(f"{a}, {b}" for a, b in mats)
    out.append(f'    ["{name}"] = {{ {spell}, {scroll}, {train}, {flat} }},')
out.append("}")
open(sys.argv[2], "w").write("\n".join(out) + "\n")
print(len(rows), "enchants")
