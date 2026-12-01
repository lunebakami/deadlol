"""Builds priv/data/mappings.json and priv/data/mappings_report.md from mappings_src.py.

Usage: python3 priv/data/mapping_tools/build.py <deadlock_client_version> <ddragon_version>

Reads the catalog exports (mix deadlol.export), validates names, ids, tags and scores,
and fails listing every problem (including shop items without a mapping).
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mappings_src import S, V, W  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.dirname(HERE)
EFFECT_WEIGHT, ATTRIBUTE_WEIGHT = 2, 1
THRESHOLD = 0.6
TAGS = {
    "antitank", "antiheal", "lifesteal", "spellvamp", "ap", "ad", "attack_speed", "crit",
    "armor", "magic_resist", "hp", "mobility", "cc", "shield", "cdr", "burn", "execute",
    "anti_cc", "stealth", "utility",
}
SLOTS = (("weapon", W), ("vitality", V), ("spirit", S))
KIND_LABEL = {"item": "item", "summoner_spell": "feitiço"}


def confidence(effect, attributes):
    total = EFFECT_WEIGHT * effect + ATTRIBUTE_WEIGHT * attributes
    return round(total / (EFFECT_WEIGHT + ATTRIBUTE_WEIGHT), 2)


def main(dl_patch, lol_version):
    export = os.path.join(DATA, "export")
    items = json.load(open(os.path.join(export, "deadlock_items.json")))
    lol = {i["id"]: i for i in json.load(open(os.path.join(export, "lol_items.json")))}
    by_name = {(i["slot"], i["name"]): i for i in items}

    out, errors = [], []
    for slot, source in SLOTS:
        for name, entry in source.items():
            if len(entry) != 5:
                errors.append(f"{name}: expected (lol_id, tags, effect, attributes, reason)")
                continue
            lol_id, tags, effect, attributes, reason = entry
            item = by_name.get((slot, name))
            if not item:
                errors.append(f"unknown Deadlock item {slot}:{name}")
                continue
            if lol_id is not None and lol_id not in lol:
                errors.append(f"{name}: unknown LoL id {lol_id}")
                continue
            if set(tags) - TAGS:
                errors.append(f"{name}: invalid tags {set(tags) - TAGS}")
            if not all(0 <= x <= 1 for x in (effect, attributes)):
                errors.append(f"{name}: scores must be within 0..1")
            if len(reason) > 255:
                errors.append(f"{name}: reason over 255 chars")

            target = lol.get(lol_id) if lol_id is not None else None
            out.append({
                "deadlock_item_id": item["id"],
                "deadlock_name": name,
                "slot": slot,
                "tier": item["tier"],
                "lol_item_id": lol_id,
                "lol_name": target["name"] if target else None,
                "lol_kind": target.get("kind", "item") if target else None,
                "tags": tags,
                "effect_score": effect,
                "attribute_score": attributes,
                "confidence": confidence(effect, attributes) if target else 0.0,
                "reason": reason,
                "deadlock_patch": dl_patch,
                "lol_version": lol_version,
            })

    mapped = {(s, n) for s, src in SLOTS for n in src}
    unmapped = sorted(f"{s}:{n}" for (s, n) in by_name if (s, n) not in mapped)
    if errors or unmapped:
        for e in errors:
            print("ERROR", e)
        for u in unmapped:
            print("UNMAPPED", u)
        sys.exit(1)

    slot_order = [s for s, _ in SLOTS]
    out.sort(key=lambda m: (slot_order.index(m["slot"]), m["tier"], m["deadlock_name"]))
    with open(os.path.join(DATA, "mappings.json"), "w") as f:
        json.dump(out, f, ensure_ascii=False, indent=2)
        f.write("\n")

    write_report(out, dl_patch, lol_version)


def lol_label(m):
    if not m["lol_name"]:
        return "—"
    return m["lol_name"] + (" *(feitiço)*" if m["lol_kind"] == "summoner_spell" else "")


def write_report(out, dl_patch, lol_version):
    shown = [m for m in out if m["lol_item_id"] is not None and m["confidence"] >= THRESHOLD]
    low = [m for m in out if m["lol_item_id"] is not None and m["confidence"] < THRESHOLD]
    none = [m for m in out if m["lol_item_id"] is None]
    spells = [m for m in shown if m["lol_kind"] == "summoner_spell"]

    lines = [
        "# Relatório de mapeamentos Deadlock → LoL",
        "",
        f"Patch Deadlock: `{dl_patch}` · Data Dragon: `{lol_version}` · limiar de exibição: {THRESHOLD}",
        "",
        f"Confiança = ({EFFECT_WEIGHT} × efeito + {ATTRIBUTE_WEIGHT} × atributos) / "
        f"{EFFECT_WEIGHT + ATTRIBUTE_WEIGHT}. O **efeito** (o que o item faz) pesa o dobro dos "
        "**atributos** (os números).",
        "",
        f"- Total: **{len(out)}** itens de loja",
        f"- Exibidos (confiança ≥ {THRESHOLD}): **{len(shown)}**, sendo {len(spells)} feitiços de invocador",
        f"- Com candidato abaixo do limiar (aparecem como \"Sem equivalente\"): **{len(low)}**",
        f"- Sem equivalente (`lol_item_id: null`): **{len(none)}**",
        "",
        "## Para revisar: candidatos abaixo do limiar",
        "",
        "| Deadlock | Slot/Tier | LoL candidato | Efeito | Atrib. | Conf. | Motivo |",
        "|---|---|---|---|---|---|---|",
    ]
    for m in sorted(low, key=lambda m: -m["confidence"]):
        lines.append(
            f"| {m['deadlock_name']} | {m['slot']} T{m['tier']} | {lol_label(m)} | "
            f"{m['effect_score']:.2f} | {m['attribute_score']:.2f} | {m['confidence']:.2f} | {m['reason']} |"
        )

    lines += ["", "## Todos os pares", ""]
    for slot, _ in SLOTS:
        lines += [
            f"### {slot}",
            "",
            "| Deadlock | Tier | LoL | Efeito | Atrib. | Conf. | Tags | Motivo |",
            "|---|---|---|---|---|---|---|---|",
        ]
        for m in (x for x in out if x["slot"] == slot):
            scores = (
                f"{m['effect_score']:.2f} | {m['attribute_score']:.2f} | {m['confidence']:.2f}"
                if m["lol_item_id"] is not None
                else "— | — | —"
            )
            lines.append(
                f"| {m['deadlock_name']} | T{m['tier']} | {lol_label(m)} | {scores} | "
                f"{', '.join(m['tags'])} | {m['reason']} |"
            )
        lines.append("")

    with open(os.path.join(DATA, "mappings_report.md"), "w") as f:
        f.write("\n".join(lines) + "\n")

    print(
        f"total={len(out)} shown={len(shown)} (spells={len(spells)}) "
        f"low={len(low)} none={len(none)}"
    )


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:3])
