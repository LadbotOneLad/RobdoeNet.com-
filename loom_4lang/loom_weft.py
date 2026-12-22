import hashlib, json, sys, urllib.request
from datetime import datetime, timezone

def rpc(url, method):
    req = urllib.request.Request(
        url,
        data=json.dumps({"jsonrpc":"2.0","method":method,"params":[],"id":1}).encode(),
        headers={"Content-Type":"application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=5) as r:
        return json.loads(r.read().decode())["result"]

url, ledger = sys.argv[1], sys.argv[2]
chain_hex, block_hex = rpc(url, "eth_chainId"), rpc(url, "eth_blockNumber")
prev_root = "0" * 64
try:
    with open(ledger, "r", encoding="utf-8") as f:
        lines = [ln.strip() for ln in f if ln.strip()]
    if lines:
        prev_root = json.loads(lines[-1]).get("rootSha256", prev_root)
except FileNotFoundError:
    pass
ts = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
payload = f"{ts}|{prev_root}|{url}|{int(chain_hex,16)}|{block_hex}"
root_sha = hashlib.sha256(payload.encode()).hexdigest()
entry = {"sealId":f"LOOM_{int(block_hex,16)}","primaryHost":"RobdoeNet.com","rpcUrl":url,"chainId":int(chain_hex,16),"blockHex":block_hex,"tsUtc":ts,"prevRoot":prev_root,"rootSha256":root_sha}
with open(ledger, "a", encoding="utf-8") as f:
    f.write(json.dumps(entry, separators=(",",":")) + "\n")
print(json.dumps(entry))
