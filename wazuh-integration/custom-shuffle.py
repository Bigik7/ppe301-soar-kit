#!/usr/bin/env python3
"""
PPE 301 — Script d'intégration Wazuh SIEM -> Shuffle SOAR
Emplacement cible sur VM 2 : /var/ossec/integrations/custom-shuffle
Permissions requises       : chown root:wazuh && chmod 750

Arguments fournis automatiquement par wazuh-integratord :
  sys.argv[1] : Chemin du fichier JSON temporaire contenant l'alerte Wazuh
  sys.argv[2] : Clé API optionnelle (<api_key> dans ossec.conf)
  sys.argv[3] : URL du Webhook Shuffle (<hook_url> dans ossec.conf)
"""

import json
import logging
import sys
import urllib.error
import urllib.request
import ssl
from datetime import datetime, timezone

LOG_FILE = "/var/ossec/logs/integrations.log"
MIN_ALERT_LEVEL = 7
REQUEST_TIMEOUT_SEC = 10

logging.basicConfig(
    filename=LOG_FILE,
    level=logging.INFO,
    format="%(asctime)s [custom-shuffle] %(levelname)s: %(message)s",
)


def extract_payload(alert: dict) -> dict:
    """Construit un payload JSON normalisé et exploitable par les playbooks Shuffle."""
    rule = alert.get("rule", {})
    agent = alert.get("agent", {})
    data = alert.get("data", {})
    syscheck = alert.get("syscheck", {})

    src_ip = (
        data.get("srcip")
        or data.get("win", {}).get("eventdata", {}).get("ipAddress")
        or alert.get("srcip")
        or ""
    )

    file_hash_sha256 = (
        syscheck.get("sha256_after")
        or data.get("sha256")
        or ""
    )
    file_hash_md5 = (
        syscheck.get("md5_after")
        or data.get("md5")
        or ""
    )

    return {
        "source": "wazuh-siem",
        "timestamp": alert.get("timestamp") or datetime.now(timezone.utc).isoformat(),
        "alert_id": alert.get("id", ""),
        "rule": {
            "id": rule.get("id", ""),
            "level": int(rule.get("level", 0)),
            "description": rule.get("description", ""),
            "groups": rule.get("groups", []),
            "mitre": rule.get("mitre", {}),
        },
        "agent": {
            "id": agent.get("id", ""),
            "name": agent.get("name", "unknown"),
            "ip": agent.get("ip", ""),
        },
        "network": {
            "srcip": src_ip,
            "dstip": data.get("dstip", ""),
            "srcuser": data.get("srcuser", data.get("dstuser", "")),
        },
        "file": {
            "path": syscheck.get("path", ""),
            "md5": file_hash_md5,
            "sha256": file_hash_sha256,
            "event": syscheck.get("event", ""),
        },
        "full_log": alert.get("full_log", "")[:2000],
    }


def post_to_shuffle(hook_url: str, payload: dict, api_key: str = "") -> None:
    """Envoie le payload JSON vers le Webhook Shuffle SOAR (HTTPS)."""
    body = json.dumps(payload).encode("utf-8")
    headers = {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "User-Agent": "PPE301-Wazuh-Shuffle-Connector/1.0",
    }
    if api_key and api_key != "none":
        headers["Authorization"] = f"Bearer {api_key}"

    req = urllib.request.Request(hook_url, data=body, headers=headers, method="POST")

    # En environnement de lab local, Shuffle utilise un certificat auto-signé.
    # En production (Phase 5), remplacer par ssl.create_default_context(cafile=...)
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE

    with urllib.request.urlopen(req, timeout=REQUEST_TIMEOUT_SEC, context=ctx) as resp:
        status = resp.getcode()
        logging.info(
            "Alerte %s (niveau %s, rule %s) transmise à Shuffle — HTTP %s",
            payload["alert_id"],
            payload["rule"]["level"],
            payload["rule"]["id"],
            status,
        )


def main() -> int:
    if len(sys.argv) < 4:
        logging.error("Usage attendu : custom-shuffle <alert_file> <api_key> <hook_url>")
        return 1

    alert_file = sys.argv[1]
    api_key = sys.argv[2]
    hook_url = sys.argv[3]

    try:
        with open(alert_file, "r", encoding="utf-8") as fh:
            alert = json.load(fh)
    except Exception as exc:
        logging.error("Impossible de lire le fichier d'alerte %s : %s", alert_file, exc)
        return 1

    level = int(alert.get("rule", {}).get("level", 0))
    if level < MIN_ALERT_LEVEL:
        return 0

    payload = extract_payload(alert)

    try:
        post_to_shuffle(hook_url, payload, api_key)
    except urllib.error.HTTPError as exc:
        logging.error("Erreur HTTP lors de l'envoi à Shuffle : %s %s", exc.code, exc.reason)
        return 1
    except Exception as exc:
        logging.error("Échec d'envoi vers Shuffle (%s) : %s", hook_url, exc)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
