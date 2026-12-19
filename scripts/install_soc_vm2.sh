#!/usr/bin/env bash
# ==============================================================================
# PPE 301 — Script d'initialisation de la VM 2 (Serveur SOC tout-en-un)
# OS cible : Ubuntu Server 22.04 LTS / 24.04 LTS (4 vCPU / 6 Go RAM / 80 Go SSD)
# IP cible : 192.168.20.10/24 (VLAN 20 — SOC isolé, passerelle pfSense 192.168.20.1)
# Usage    : sudo ./install_soc_vm2.sh [INTERFACE_RESEAU]
# ==============================================================================

set -euo pipefail

NET_IFACE="${1:-ens33}"
SOC_IP="192.168.20.10/24"
GATEWAY_IP="192.168.20.1"
DNS_SERVERS="192.168.20.1, 1.1.1.1"
SOAR_BASE="/opt/soar"

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERREUR] Ce script doit être exécuté en tant que root (sudo)." >&2
  exit 1
fi

echo "=== [1/6] Vérification des prérequis matériels (VM 2) ==="
TOTAL_RAM_MB=$(awk '/MemTotal/ {printf "%d", $2/1024}' /proc/meminfo)
CPU_CORES=$(nproc)
echo "  -> vCPU détectés : ${CPU_CORES} (recommandé : 4)"
echo "  -> RAM détectée  : ${TOTAL_RAM_MB} Mo (recommandé : >= 6000 Mo)"

echo "=== [2/6] Configuration de l'adresse IP statique Netplan (${SOC_IP}) ==="
if ip link show "${NET_IFACE}" >/dev/null 2>&1; then
  cat <<NETPLAN > /etc/netplan/01-soc-static.yaml
network:
  version: 2
  renderer: networkd
  ethernets:
    ${NET_IFACE}:
      dhcp4: false
      addresses:
        - ${SOC_IP}
      routes:
        - to: default
          via: ${GATEWAY_IP}
      nameservers:
        addresses: [${DNS_SERVERS}]
NETPLAN
  chmod 600 /etc/netplan/01-soc-static.yaml
  netplan apply
  echo "  -> Netplan appliqué sur ${NET_IFACE}."
else
  echo "  [AVERTISSEMENT] Interface ${NET_IFACE} introuvable. Passez le nom exact en argument (ex: sudo $0 eth0)."
fi

echo "=== [3/6] Paramétrage noyau (vm.max_map_count=262144) & NTP ==="
cat <<SYSCTL > /etc/sysctl.d/99-soar-opensearch.conf
# Requis par OpenSearch (Wazuh Indexer & Shuffle) et Elasticsearch (Cortex)
vm.max_map_count=262144
fs.file-max=65536
SYSCTL
sysctl --system >/dev/null
timedatectl set-ntp true || true

echo "=== [4/6] Installation de Docker Engine & Docker Compose Plugin ==="
apt-get update -y
apt-get install -y ca-certificates curl gnupg lsb-release jq ufw openssh-client

install -m 0755 -d /etc/apt/keyrings
if [[ ! -f /etc/apt/keyrings/docker.asc ]]; then
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
fi

UBUNTU_CODENAME=$(. /etc/os-release && echo "${VERSION_CODENAME}")
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME} stable"   > /etc/apt/sources.list.d/docker.list

apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker

echo "=== [5/6] Préparation de l'arborescence ${SOAR_BASE} ==="
mkdir -p "${SOAR_BASE}/shuffle/shuffle-apps"          "${SOAR_BASE}/shuffle/shuffle-files"          "${SOAR_BASE}/shuffle/shuffle-database"          "${SOAR_BASE}/keys"
chmod 755 "${SOAR_BASE}/shuffle"
chmod 700 "${SOAR_BASE}/keys"

# Génération d'une clé SSH dédiée pour la remédiation pfSense / VM 3 si absente
if [[ ! -f "${SOAR_BASE}/keys/id_ed25519_pfsense" ]]; then
  ssh-keygen -t ed25519 -N "" -C "soar-bot@vm2-soc" -f "${SOAR_BASE}/keys/id_ed25519_pfsense"
  echo "  -> Clé publique SSH générée : ${SOAR_BASE}/keys/id_ed25519_pfsense.pub"
fi

echo "=== [6/6] Configuration du pare-feu local UFW ==="
ufw default deny incoming
ufw default allow outgoing
ufw allow from 192.168.20.0/24 to any port 22 proto tcp comment "SSH Admin VLAN 20"
ufw allow from 192.168.20.0/24 to any port 443 proto tcp comment "Wazuh Dashboard"
ufw allow from 192.168.20.0/24 to any port 3443 proto tcp comment "Shuffle SOAR HTTPS"
ufw allow from 192.168.20.0/24 to any port 9000 proto tcp comment "TheHive 5"
ufw allow from 192.168.20.0/24 to any port 9001 proto tcp comment "Cortex 3"
ufw allow from 192.168.10.0/24 to any port 1514 proto tcp comment "Wazuh Agent Events"
ufw allow from 192.168.10.0/24 to any port 1515 proto tcp comment "Wazuh Agent Enrollment"
ufw allow from 192.168.20.1 to any port 514 proto udp comment "pfSense Syslog UDP"
ufw allow from 192.168.20.1 to any port 6514 proto tcp comment "pfSense Syslog TLS"
ufw --force enable

echo "=============================================================================="
echo "[OK] VM 2 prête ! Vérifications :"
echo "  - Docker         : $(docker --version)"
echo "  - Docker Compose : $(docker compose version)"
echo "  - max_map_count  : $(sysctl -n vm.max_map_count)"
echo "Étapes suivantes :"
echo "  1) Installer Wazuh SIEM single-node (wazuh-install.sh -a)"
echo "  2) Copier .env.example vers .env et lancer : docker compose -f docker-compose.soar.yml up -d"
echo "=============================================================================="
