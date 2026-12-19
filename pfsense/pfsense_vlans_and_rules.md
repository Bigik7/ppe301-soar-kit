# Configuration du Pare-feu pfSense — VM 1 (PPE 301)

**Machine** : VM 1 — pfSense CE 2.7.x (`1 vCPU / 1 Go RAM / 16 Go disque`)  
**Rôle** : Routeur inter-VLAN, pare-feu de segmentation stricte entre VLAN 10 (Cible) et VLAN 20 (SOC), collecteur Syslog vers Wazuh et point d'application du blocage IP automatisé (Playbook 1).

---

## 1. Cartographie des interfaces réseau (VMware Workstation)

| Carte VMware | Réseau virtuel VMware | Interface pfSense | Zone / VLAN | Adresse IP / Masque |
| :--- | :--- | :--- | :--- | :--- |
| **Network Adapter 1** | `NAT` (ou `Bridged`) | `WAN` (`em0`) | Zone 1 — Externe / Internet | `DHCP` |
| **Network Adapter 2** | `VMnet10` (Host-Only) | `LAN` (`em1`) | Zone 2 — VLAN 10 (Cible/Prod) | `192.168.10.1/24` |
| **Network Adapter 3** | `VMnet20` (Host-Only) | `OPT1` (`em2`) | Zone 3 — VLAN 20 (SOC isolé) | `192.168.20.1/24` |

> **Astuce VMware** : Désactiver le serveur DHCP interne de VMware sur `VMnet10` et `VMnet20` via *Virtual Network Editor* pour éviter tout conflit d'adressage. Assigner l'IP `192.168.20.50/24` à l'adaptateur virtuel `VMnet20` du PC hôte (Poste Analyste SOC).

---

## 2. Matrice des règles de filtrage pare-feu (`R1` – `R9`)

Appliquer le principe du **moindre privilège** : toute communication non explicitement autorisée entre le VLAN 10 et le VLAN 20 est bloquée (`Default Deny`).

| ID | Interface | Action | Protocole | Source | Destination | Port(s) | Justification |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **R1** | `LAN (VLAN 10)` | **Pass** | TCP | `192.168.10.0/24` | `192.168.20.10` | `1514, 1515` | Flux Agent Wazuh (événements & enrôlement) |
| **R2** | `LAN (VLAN 10)` | **Block** | Any | `192.168.10.0/24` | `192.168.20.0/24` | `Any` | Isolation stricte du VLAN SOC (anti-mouvement latéral) |
| **R3** | `LAN (VLAN 10)` | **Pass** | TCP/UDP | `192.168.10.0/24` | `WAN / Any` | `53, 80, 443` | Navigation & mises à jour OS du poste cible |
| **R4** | `OPT1 (VLAN 20)` | **Pass** | TCP | `192.168.20.10` | `192.168.10.50` | `22, 5986` | Remédiation automatisée Shuffle/Wazuh (SSH / WinRM-S) |
| **R5** | `OPT1 (VLAN 20)` | **Pass** | TCP | `192.168.20.10` | `192.168.20.1` | `22, 443` | Blocage IP automatisé sur pfSense (SSH `easyrule` / API) |
| **R6** | `OPT1 (VLAN 20)` | **Pass** | TCP | `192.168.20.50` | `192.168.20.10` | `22, 443, 3443, 9000, 9001` | Accès Analyste SOC aux consoles Wazuh, Shuffle, TheHive, Cortex |
| **R7** | `OPT1 (VLAN 20)` | **Pass** | TCP | `192.168.20.50` | `192.168.20.1` | `443` | Administration WebConfigurator pfSense depuis le PC Hôte |
| **R8** | `OPT1 (VLAN 20)` | **Pass** | TCP/UDP | `192.168.20.10` | `WAN / Any` | `53, 123, 443` | API Threat Intel (VirusTotal, AbuseIPDB, MISP), Docker Hub & NTP |
| **R9** | `OPT1 (VLAN 20)` | **Block** | Any | `192.168.20.0/24` | `Any` | `Any` | Blocage implicite journalisé (Log enabled) de tout autre flux |

---

## 3. Activation du transfert Syslog vers Wazuh (`192.168.20.10`)

Dans l'interface WebConfigurator (`https://192.168.20.1`) :
1. Aller dans **Status → System Logs → Settings**.
2. Cocher **Enable Remote Logging**.
3. **Source Address** : `OPT1 (192.168.20.1)`.
4. **IP Protocol** : `IPv4`.
5. **Remote log servers** : `192.168.20.10:514` (UDP, ou `6514` si relais Syslog-TLS configuré).
6. **Remote Syslog Contents** : cocher **Firewall Events**, **System Events**, **Portal Auth**, **VPN Events**.
7. Cliquer sur **Save**.

---

## 4. Configuration de l'accès SSH dédié pour Shuffle (`soar-bot`)

1. Aller dans **System → Advanced → Admin Access** :
   - Cocher **Enable Secure Shell** (`Port 22`).
   - **SSHd Key Only** : sélectionner **Public Key Only** (durcissement).
2. Aller dans **System → User Manager → Add** :
   - **Username** : `soar-bot`
   - **Authorized SSH Keys** : coller le contenu de `/opt/soar/keys/id_ed25519_pfsense.pub` (généré sur VM 2 par `install_soc_vm2.sh`).
   - **Effective Privileges** : attribuer uniquement les privilèges nécessaires à l'exécution d'`easyrule` (en lab : `User - System: Shell account access`).
3. **Test de validation depuis VM 2 (`192.168.20.10`)** :
   ```bash
   ssh -i /opt/soar/keys/id_ed25519_pfsense soar-bot@192.168.20.1 "/usr/local/bin/easyrule"
   ```
   La commande doit afficher l'aide `easyrule` sans demander de mot de passe.
