# PPE 301 — Kit Technique de Déploiement SOAR (IPNet Institute of Technology)

**Projet** : Conception et développement d'une solution SOAR  
**Code PPE** : PPE 301 | **Filière & Promotion** : CS 2025 | **Phase 3** : Manuel de déploiement  
**Équipe projet** : SENA O. Jannis, OURO-GNENI Ikram, AKPABLA Y. Léa  
**Chef de Département** : Jonas YANKIKA — Département des Tech Labs (IPNet)

---

## 1. Vue d'ensemble de l'architecture (Lab léger 3 VMs)

Ce kit accompagne le **Manuel de déploiement Phase 3** (`PPE301_Phase3_Manuel_Deploiement_SOAR.pdf` / `.docx`). Il permet de déployer la plateforme SOAR complète sur un PC hôte équipé de **VMware Workstation** (**7 vCPU / 9 Go RAM** au total) :

| Machine | Rôle | OS / Pile | Ressources | Adresse(s) IP |
| :--- | :--- | :--- | :--- | :--- |
| **VM 1** | Pare-feu & routeur inter-VLAN | pfSense CE 2.7.x | 1 vCPU / 1 Go RAM / 16 Go | WAN: DHCP · VLAN 10: `192.168.10.1/24` · VLAN 20: `192.168.20.1/24` |
| **VM 2** | Serveur SOC tout-en-un | Ubuntu Server 22.04/24.04 LTS + Docker | 4 vCPU / 6 Go RAM / 80 Go SSD | `192.168.20.10/24` (VLAN 20 — SOC isolé) |
| **VM 3** | Poste Cible / Victime | Windows 10 ou Ubuntu Desktop + Agent Wazuh | 2 vCPU / 2 Go RAM / 40 Go | `192.168.10.50/24` (VLAN 10 — Production/Cible) |
| **PC Hôte** | Poste Analyste SOC | Navigateur Web (HTTPS) | Hôte VMware | `192.168.20.50/24` (Interface Host-Only VMnet20) |

---

## 2. Arborescence du kit

```text
PPE301_SOAR_Kit/
├── README.md                                         # Guide de démarrage rapide (ce fichier)
├── .env.example                                      # Variables d'environnement (modèle sans secrets)
├── docker-compose.soar.yml                           # Stack Docker : Shuffle SOAR + TheHive 5 + Cortex 3
├── pfsense/
│   └── pfsense_vlans_and_rules.md                    # Configuration interfaces, règles R1–R9, Syslog, SSH/API
├── scripts/
│   ├── install_soc_vm2.sh                            # Préparation Ubuntu VM 2 (Netplan, sysctl, Docker, UFW)
│   ├── install_wazuh_agent_linux.sh                  # Déploiement agent Wazuh sur VM 3 Linux
│   └── install_wazuh_agent_windows.ps1               # Déploiement agent Wazuh + WinRM sur VM 3 Windows
├── wazuh-integration/
│   ├── custom-shuffle.py                             # Script d'intégration Wazuh -> Shuffle Webhook
│   └── ossec_integration_snippet.xml                 # Bloc <integration> à ajouter dans /var/ossec/etc/ossec.conf
└── playbooks/
    ├── playbook1_bruteforce_ssh_rdp_pfsense.json     # Playbook 1 : Brute-force SSH/RDP -> Blocage pfSense -> TheHive
    └── playbook2_malware_hash_quarantine.json        # Playbook 2 : Hash malveillant -> VirusTotal/Cortex -> Quarantaine
```

---

## 3. Ordre recommandé de déploiement

