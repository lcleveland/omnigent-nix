# Throwaway: summarize exported session transcripts (status, errors, assistant text).
import json, sys
for f in sys.argv[1:]:
    rs = [json.loads(l) for l in open(f)]
    meta = rs[0]; lab = meta.get("labels") or {}
    print(f"=== {f} status={meta['status']} agent={meta['agent_name']}")
    for k in ("omnigent.last_task_error_code", "omnigent.last_task_error_message"):
        if lab.get(k): print("  ", k, lab[k][:400])
    for r in rs[1:]:
        t = r.get("type")
        if t == "error": print("   error:", r.get("code"), (r.get("message") or "")[:300])
        if t == "message" and r.get("role") == "assistant":
            print("   assistant:", json.dumps(r.get("content"))[:300])
