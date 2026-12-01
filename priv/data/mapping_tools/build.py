import json,sys,os
sys.path.insert(0, os.path.dirname(__file__))
from mappings_src import W,V,S
HERE=os.path.dirname(os.path.abspath(__file__)); DATA=os.path.dirname(HERE)
dl_patch, lol_ver = sys.argv[1:3]
out_dir=DATA
items_path=os.path.join(DATA,'export','deadlock_items.json'); lol_path=os.path.join(DATA,'export','lol_items.json')
TAGS={"antitank","antiheal","lifesteal","spellvamp","ap","ad","attack_speed","crit","armor","magic_resist","hp","mobility","cc","shield","cdr","burn","execute","anti_cc","stealth","utility"}
items=json.load(open(items_path))
lol={str(i['id']):i for i in json.load(open(lol_path))}
byname={(i['slot'],i['name']):i for i in items}
out=[];errs=[]
for slot,src in (("weapon",W),("vitality",V),("spirit",S)):
  for name,(lid,tags,conf,reason) in src.items():
    it=byname.get((slot,name))
    if not it: errs.append(f"missing deadlock {slot}:{name}"); continue
    if lid is not None and str(lid) not in lol: errs.append(f"missing lol {lid}")
    bad=set(tags)-TAGS
    if bad: errs.append(f"bad tags {name}: {bad}")
    out.append({"deadlock_item_id":it['id'],"deadlock_name":name,"slot":slot,"tier":it['tier'],
      "lol_item_id":lid,"lol_name":lol[str(lid)]['name'] if lid else None,"tags":tags,"confidence":conf,
      "reason":reason,"deadlock_patch":dl_patch,"lol_version":lol_ver})
unmapped=[f"{s}:{n}" for (s,n) in byname if n not in {"weapon":W,"vitality":V,"spirit":S}[s]]
if errs or unmapped: print("ERRORS",errs,"UNMAPPED",unmapped); sys.exit(1)
out.sort(key=lambda m:(["weapon","vitality","spirit"].index(m['slot']),m['tier'],m['deadlock_name']))
json.dump(out,open(os.path.join(out_dir,'mappings.json'),'w'),ensure_ascii=False,indent=2)
TH=0.6
shown=[m for m in out if m['lol_item_id'] and m['confidence']>=TH]
low=[m for m in out if m['lol_item_id'] and m['confidence']<TH]
nul=[m for m in out if not m['lol_item_id']]
L=["# Relatório de mapeamentos Deadlock → LoL","",f"Patch Deadlock: `{dl_patch}` · Data Dragon: `{lol_ver}` · limiar de exibição: {TH}","",
f"- Total: **{len(out)}** itens de loja",f"- Exibidos (equivalente com confiança ≥ {TH}): **{len(shown)}**",
f"- Com candidato abaixo do limiar (aparecem como \"Sem equivalente\"): **{len(low)}**",f"- Sem equivalente (`lol_item_id: null`): **{len(nul)}**","",
"## Para revisar: baixa confiança (candidato existe, mas fica oculto)","","| Deadlock | Slot/Tier | LoL candidato | Conf. | Motivo |","|---|---|---|---|---|"]
for m in sorted(low,key=lambda m:-m['confidence']): L.append(f"| {m['deadlock_name']} | {m['slot']} T{m['tier']} | {m['lol_name']} | {m['confidence']:.2f} | {m['reason']} |")
L+=["","## Todos os pares",""]
for slot in ["weapon","vitality","spirit"]:
  L+=[f"### {slot}","","| Deadlock | Tier | LoL | Conf. | Tags | Motivo |","|---|---|---|---|---|---|"]
  for m in [x for x in out if x['slot']==slot]:
    L.append(f"| {m['deadlock_name']} | T{m['tier']} | {m['lol_name'] or '—'} | {m['confidence']:.2f} | {', '.join(m['tags'])} | {m['reason']} |")
  L.append("")
open(os.path.join(out_dir,'mappings_report.md'),'w').write("\n".join(L)+"\n")
print(f"total={len(out)} shown={len(shown)} low={len(low)} null={len(nul)}")