1. **VM 1 (pfSense)** : Suivre `pfsense/pfsense_vlans_and_rules.md` pour créer les interfaces `WAN`, `LAN (VLAN 10)` et `OPT1 (VLAN 20)`, appliquer les règles `R1` à `R9`, activer le transfert Syslog vers `192.168.20.10` et configurer la clé SSH dédiée pour Shuffle.
2. **VM 2 (Serveur SOC Ubuntu)** :
   ```bash
   sudo chmod +x scripts/install_soc_vm2.sh
   sudo ./scripts/install_soc_vm2.sh
   ```
   Installer **Wazuh SIEM (single-node)** via l'installeur officiel Wazuh (`wazuh-install.sh -a`), puis déployer la stack SOAR :
   ```bash
   cp .env.example .env
   nano .env   # Remplacer tous les placeholders par vos clés/mots de passe de lab
   docker compose -f docker-compose.soar.yml up -d
   docker compose -f docker-compose.soar.yml ps
   ```
3. **VM 3 (Poste Cible)** :
   - Sur **Ubuntu/Linux** : `sudo ./scripts/install_wazuh_agent_linux.sh`
   - Sur **Windows 10/11 (PowerShell Admin)** : `.\scripts\install_wazuh_agent_windows.ps1`
4. **Interconnexion Wazuh → Shuffle** :
   ```bash
   sudo cp wazuh-integration/custom-shuffle.py /var/ossec/integrations/custom-shuffle
   sudo chown root:wazuh /var/ossec/integrations/custom-shuffle
   sudo chmod 750 /var/ossec/integrations/custom-shuffle
   # Ajouter le bloc de wazuh-integration/ossec_integration_snippet.xml dans /var/ossec/etc/ossec.conf
   sudo systemctl restart wazuh-manager
   ```
5. **Import des Playbooks Shuffle** :
   - Ouvrir `https://192.168.20.10:3443`
   - Importer `playbooks/playbook1_bruteforce_ssh_rdp_pfsense.json` et `playbooks/playbook2_malware_hash_quarantine.json`
   - Renseigner les clés API (AbuseIPDB, VirusTotal, TheHive, Cortex, pfSense SSH, SMTP) dans les paramètres d'authentification Shuffle.

---

## 4. Accès aux consoles web (depuis le PC Hôte `192.168.20.50`)

- **Wazuh Dashboard (SIEM)** : `https://192.168.20.10:443`
- **Shuffle SOAR (Orchestration)** : `https://192.168.20.10:3443`
- **TheHive 5 (Gestion d'incidents)** : `http://192.168.20.10:9000`
- **Cortex 3 (Analyseurs Threat Intel)** : `http://192.168.20.10:9001`
- **pfSense WebConfigurator** : `https://192.168.20.1`

---

## 5. Roadmap

### Déjà fait
- [x] Architecture du lab léger à 3 VM (pfSense, serveur SOC, poste cible) dimensionnée pour VMware Workstation.
- [x] Configuration pfSense : interfaces WAN / VLAN 10 / VLAN 20, règles R1 à R9, Syslog vers Wazuh, accès SSH dédié pour Shuffle.
- [x] Scripts d'installation : préparation de la VM 2 (Docker, UFW) et agents Wazuh pour Linux et Windows.
- [x] Stack Docker Compose : Shuffle SOAR, TheHive 5, Cortex 3 et leurs bases (OpenSearch, Cassandra, MinIO, Elasticsearch).
- [x] Intégration Wazuh → Shuffle (script `custom-shuffle.py` et bloc `<integration>`).
- [x] Deux playbooks Shuffle : brute-force SSH/RDP avec blocage pfSense, et quarantaine d'un hash malveillant.
- [x] Modèle `.env.example` sans secrets réels.

### Prochaines étapes
- [ ] Déployer le lab complet sur les 3 VM et valider les deux playbooks de bout en bout.
- [ ] Ajouter des captures de preuves (alertes, tickets TheHive, blocages pfSense) pour le rapport.
- [ ] Étudier un mini-SIEM en Python comme alternative à Wazuh (piste évoquée pour le projet).
- [ ] Ajouter d'autres playbooks (hameçonnage, exfiltration, compte compromis).
- [ ] Durcir les accès : TLS avec certificats internes, rotation des clés API, sauvegarde des bases.
