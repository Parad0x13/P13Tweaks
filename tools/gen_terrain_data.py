"""Regenerate Features/MapTerrainData.lua from the WoW Forever client's own files.

Run after the client updates (the world's tile layout or pictures can change):

    python tools/gen_terrain_data.py            # writes Features/MapTerrainData.lua
    python tools/gen_terrain_data.py --check    # only compares with the current file

What it does (read-only on the game folder, needs only Python 3 and the game installed):
  1. finds the Forever product ("wowf") in <WoW>/.build.info and its build config;
  2. reads the encoding + root files of that build from the local CASC storage (<WoW>/Data/data);
  3. reads each world's .wdt (azeroth, kalimdor, 2991) and takes, for every tile the world has terrain for
     (MAIN chunk, flag 1), the minimap picture file ID from the MAID chunk (field 7).
  4. for each underground city in CITIES (Undercity): reads the city building's WMO (group boxes, WMO id), where
     its map tile places it (obj0 MODF), and its minimap pictures (WMOMinimapTexture.db2), and writes each picture's
     world position as ns.TerrainCities.
So the output holds exactly the tiles this client has - no listfile guessing, no tiles from other versions.
The three .wdt file data IDs below come from the community listfile (github.com/wowdev/wow-listfile).
"""
import os, re, struct, sys, zlib, glob, math

WOW = os.environ.get("WOW_DIR", r"C:\Program Files (x86)\World of Warcraft")
PRODUCT = "wowf"
# world (instance) id -> file data id of world/maps/<folder>/<folder>.wdt
WDT = {0: 775971, 1: 782779, 2991: 7198644}
# Dungeons and raids whose terrain tiles actually show the place (open-air instances). Picked by looking at
# every instance's tiles (2026-11-22): indoor dungeons (Scholomance, Deadmines, Shadowfang Keep, BWL, Naxxramas,
# ...) only have the ground ABOVE them, and many have no terrain tiles at all - those keep the game's dungeon map.
# Left out because some of their tiles aren't in this client: Caverns of Time, Nightmare Grove, Excavation Site.
# World id -> (.wdt file data id, name); both from the client's own Map.db2 (fields Directory/MapName/WdtFileDataID).
DUNGEONS = {
    47: (790640, "Razorfen Kraul"),
    189: (788662, "Scarlet Monastery"),
    209: (791169, "Zul'Farrak"),
    309: (791432, "Zul'Gurub"),
    329: (791063, "Stratholme"),
    509: (775637, "Ruins of Ahn'Qiraj"),
    531: (775840, "Ahn'Qiraj Temple"),
    2720: (5554791, "The Searing Basin"),
    2784: (5900942, "Demon Fall Canyon"),
    2789: (5922434, "The Tainted Scar"),
    2791: (5930564, "Storm Cliffs"),
    2804: (6081492, "The Crystal Vale"),
    2807: (6099634, "Burning of Andorhal"),
    2853: (6357503, "Deadwind Pass"),
    2856: (6372264, "Scarlet Enclave"),
    2902: (6635982, "The Scarab Dais"),
    2959: (6982267, "City of Dalaran"),
    2999: (7255103, "Ruins of Lordaeron"),
}
WDT.update({w: v[0] for w, v in DUNGEONS.items()})
# Cities that lie UNDER the ground (the terrain tiles only show the surface above them). Drawn instead from the
# game's own minimap pictures of the city building (WMO): the minimap uses these indoors.
#   game map (uiMap) -> name, world, WMO file data id, a map tile (col, row) whose obj0 file places the WMO.
# The placed Undercity is Forever's newer copy (world/wmo/autogen-names/undercity/20736.wmo, WMO id 20736), not
# the classic world/wmo/lorderon/undercity/undercity.wmo; same 216 groups.
# Ironforge (inside the mountain) is Forever's copy world/wmo/autogen-names/.../ 7801267 (WMO id 20884, 104 groups),
# placed by map tile col 33 row 40 at yaw 309.5 - turned, so its pictures are drawn turned (the city's `rot`).
CITIES = {
    1458: ("Undercity", 0, 7675285, (31, 28)),
    1455: ("Ironforge", 0, 7801267, (33, 40)),
}
WMO_MINIMAP_DB2 = 1323241   # dbfilesclient/wmominimaptexture.db2: group, block x, block y (+256), picture, WMO id
WMO_PX_PER_YARD = 2         # a WMO minimap picture is 2 pixels per yard; blocks of 256 px (128 yards)
WORLD_HALF = 17066.666666   # ADT placement coordinates -> world: worldX = WORLD_HALF - pos.z, worldY = WORLD_HALF - pos.x
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Features", "MapTerrainData.lua")

