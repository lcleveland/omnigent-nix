"""PROTOTYPE: tiny CDP driver. usage: cdp.py <outdir> <steps.txt>
Each line: 'go <path>' | 'js <expr>' | 'shot <name>' | 'text <name>' | 'sleep <s>'."""
import asyncio, base64, json, sys, httpx, websockets

async def main(out, steps):
    tab = httpx.put("http://127.0.0.1:9222/json/new?about:blank").json()
    async with websockets.connect(tab["webSocketDebuggerUrl"], max_size=2**26) as ws:
        n = 0
        async def call(method, **params):
            nonlocal n; n += 1; await ws.send(json.dumps({"id": n, "method": method, "params": params}))
            while True:
                m = json.loads(await ws.recv())
                if m.get("id") == n: return m.get("result", m)
        await call("Emulation.setDeviceMetricsOverride", width=1400, height=1000, deviceScaleFactor=1, mobile=False)
        async def ev(expr):
            r = await call("Runtime.evaluate", expression=expr, awaitPromise=True, returnByValue=True)
            return r.get("result", {}).get("value", r)
        for line in open(steps):
            line = line.rstrip("\n")
            if not line or line.startswith("#"): continue
            op, _, arg = line.partition(" ")
            if op == "go": await call("Page.navigate", url="http://127.0.0.1:6767" + arg); await asyncio.sleep(4)
            elif op == "sleep": await asyncio.sleep(float(arg))
            elif op == "js": print("js:", arg[:80], "=>", json.dumps(await ev(arg))[:1500], flush=True)
            elif op == "text": t = await ev("document.body.innerText"); open(f"{out}/{arg}.txt", "w").write(t); print(f"--- {arg}\n{t[:3000]}", flush=True)
            elif op == "shot":
                r = await call("Page.captureScreenshot", format="png"); open(f"{out}/{arg}.png", "wb").write(base64.b64decode(r["data"]))

asyncio.run(main(*sys.argv[1:]))
