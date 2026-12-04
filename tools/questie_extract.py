"""Dump QuestieDB's Forever data (quests, NPCs, objects, items) to JSON for offline analysis.

QuestieDB "baked" mode keeps every entity in its .toc file as metadata lines:
  ## X-Quest-IDS: <base64 zlib CBOR id list>       (may be chunked: "~N~" then X-Quest-IDS-1..N)
  ## X-Quest-<id>-S: <base64 CBOR scalar row>      (row[fieldIndex] = value, row["p"] = table-presence bitmask)
  ## X-Quest-<id>-<fieldIndex>: <base64 CBOR table value>
Field names come from QuestieDB/src/meta/<entity>Meta.lua (read here so they stay in step).
Runtime corrections (src/corrections) are NOT applied.

Usage: python tools/questie_extract.py <outdir>
Writes <outdir>/quest.json, npc.json, object.json, item.json  ({id: {field: value}}).
"""
import base64, json, os, re, struct, sys, zlib

WOW = os.environ.get("WOW_DIR", r"C:\Program Files (x86)\World of Warcraft")
QDB = os.path.join(WOW, "_forever_", "Interface", "AddOns", "QuestieDB")
TOC = os.path.join(QDB, "QuestieDB_Forever.toc")


def cbor(data):
    pos = 0

    def length(info):
        nonlocal pos
        if info < 24:
            return info
        n = {24: 1, 25: 2, 26: 4, 27: 8}.get(info)
        if n is None:
            return None  # 31 = indefinite
        v = int.from_bytes(data[pos:pos + n], "big")
        pos += n
        return v

    def item():
        nonlocal pos
        b = data[pos]
        pos += 1
        major, info = b >> 5, b & 31
        if major == 0:
            return length(info)
        if major == 1:
            return -1 - length(info)
        if major in (2, 3):
            n = length(info)
            if n is None:
                parts = []
                while data[pos] != 0xFF:
                    parts.append(item())
                pos += 1
                return "".join(parts)
            raw = data[pos:pos + n]
            pos += n
            # Lua strings come through as byte strings (major 2): read both as UTF-8 text
            return raw.decode("utf-8", "replace")
        if major == 4:
            n = length(info)
            out = []
            if n is None:
                while data[pos] != 0xFF:
                    out.append(item())
                pos += 1
            else:
                for _ in range(n):
                    out.append(item())
            return out
        if major == 5:
            n = length(info)
            out = {}
            if n is None:
                while data[pos] != 0xFF:
                    k = item()
                    out[k] = item()
                pos += 1
            else:
                for _ in range(n):
                    k = item()
                    out[k] = item()
            return out
        if major == 6:
            length(info)
            return item()
        # major 7
        if info == 20: return False
        if info == 21: return True
        if info in (22, 23): return None
        if info == 25:
            v = struct.unpack(">e", data[pos:pos + 2])[0]; pos += 2; return v
        if info == 26:
            v = struct.unpack(">f", data[pos:pos + 4])[0]; pos += 4; return v
        if info == 27:
            v = struct.unpack(">d", data[pos:pos + 8])[0]; pos += 8; return v
        return info

    return item()


def read_meta(entity):
    """fieldIndex -> name and fieldIndex -> type, parsed from src/meta/<entity>Meta.lua."""
    src = open(os.path.join(QDB, "src", "meta", entity.lower() + "Meta.lua"), encoding="utf-8").read()
    names = {int(i): n for i, n in re.findall(r"\[(\d+)\]='(\w+)'", src.split("names = {")[1].split("}")[0])}
    types = {int(i): t for i, t in re.findall(r"\[(\d+)\]='(\w+)'", src.split("types = {")[1].split("}")[0])}
    return names, types


def lua_list(v):
    """CBOR maps with keys 1..n (Lua arrays) -> lists, recursively; other int keys stay as dict."""
    if isinstance(v, dict):
        v = {k: lua_list(x) for k, x in v.items()}
        keys = list(v.keys())
        if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [v[i] for i in range(1, len(keys) + 1)]
        return {str(k): x for k, x in v.items()}
    if isinstance(v, list):
        return [lua_list(x) for x in v]
    return v


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    store = {}
    with open(TOC, encoding="utf-8") as f:
        for line in f:
            if line.startswith("## X-"):
                k, _, v = line[3:].rstrip("\r\n").partition(": ")
                store[k] = v

    def get(key):
        v = store.get(key)
        if v and v.startswith("~") and re.fullmatch(r"~\d+~", v):
            v = "".join(store[f"{key}-{i}"] for i in range(1, int(v[1:-1]) + 1))
        return v

    for entity in ("Quest", "Npc", "Object", "Item"):
        names, types = read_meta(entity)
        prefix = f"X-{entity}-"
        ids = cbor(zlib.decompress(base64.b64decode(get(prefix + "IDS"))))
        if isinstance(ids, dict):
            ids = list(ids.values())
        result = {}
        for eid in ids:
            s = get(f"{prefix}{eid}-S")
            if s is None:
                continue
            row = cbor(base64.b64decode(s))
            rec = {}
            if isinstance(row, list):
                row = {i + 1: v for i, v in enumerate(row)}
            presence = row.get("p", 0) or 0
            for idx, name in names.items():
                if types.get(idx) == "table":
                    if presence >> (idx - 1) & 1:
                        t = get(f"{prefix}{eid}-{idx}")
                        if t is not None:
                            rec[name] = lua_list(cbor(base64.b64decode(t)))
                elif idx in row and row[idx] is not None:
                    rec[name] = row[idx]
            result[eid] = rec
        path = os.path.join(out, entity.lower() + ".json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False)
        print(f"{entity}: {len(result)} -> {path}")


if __name__ == "__main__":
    main()