HEADER = """-- P13Tweaks data: file IDs of the game's minimap terrain tiles, for MapTerrain.lua.
-- Generated from the game client's OWN world files, not from a listfile: for each world the tile table of
-- its .wdt (world/maps/azeroth/azeroth.wdt, kalimdor/kalimdor.wdt, 2991/2991.wdt; "has terrain" flag) and the
-- minimap picture file ID listed for each tile (MAID chunk, field 7), read from the WoW Forever build %s.
-- So every tile here exists in this client, and no tile it has is missing. Key = column * 64 + row.
-- Keyed by world (instance) ID: [0] = Eastern Kingdoms (folder Azeroth), [1] = Kalimdor,
-- [2991] = Zephras Isle (Forever's own island map, folder 2991), and the open-air dungeons and raids listed
-- in ns.TerrainDungeons (their tiles are drawn on the game's dungeon maps).
-- (Regenerate with tools/gen_terrain_data.py after a client update.)
local ADDON_NAME, ns = ...

ns.TerrainDungeons = {
%s}

ns.TerrainTiles = {
"""


CITY_HEADER = """
-- Underground cities, drawn on their own game map (uiMap) from the minimap pictures of the city building
-- (WMOMinimapTexture.db2 + the WMO's group boxes + where the world's map tile places it). One row per picture:
-- { file ID, centre world X (north), centre world Y (west), east-west yards, north-south yards, draw sublevel }.
-- A picture's columns run north and its rows west to east, so it is drawn turned a quarter (see MapTerrain.lua).
-- Lower floors have lower sublevels and are drawn first. rot = how far (radians) the building is turned from
-- facing north (yaw 180); each picture is turned by it around its centre (the sizes are before turning).
ns.TerrainCities = {
"""


def product_build():
    lines = open(os.path.join(WOW, ".build.info"), encoding="utf-8").read().splitlines()
    cols = [c.split("!")[0] for c in lines[0].split("|")]
    for ln in lines[1:]:
        row = dict(zip(cols, ln.split("|")))
        if row.get("Product") == PRODUCT:
            return row["Build Key"], row["Version"]
    sys.exit("product %r not found in .build.info" % PRODUCT)


DATA = os.path.join(WOW, "Data", "data")


def load_index():
    """ekey[:9] -> (archive, offset, encoded size), from every .idx (v7: 18-byte entries)."""
    idx = {}
    for path in sorted(glob.glob(os.path.join(DATA, "*.idx"))):
        d = open(path, "rb").read()
        entries_size = struct.unpack_from("<I", d, 0x20)[0]
        for o in range(0x28, 0x28 + entries_size - 17, 18):
            off5 = int.from_bytes(d[o + 9:o + 14], "big")
            idx[d[o:o + 9]] = (off5 >> 30, off5 & 0x3FFFFFFF, struct.unpack_from("<I", d, o + 14)[0])
    return idx


def blte(b):
    assert b[:4] == b"BLTE", "not BLTE"
    hsz = struct.unpack_from(">I", b, 4)[0]
    if hsz == 0:
        return b[9:] if b[8:9] == b"N" else zlib.decompress(b[9:])
    n = int.from_bytes(b[9:12], "big")
    sizes = [struct.unpack_from(">I", b, 12 + 24 * i)[0] for i in range(n)]
    pos, out = hsz, []
    for s in sizes:
        blk = b[pos:pos + s]
        pos += s
        out.append(blk[1:] if blk[:1] == b"N" else zlib.decompress(blk[1:]) if blk[:1] == b"Z" else sys.exit("BLTE chunk type %r" % blk[:1]))
    return b"".join(out)


