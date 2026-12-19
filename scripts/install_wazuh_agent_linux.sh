#!/usr/bin/env bash
# ==============================================================================
# PPE 301 — Déploiement de l'Agent Wazuh sur VM 3 (Linux / Ubuntu Desktop)
# IP VM 3         : 192.168.10.50/24 (VLAN 10 — Cible / Production)
# Serveur Wazuh   : 192.168.20.10 (VLAN 20 — SOC isolé)
# Usage           : sudo ./install_wazuh_agent_linux.sh
# ==============================================================================

set -euo pipefail

WAZUH_MANAGER="192.168.20.10"
WAZUH_AGENT_NAME="${1:-vm3-cible-linux}"
WAZUH_VERSION="4.9.2-1"

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERREUR] Exécutez ce script avec sudo." >&2
  exit 1
fi

echo "=== [1/4] Ajout du dépôt officiel Wazuh ==="
apt-get update -y
apt-get install -y curl gnupg apt-transport-https openssh-server

curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --no-default-keyring   --keyring gnupg-ring:/usr/share/keyrings/wazuh.gpg --import
chmod 644 /usr/share/keyrings/wazuh.gpg

echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main"   > /etc/apt/sources.list.d/wazuh.list

echo "=== [2/4] Installation de l'agent Wazuh (Manager=${WAZUH_MANAGER}) ==="
apt-get update -y
WAZUH_MANAGER="${WAZUH_MANAGER}" WAZUH_AGENT_NAME="${WAZUH_AGENT_NAME}"   apt-get install -y "wazuh-agent=${WAZUH_VERSION}" ||   WAZUH_MANAGER="${WAZUH_MANAGER}" WAZUH_AGENT_NAME="${WAZUH_AGENT_NAME}" apt-get install -y wazuh-agent

echo "=== [3/4] Préparation du dossier de quarantaine et du compte soar-remediation ==="
mkdir -p /var/quarantine
chmod 700 /var/quarantine
if ! id -u soar-remediation >/dev/null 2>&1; then
  useradd -m -s /bin/bash soar-remediation
  echo "soar-remediation ALL=(root) NOPASSWD: /bin/mkdir -p /var/quarantine, /bin/chmod, /bin/mv"     > /etc/sudoers.d/soar-remediation
  chmod 440 /etc/sudoers.d/soar-remediation
fi

echo "=== [4/4] Activation et démarrage du service wazuh-agent ==="
systemctl daemon-reload
systemctl enable --now wazuh-agent
systemctl --no-pager status wazuh-agent || true

echo "[OK] Agent Wazuh (${WAZUH_AGENT_NAME}) configuré vers ${WAZUH_MANAGER}."
