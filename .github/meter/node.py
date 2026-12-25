# A throwaway server that counts what each tested version sends and receives.
import json, os
base = os.environ["ID"]
users = [{"id": base[:-2] + "%02x" % n, "email": "v%d" % n} for n in range(1, 7)]
print(json.dumps({
    "log": {"loglevel": "warning", "access": "access.log"},
    "stats": {}, "api": {"tag": "api", "listen": "127.0.0.1:10085", "services": ["StatsService"]},
    "policy": {"levels": {"0": {"statsUserUplink": True, "statsUserDownlink": True}}},
    "inbounds": [{"port": 9443, "listen": "127.0.0.1", "protocol": "vless", "settings": {"clients": users, "decryption": "none"},
                  "streamSettings": {"network": "ws", "wsSettings": {"path": "/m"}}}],
    "outbounds": [{"tag": "out", "protocol": "freedom", "settings": {"domainStrategy": "UseIPv4"}}]}))