def read_ekey(idx, ekey_hex):
    arch, off, size = idx[bytes.fromhex(ekey_hex)[:9]]
    with open(os.path.join(DATA, "data.%03d" % arch), "rb") as f:
        f.seek(off)
        return blte(f.read(size)[30:])   # (30-byte local header in front of the BLTE data)


def encoding_lookup(enc, wanted):
    """content key (16 bytes) -> encoded key (16 bytes) for the wanted content keys."""
    assert enc[:2] == b"EN"
    ckh, ekh = enc[3], enc[4]
    page = struct.unpack_from(">H", enc, 5)[0] * 1024
    ce_count = struct.unpack_from(">I", enc, 9)[0]
    espec = struct.unpack_from(">I", enc, 18)[0]
    pos = 22 + espec + ce_count * (ckh + 16)
    todo, found = set(wanted), {}
    for _ in range(ce_count):
        pg = enc[pos:pos + page]
        pos += page
        p = 0
        while p + 6 + ckh <= len(pg) and pg[p]:
            ck = pg[p + 6:p + 6 + ckh]
            if ck in todo:
                found[ck] = pg[p + 6 + ckh:p + 6 + ckh + ekh]
                todo.discard(ck)
            p += 6 + ckh + pg[p] * ekh
        if not todo:
            break
    return found


def root_ckeys(root, wanted_fdids):
    """fdid -> content key, from a TSFM version-2 root (17-byte block headers)."""
    assert root[:4] == b"TSFM"
    header_size, _ver, total, _named = struct.unpack_from("<IIII", root, 4)
    pos, got, out = header_size, 0, {}
    while pos < len(root):
        n = struct.unpack_from("<I", root, pos)[0]
        flags2 = struct.unpack_from("<I", root, pos + 12)[0]
        rec = 16 + (0 if flags2 & 0x10000000 else 8)
        p = pos + 17
        deltas = struct.unpack_from("<%di" % n, root, p)
        recp = p + n * 4
        fid = -1
        for i in range(n):
            fid += deltas[i] + 1
            if fid in wanted_fdids and fid not in out:
                out[fid] = root[recp + i * rec:recp + i * rec + 16]
        got += n
        pos = recp + n * rec
    assert pos == len(root) and got == total, "root layout changed - generator needs updating"
    return out


