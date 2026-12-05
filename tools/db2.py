"""Read client DB2 tables (WDC5) from the WoW Forever install, with column names from WoWDBDefs (.dbd files).

    import db2
    client = db2.Client()                       # opens the Forever build's CASC storage (read-only)
    rows = client.table("SpellEffect", dbd_dir)  # -> {id: {column: value}}

The .dbd files come from github.com/wowdev/WoWDBDefs (definitions/<Table>.dbd); the layout picked is the one whose
LAYOUT hash matches the file's own header, so a client update that changes a table fails loudly instead of misreading.
File data IDs come from the community listfile (github.com/wowdev/wow-listfile).
"""
import os, re, struct, sys, zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_terrain_data as g

FDID = {
    "SpellName": 1990283, "SpellEffect": 1140088, "SpellLevels": 1140079, "SkillLineAbility": 1266278,
    "SpellMisc": 1003144, "SpellCastTimes": 1134089, "SpellCooldowns": 1139924, "SpellPower": 982806,
    "SpellDuration": 1137828, "SpellClassOptions": 979663, "SkillLine": 1240935, "ChrClasses": 1361031,
    "SpellCategories": 1139939, "SpellAuraOptions": 1139952, "SpellRange": 1146820,
    "SpellAuraRestrictions": 981566, "SpellShapeshift": 1139929, "SpellEquippedItems": 1140011,
    "SpellTargetRestrictions": 1139993,
    "Talent": 1369062, "TraitDefinition": 4420327,
}


def blte(b):
    """BLTE with encrypted ('E') chunks read as zeros (those sections are skipped by the table reader)."""
    hsz = struct.unpack_from(">I", b, 4)[0]
    if hsz == 0:
        return b[9:] if b[8:9] == b"N" else zlib.decompress(b[9:])
    n = int.from_bytes(b[9:12], "big")
    pos, out = hsz, []
    for i in range(n):
        cs, ds = struct.unpack_from(">II", b, 12 + 24 * i)
        blk = b[pos:pos + cs]
        pos += cs
        t = blk[:1]
        out.append(blk[1:] if t == b"N" else zlib.decompress(blk[1:]) if t == b"Z" else bytes(ds))
    return b"".join(out)


def root_all(root, wanted):
    """fdid -> [content key, ...] for every copy (locale) of the wanted files."""
    pos, out = struct.unpack_from("<I", root, 4)[0], {}
    while pos < len(root):
        n = struct.unpack_from("<I", root, pos)[0]
        rec = 16 + (0 if struct.unpack_from("<I", root, pos + 12)[0] & 0x10000000 else 8)
        p = pos + 17
        d = struct.unpack_from("<%di" % n, root, p)
        rp, fid = p + n * 4, -1
        for i in range(n):
            fid += d[i] + 1
            if fid in wanted:
                out.setdefault(fid, []).append(root[rp + i * rec:rp + i * rec + 16])
        pos = rp + n * rec
    return out


class Client:
    def __init__(self):
        g.blte = blte
        bk, self.version = g.product_build()
        cfg = {}
        for ln in open(os.path.join(g.WOW, "Data", "config", bk[:2], bk[2:4], bk), encoding="utf-8", errors="replace"):
            if "=" in ln and not ln.startswith("#"):
                k, v = ln.split("=", 1)
                cfg[k.strip()] = v.strip()
        self.idx = g.load_index()
        self.enc = g.read_ekey(self.idx, cfg["encoding"].split()[1])
        rck = bytes.fromhex(cfg["root"])
        self.root = g.read_ekey(self.idx, g.encoding_lookup(self.enc, [rck])[rck].hex())

    def file(self, fdid):
        cks = root_all(self.root, {fdid}).get(fdid, [])
        eks = g.encoding_lookup(self.enc, cks)
        for ck in cks:   # first copy that is actually installed (localised tables have one per language)
            if ck in eks and eks[ck][:9] in self.idx:
                return g.read_ekey(self.idx, eks[ck].hex())
        raise KeyError("file %d not in this client" % fdid)

    def table(self, name, dbd_dir):
        return read_wdc5(self.file(FDID[name]), os.path.join(dbd_dir, name + ".dbd"))


def dbd_layout(path, layout_hash):
    """[(column, kind, array count, signed, flags)] for the layout matching the file, in record order."""
    text = open(path, encoding="utf-8").read()
    types = {}
    for ln in text.split("\n\n")[0].splitlines()[1:]:
        m = re.match(r"(\w+)(?:<[^>]*>)?\s+(\w+)", ln.strip())
        if m:
            types[m.group(2).rstrip("?")] = m.group(1)
    for block in text.split("\n\n")[1:]:
        lines = block.strip().splitlines()
        heads = [l for l in lines if l.startswith("LAYOUT")]
        if not heads or ("%08X" % layout_hash) not in heads[0].upper():
            continue
        cols = []
        for l in lines:
            if l.startswith(("LAYOUT", "BUILD", "COMMENT")):
                continue
            m = re.match(r"(?:\$([\w,]+)\$)?(\w+)(?:<(u?)(\d+)>)?(?:\[(\d+)\])?", l.strip())
            flags, col, uns, _bits, cnt = m.groups()
            cols.append((col, types.get(col, "int"), int(cnt or 1), uns != "u", set((flags or "").split(","))))
        return cols
    raise ValueError("%s: no layout %08X - download a newer .dbd" % (os.path.basename(path), layout_hash))