def wdt_tiles(b):
    """{col*64+row: minimap picture file id} for every tile the world has terrain for."""
    ch, p = {}, 0
    while p + 8 <= len(b):
        tag = b[p:p + 4][::-1].decode("latin1")
        size = struct.unpack_from("<I", b, p + 4)[0]
        ch[tag] = b[p + 8:p + 8 + size]
        p += 8 + size
    maid = struct.unpack("<%dI" % (4096 * 8), ch["MAID"])
    tiles = {}
    for i in range(4096):                      # index = row * 64 + col
        if struct.unpack_from("<I", ch["MAIN"], i * 8)[0] & 1 and maid[i * 8 + 7]:
            tiles[(i % 64) * 64 + i // 64] = maid[i * 8 + 7]
    return tiles


def chunk_dict(b):
    """first chunk of each kind in a chunked file (tags stored reversed)."""
    ch, p = {}, 0
    while p + 8 <= len(b):
        tag = b[p:p + 4][::-1].decode("latin1")
        size = struct.unpack_from("<I", b, p + 4)[0]
        ch.setdefault(tag, b[p + 8:p + 8 + size])
        p += 8 + size
    return ch


def wmo_minimap_rows(b):
    """WMOMinimapTexture.db2 (WDC5) -> [(group, block x, block y, picture file id, WMO id)].
    Only what this table uses: plain / bitpacked / pallet fields, an id list and the WMO id as relationship data."""
    assert b[:4] == b"WDC5", "WMOMinimapTexture.db2 is no longer WDC5 - generator needs updating"
    p = 136
    rec_count, field_count, rec_size = struct.unpack_from("<3I", b, p)
    flags = struct.unpack_from("<H", b, p + 36)[0]
    total_fields, _bp, _lc, _fsi, common_size, pallet_size, nsec = struct.unpack_from("<7I", b, p + 40)
    assert not flags & 1 and common_size == 0, "WMOMinimapTexture.db2 layout changed - generator needs updating"
    p += 68
    secs = []
    for _ in range(nsec):
        secs.append((struct.unpack_from("<Q", b, p)[0],) + struct.unpack_from("<8I", b, p + 8))
        p += 40
    p += field_count * 4
    fsi = [struct.unpack_from("<HHIIIII", b, p + 24 * i) for i in range(total_fields)]
    p += 24 * total_fields
    pal = {}
    for i, (_o, _s, add, stype, _1, _2, _3) in enumerate(fsi):
        if stype in (3, 4):
            pal[i] = struct.unpack_from("<%dI" % (add // 4), b, p)
            p += add
        assert stype in (0, 1, 3, 5), "WMOMinimapTexture.db2 field storage changed - generator needs updating"
    out = []
    for tact, foff, nrec, strsize, _end, idsize, relsize, offidcount, copycount in secs:
        if nrec == 0:
            continue
        recs = b[foff:foff + nrec * rec_size]
        if tact and not any(recs[:64]):
            continue   # encrypted section this client can't read
        q = foff + nrec * rec_size + strsize + idsize + copycount * 8 + offidcount * 6
        rel = {}
        if relsize:
            for k in range(struct.unpack_from("<I", b, q)[0]):
                fk, ri = struct.unpack_from("<II", b, q + 12 + k * 8)
                rel[ri] = fk
        for r in range(nrec):
            bits = int.from_bytes(recs[r * rec_size:(r + 1) * rec_size] + b"\0" * 8, "little")
            vals = []
            for i, (off, size, _a, stype, _1, v2, _3) in enumerate(fsi):
                if stype == 0:
                    vals.append((bits >> off) & ((1 << size) - 1))
                elif stype == 3:
                    vals.append(pal[i][(bits >> off) & ((1 << v2) - 1)])
                else:
                    v = (bits >> off) & ((1 << v2) - 1)
                    if stype == 5 and v & (1 << (v2 - 1)):
                        v -= 1 << v2
                    vals.append(v)
            group, bx, by, fid = vals[:4]
            out.append((group, bx, by - 256, fid, rel.get(r)))
    return out


def city_pieces(read_many, minimap_rows, world_wdt, wmo_fid, tile):
    """The city's minimap pictures placed in the world: [(file id, centre X, centre Y, east-west yards,
    north-south yards, draw sublevel -8..7)] (X = north, Y = west, as UnitPosition)."""
    def read_fid(fid):
        return read_many([fid]).get(fid)
    wmo = chunk_dict(read_fid(wmo_fid))
    wmo_id = struct.unpack_from("<I", wmo["MOHD"], 32)[0]
    mogi = wmo["MOGI"]
    groups = [struct.unpack_from("<I6f", mogi, i * 32) for i in range(len(mogi) // 32)]
    # where the world's map tile places this WMO (MODF; flag 0x8 = name is a file data id)
    maid = struct.unpack("<%dI" % (4096 * 8), chunk_dict(world_wdt)["MAID"])
    col, row = tile
    modf = chunk_dict(read_fid(maid[(row * 64 + col) * 8 + 1])).get("MODF", b"")
    place = None
    for k in range(len(modf) // 64):
        e = struct.unpack_from("<II3f3f", modf, k * 64)
        if e[0] == wmo_fid and struct.unpack_from("<H", modf, k * 64 + 56)[0] & 0x8:
            place = e
    assert place, "WMO %d not placed in map tile %s" % (wmo_fid, tile)
    ox, oy = WORLD_HALF - place[4], WORLD_HALF - place[2]   # world X (north), Y (west) of the WMO origin
    # yaw 180 = the WMO's x axis points north and its y axis west; turn by what is left over
    eps = math.radians(180 - place[6])
    ce, se = math.cos(eps), math.sin(eps)
    mine = [r for r in minimap_rows if r[4] == wmo_id]
    assert mine, "no minimap pictures for WMO id %d" % wmo_id
    # draw order: lower floors first (by the top of each group's box), spread over the 16 texture sublevels
    tops = sorted({round(groups[g][6], 1) for g, *_ in mine})
    level = {t: -8 + (i * 16) // len(tops) for i, t in enumerate(tops)}
    pics = {}
    blps = read_many([r[3] for r in mine])
    for group, bx, by, fid, _w in mine:
        b = blps.get(fid)
        assert b and b[:4] == b"BLP2", "city picture %d not in the client" % fid
        w, h = struct.unpack_from("<II", b, 12)
        _f, x0, y0, _z0, _x1, _y1, z1 = groups[group]
        # picture column 0 / bottom row = the group box's low x / low y corner; right = +x, up = +y
        lx = x0 + bx * 128 + w / WMO_PX_PER_YARD / 2
        ly = y0 + by * 128 + h / WMO_PX_PER_YARD / 2
        cx, cy = ox + lx * ce + ly * se, oy + ly * ce - lx * se
        pics[fid] = (fid, cx, cy, h / WMO_PX_PER_YARD, w / WMO_PX_PER_YARD, level[round(z1, 1)])
    if os.environ.get("CITY_DEBUG"):
        xs = [p[1] for p in pics.values()]; ys = [p[2] for p in pics.values()]
        print("  world X %.0f..%.0f  Y %.0f..%.0f  (origin %.0f, %.0f, eps %.1f deg)" % (min(xs), max(xs), min(ys), max(ys), ox, oy, math.degrees(eps)))
    return sorted(pics.values(), key=lambda p: (p[5], p[0])), eps


def main():
    build_key, version = product_build()
    cfg = {}
    cfg_path = os.path.join(WOW, "Data", "config", build_key[:2], build_key[2:4], build_key)
    for ln in open(cfg_path, encoding="utf-8", errors="replace"):
        if "=" in ln and not ln.startswith("#"):
            k, v = ln.split("=", 1)
            cfg[k.strip()] = v.strip()
    idx = load_index()
    enc = read_ekey(idx, cfg["encoding"].split()[1])
    root_ck = bytes.fromhex(cfg["root"])
    root = read_ekey(idx, encoding_lookup(enc, [root_ck])[root_ck].hex())
    cks = root_ckeys(root, set(WDT.values()))
    eks = encoding_lookup(enc, list(cks.values()))
    dungeons = "".join("[%d] = true,   -- %s\n" % (w, n) for w, (_, n) in DUNGEONS.items())
    out = [HEADER % (version, dungeons)]
    for world, fid in WDT.items():
        tiles = wdt_tiles(read_ekey(idx, eks[cks[fid]].hex()))
        print("world %d: %d tiles" % (world, len(tiles)))
        if world in DUNGEONS:   # every listed tile's picture must be in this client
            pcks = root_ckeys(root, set(tiles.values()))
            peks = encoding_lookup(enc, list(pcks.values()))
            missing = [f for f in tiles.values() if f not in pcks or pcks[f] not in peks or peks[pcks[f]][:9] not in idx]
            assert not missing, "world %d: %d tile pictures not in the client" % (world, len(missing))
        out.append("[%d] = {\n" % world)
        items = sorted(tiles.items())
        for i in range(0, len(items), 8):
            out.append(", ".join("[%d]=%d" % kv for kv in items[i:i + 8]) + ",\n")
        out.append("},\n")
    out.append("}\n")

    def read_many(fids):
        c = root_ckeys(root, set(fids))
        e = encoding_lookup(enc, list(c.values()))
        return {f: read_ekey(idx, e[c[f]].hex()) for f in fids if f in c and c[f] in e and e[c[f]][:9] in idx}
    rows = wmo_minimap_rows(read_many([WMO_MINIMAP_DB2])[WMO_MINIMAP_DB2])
    out.append(CITY_HEADER)
    for ui_map, (name, world, wmo_fid, tile) in CITIES.items():
        pieces, eps = city_pieces(read_many, rows, read_many([WDT[world]])[WDT[world]], wmo_fid, tile)
        print("%s: %d city pictures" % (name, len(pieces)))
        out.append("[%d] = { rot = %.5f,   -- %s\n" % (ui_map, eps, name))
        for p in pieces:
            out.append("{%d, %.2f, %.2f, %g, %g, %d},\n" % p)
        out.append("},\n")
    out.append("}\n")
    text = "".join(out)
    cur = open(OUT, encoding="utf-8", newline="").read() if os.path.exists(OUT) else ""
    if "--check" in sys.argv:
        print("up to date" if cur.replace("\r\n", "\n") == text else "DIFFERENT from the current file")
        return
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("wrote", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