def read_wdc5(b, dbd_path):
    assert b[:4] == b"WDC5", "not WDC5"
    p = 136
    (rec_count, field_count, rec_size, _sts, _th, layout_hash, _mn, _mx, _loc) = struct.unpack_from("<9I", b, p)
    flags, id_index = struct.unpack_from("<HH", b, p + 36)
    total_fields, _bpo, _lcc, _fsis, common_size, pallet_size, nsec = struct.unpack_from("<7I", b, p + 40)
    assert not flags & 1, "sparse table (offset map) not supported"
    cols = dbd_layout(dbd_path, layout_hash)
    inline = [c for c in cols if "noninline" not in c[4]]
    assert len(inline) == total_fields, "dbd column count %d != file %d" % (len(inline), total_fields)
    p += 68
    secs = []
    for _ in range(nsec):
        secs.append(struct.unpack_from("<Q8I", b, p))
        p += 40
    field_offs = [struct.unpack_from("<hH", b, p + 4 * i) for i in range(field_count)]
    p += field_count * 4
    fsi = [struct.unpack_from("<HHIIIII", b, p + 24 * i) for i in range(total_fields)]
    p += 24 * total_fields
    pallet, common = {}, {}
    for i, f in enumerate(fsi):
        if f[3] in (3, 4):
            pallet[i] = struct.unpack_from("<%dI" % (f[2] // 4), b, p)
            p += f[2]
    for i, f in enumerate(fsi):
        if f[3] == 2:
            n = f[2] // 8
            common[i] = {struct.unpack_from("<I", b, p + 8 * k)[0]: struct.unpack_from("<I", b, p + 8 * k + 4)[0] for k in range(n)}
            p += f[2]
    id_col = next((c[0] for c in cols if "id" in c[4]), None)
    rel_col = next((c[0] for c in cols if "relation" in c[4] and "noninline" in c[4]), None)
    rows = {}
    # Strings: a field holds the distance from itself to its string, counted over ALL sections' records laid end to
    # end, followed by all sections' string tables laid end to end (as WoWTools' DBCD reads it).
    all_strings = b"".join(b[s[1] + s[2] * rec_size:s[1] + s[2] * rec_size + s[3]] for s in secs)
    rec_base = 0
    for tact, foff, nrec, strsize, _end, idsize, relsize, offidcount, copycount in secs:
        recs = b[foff:foff + nrec * rec_size]
        if nrec == 0 or (tact and not any(recs[:64])):
            rec_base += nrec
            continue   # empty or encrypted section
        q = foff + nrec * rec_size + strsize
        ids = struct.unpack_from("<%dI" % (idsize // 4), b, q) if idsize else None
        q += idsize
        copies = [struct.unpack_from("<II", b, q + 8 * k) for k in range(copycount)]
        q += copycount * 8 + offidcount * 6
        rel = {}
        if relsize:
            for k in range(struct.unpack_from("<I", b, q)[0]):
                fk, ri = struct.unpack_from("<II", b, q + 12 + k * 8)
                rel[ri] = fk
        sec_rows = []
        for r in range(nrec):
            raw = recs[r * rec_size:(r + 1) * rec_size]
            bits = int.from_bytes(raw + bytes(8), "little")
            row, fi = {}, 0
            for col, kind, cnt, signed, fl in cols:
                if "noninline" in fl:
                    continue
                off, size, _add, stype, a1, a2, a3 = fsi[fi]
                vals = []
                for k in range(cnt):
                    if stype == 0:      # plain: cnt values packed one after another
                        w = size // cnt
                        v = (bits >> (off + k * w)) & ((1 << w) - 1)
                        if kind in ("string", "locstring"):
                            sp = (rec_base + r) * rec_size + (off + k * w) // 8 + v - rec_count * rec_size
                            s = all_strings[sp:all_strings.index(b"\0", sp)] if v and 0 <= sp < len(all_strings) else b""
                            v = s.decode("utf-8", "replace")
                        elif kind == "float":
                            v = struct.unpack("<f", struct.pack("<I", v & 0xFFFFFFFF))[0]
                        elif signed and w in (8, 16, 32) and v >> (w - 1):
                            v -= 1 << w
                    elif stype in (1, 5):
                        v = (bits >> off) & ((1 << a2) - 1)
                        if stype == 5 and v >> (a2 - 1):
                            v -= 1 << a2
                    elif stype == 2:
                        v = None        # filled from common data below
                    elif stype == 3:
                        v = pallet[fi][(bits >> off) & ((1 << a2) - 1)]
                    elif stype == 4:
                        v = pallet[fi][((bits >> off) & ((1 << a2) - 1)) * a3 + k]
                    if kind == "float" and stype != 0 and v is not None:
                        v = struct.unpack("<f", struct.pack("<I", v & 0xFFFFFFFF))[0]
                    elif kind != "float" and stype in (3, 4) and signed and v >> 31:
                        v -= 1 << 32
                    vals.append(v)
                row[col] = vals if cnt > 1 else vals[0]
                row["_fi_" + col] = fi
                fi += 1
            rid = ids[r] if ids else row.get(id_col)
            if id_col:
                row[id_col] = rid
            if rel_col:
                row[rel_col] = rel.get(r)
            sec_rows.append((rid, row))
        for rid, row in sec_rows:
            for col in list(row):
                if col.startswith("_fi_"):
                    fi = row.pop(col)
                    if fsi[fi][3] == 2:
                        v = common[fi].get(rid, fsi[fi][4])
                        kind = next(c[1] for c in cols if c[0] == col[4:])
                        if kind == "float":
                            v = struct.unpack("<f", struct.pack("<I", v))[0]
                        row[col[4:]] = v
            rows[rid] = row
        for new, src in copies:
            if src in rows:
                rows[new] = dict(rows[src], **({id_col: new} if id_col else {}))
        rec_base += nrec
    return rows
