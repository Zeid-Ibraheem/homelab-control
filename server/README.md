# server/

Point d'entrée du téléphone sur le **serveur toujours allumé** (phases 1, 2, 4 et 6) : il répond lui-même, ou relaie vers la tour.

## Contenu

| Fichier | Installé dans | Rôle |
|---|---|---|
| `homelab` | `/usr/local/bin/homelab` | Script lancé par la clé « actions » : liste fermée d'actions, réponses en JSON, journal |
| `homelab-root` | `/usr/local/lib/homelab/homelab-root` | Les seules actions qui demandent les droits root (réveil, lecture des disques et des journaux, redémarrage d'un service autorisé), permises par `sudo` avec des arguments fixes |
| `sshd-homelab.conf` | `/etc/ssh/sshd_config.d/50-homelab.conf` | Le compte `homelab` ne peut lancer que le script |
| `homelab-webcam.service` | `/etc/systemd/system/homelab-webcam.service` | Modèle du serveur vidéo de la webcam (ustreamer), en écoute locale uniquement, si `WEBCAM_DEVICE` est rempli |
| `homelab-motion.service`, `homelab-motion.conf` | `/etc/systemd/system/homelab-motion.service`, `/etc/homelab/motion.conf` | Détection de mouvement (motion) sur le flux local de la webcam, si `MOTION_DETECT="yes"` |
| `homelab-motion-event` | `/usr/local/lib/homelab/homelab-motion-event` | Lancé par motion au début et à la fin de chaque mouvement : écrit le journal `events.log` |
| `homelab-watchdog` | `/usr/local/lib/homelab/homelab-watchdog` | Surveillances lancées par des minuteurs : relance du câble vers la tour, relance du Wi-Fi puis redémarrage si Internet reste coupé |
| `homelab-backup-export` | `/usr/local/lib/homelab/homelab-backup-export` | Seule commande permise à la clé de sauvegarde de la tour : une archive, en lecture seule, de `BACKUP_SOURCES` |
| `install.sh` | | Installation, ajout d'une clé (« actions » ou terminal), désinstallation |

La bibliothèque commune ([`common/lib.sh`](../common/lib.sh)) est installée dans `/usr/local/lib/homelab/lib.sh`.

Pour piloter la tour, le serveur utilise sa **propre clé**, créée par l'installation (`/var/lib/homelab/.ssh/id_tower`), dont la partie publique est copiée dans `/etc/homelab/server-relay.pub`. Sur la tour, elle ne peut lancer que le script `tour` (voir [`tower/README.md`](../tower/README.md)).

Le serveur joint la tour par le câble direct s'il répond, sinon par le VPN, toujours en IPv4. Si la connexion SSH échoue sur le câble, il réessaie par le VPN ; il ne réessaie **jamais** quand la commande a pu être lancée, pour qu'une action ne soit jamais exécutée deux fois. L'empreinte de la tour est enregistrée à la toute première connexion (`/var/lib/homelab/.ssh/known_hosts_tower`) et vérifiée ensuite par les deux chemins.

## Les protections, de l'extérieur vers l'intérieur

1. **Compte dédié** `homelab` : sans mot de passe, sans droits d'administrateur.
2. **La clé « actions »** est enregistrée avec `restrict,command="…",from="…"` : pas de terminal, uniquement depuis le VPN, et aucun tunnel, sauf celui vers la webcam si elle est configurée (vers son seul port local).
3. **SSH impose le script** à ce compte (`ForceCommand`), même si une clé était ajoutée sans restriction.
4. **Le script** n'exécute jamais le texte reçu : il le compare à une liste fermée d'actions, n'accepte que des minuscules, chiffres, espaces et tirets (64 caractères au plus) et vérifie chaque argument.
5. **`sudo`** n'autorise que des commandes aux arguments fixes : `homelab-root wake`, `homelab-root health` (lecture seule), et `homelab-root restart NOM` pour chaque service de `SERVER_RESTARTABLE`, un par un.
6. **La configuration est lue sans être exécutée**, et chaque valeur est validée avant d'être utilisée dans une commande.

## Installation

Sur la machine où se trouve le dépôt, copier vers le serveur **uniquement les fichiers commités** (donc déjà vérifiés par les verrous) :

```bash
git archive HEAD | ssh utilisateur@serveur 'rm -rf ~/hl-new && mkdir ~/hl-new && tar -x -C ~/hl-new && rm -rf ~/homelab-control && mv ~/hl-new ~/homelab-control'
```

L'ancienne copie n'est remplacée que si l'archive est arrivée en entier. Coller une commande à la fois : quand plusieurs lignes sont collées d'un coup, les suivantes peuvent être lues par la commande en cours (par exemple une demande de mot de passe).

Sur le serveur :

```bash
sudo ~/homelab-control/server/install.sh   # 1er lancement : crée /etc/homelab/homelab.conf
sudoedit /etc/homelab/homelab.conf         # remplacer les valeurs d'exemple
sudo ~/homelab-control/server/install.sh   # installe et lance un premier test
```

L'installation vérifie que SSH applique vraiment le réglage (`sshd -T`) et que `sudo` lit `/etc/sudoers.d`, et prévient si SSH n'accepte qu'une liste de comptes (`AllowUsers`…) : `homelab` doit alors y être ajouté. Pour une mise à jour, recopier le dépôt et relancer la même commande.

Puis autoriser la clé « actions » du téléphone (voir ci-dessous).

## Clé « actions » du téléphone

L'**application** crée sa propre clé et affiche la commande `add-key` à lancer (voir [`app/README.md`](../app/README.md)). Pour un **terminal** sur le téléphone (Termux…), créer une autre clé, dédiée : chaque appareil a la sienne, et chacune se retire séparément.

Dans le terminal du téléphone :

```bash
ssh-keygen -t ed25519 -f ~/.ssh/homelab_actions -C telephone-actions
```

L'envoyer sur le serveur, puis l'autoriser :

```bash
cat ~/.ssh/homelab_actions.pub | ssh utilisateur@serveur 'cat > /tmp/actions.pub'
# sur le serveur :
sudo ~/homelab-control/server/install.sh add-key "$(cat /tmp/actions.pub)" && rm /tmp/actions.pub
```

Dans `~/.ssh/config` du téléphone :

```
Host hl
    HostName serveur
    User homelab
    IdentityFile ~/.ssh/homelab_actions
    IdentitiesOnly yes
    AddressFamily inet
```

## Clé du terminal de l'application

Le terminal de l'application utilise une clé séparée, avec un accès complet à **ton** compte. L'application affiche la commande qui l'autorise ; elle se lance avec `sudo` depuis ton compte :

```bash
sudo ~/homelab-control/server/install.sh add-terminal-key "ssh-ed25519 AAAA… homelab-terminal"
```

La clé est ajoutée à `~/.ssh/authorized_keys` de ton compte avec `from="…"` = les adresses de `ACTIONS_KEY_FROM` (celles du téléphone), et `restrict,pty,port-forwarding` : un terminal et des tunnels (le terminal de la tour passe par ici), rien d'autre. Relancer la commande remplace la ligne de cette clé, par exemple après un changement de `ACTIONS_KEY_FROM`.

## Actions

| Commande | Effet |
|---|---|
| `ssh hl status` | État du serveur, du câble et de la tour (avec l'échéance d'extinction si elle est allumée), port de la webcam, allumages programmés |
| `ssh hl health` | Santé du serveur et de la tour : services, disques (SMART), sécurité sur 24 h |
| `ssh hl wake` | Allume la tour : `sent`, `already_on`, `ignored_recent` ou `busy` |
| `ssh hl tower-off` | Éteint la tour (`already_off` si elle l'est déjà) |
| `ssh hl tower-reboot` | Redémarre la tour |
| `ssh hl extend` ou `ssh hl extend 3` | Repousse l'extinction automatique (durée par défaut, ou 3 h), dans la limite du plafond |
| `ssh hl extend-min 45` | Repousse l'extinction automatique de 45 minutes (1 à 43200) |
| `ssh hl off-in 30` | Extinction automatique dans 30 minutes (1 à 10080) |
| `ssh hl hold on` / `ssh hl hold off` | « Ne pas éteindre » jusqu'au plafond, ou annuler |
| `ssh hl restart cups` | Redémarre le service `cups` du serveur, s'il est dans `SERVER_RESTARTABLE` |
| `ssh hl tower-restart cups` | Redémarre le service `cups` de la tour, s'il est dans le `TOWER_RESTARTABLE` de la tour |
| `ssh hl log 10` | Les 10 dernières actions du serveur (1 à 200) |
| `ssh hl actions` | Liste des actions |
| `ssh hl version` | Version du script |

Toute autre commande est refusée (code de sortie 2) et inscrite dans le journal.

Exemple de réponse à `status`, tour allumée, avec des valeurs fictives :

```json
{"ok":true,"api":1,"time":"2026-01-01T12:00:00+01:00",
 "server":{"uptime_s":345600,"load":[0.08,0.12,0.10],"cpu_pct":2.3,"mem_used_pct":21.4,
           "temp_c":41.0,"disk_used_pct":12,"battery_pct":64,"on_ac":true,
           "wifi":{"iface":"wlan0","signal_dbm":-58}},
 "link":{"present":true,"carrier":true},
 "tower":{"online":true,"via":"link","detail":{"ok":true,"api":1,"time":"…",
          "uptime_s":5400,"boot_time":"2026-01-01T10:30:00+01:00","cpu_pct":3.1,
          "mem_used_pct":18.2,"cpu_temp_c":44.0,"gpu_temp_c":39.0,"disk_used_pct":35,
          "wifi":null,"session_active":false,"busy":null,
          "auto_off":{"deadline":"2026-01-01T14:30:00+01:00","remaining_s":9000,
                      "hold":false,"cap":"2026-01-01T18:30:00+01:00","delayed":false,
                      "origin":"server"}}},
 "webcam":{"port":8080},
 "wake_schedule":{"specs":["Mon..Fri *-*-* 07:45:00"],"next":"2026-01-02T07:45:00+01:00"}}
```

(sur une seule ligne en réalité ; `ssh hl status | jq` pour l'afficher joliment)

- `server.wifi` : signal Wi-Fi en dBm (décibels-milliwatts : vers -50 excellent, vers -80 à peine utilisable), lu dans `/proc/net/wireless` ; `null` si la machine n'est pas connectée en Wi-Fi.
- `tower.via` : `link` (le câble), `vpn`, ou `null` si la tour est éteinte.
- `tower.detail` : la réponse du script de la tour (champs expliqués dans [`tower/README.md`](../tower/README.md#actions)), ou `null` si elle ne répond pas encore (par exemple en plein démarrage).

Une action relayée renvoie la réponse de la tour dans `tower`. Erreurs possibles : `tower_offline` (tour éteinte ou injoignable), `relay_failed` (la tour n'a pas répondu correctement), `tower_error` (la tour a refusé ; sa réponse est jointe).

## Après un réveil

Quand `wake` envoie le paquet de réveil, `homelab-root` lance aussi une tâche à part (`homelab-wake-follow`, avec le compte `homelab`, 10 minutes au plus). Elle attend que la tour réponde, puis lui signale que ce démarrage vient du serveur : la tour s'éteindra alors après `AUTO_OFF_WAKE_HOURS` (4 h) au lieu de `AUTO_OFF_DEFAULT_HOURS` (8 h, allumage à la main). Voir [`tower/README.md`](../tower/README.md#lextinction-automatique). Cette action n'est jamais accessible depuis le téléphone.

## Santé

`ssh hl health` réunit la santé du serveur et, si elle est allumée, celle de la tour : services suivis (`SERVER_SERVICES`), disques (`SERVER_SMART_DEVICES`, lus par SMART avec `smartctl` et `jq`, installés par `install.sh`), et sécurité sur 24 h (connexions SSH réussies hors compte `homelab`, tentatives refusées, paquets bloqués par ufw). Les disques et les journaux sont lus en root par `homelab-root health`, seule commande de lecture autorisée par `sudo` ; la réponse peut prendre quelques secondes.

## Redémarrer un service

Pour qu'un service puisse être redémarré depuis l'application (par exemple un service qui plante de temps en temps), l'ajouter à `SERVER_RESTARTABLE` dans `/etc/homelab/homelab.conf`, sans « .service » :

```bash
SERVER_SERVICES="ssh tailscaled cups"
SERVER_RESTARTABLE="cups"
```

Puis relancer `install.sh`. Il vérifie chaque nom et ajoute à la règle `sudo` une entrée `homelab-root restart cups` par service : `sudo` refuse tout autre nom, et `homelab-root` revérifie la liste. Règles :

- noms en minuscules, chiffres et tirets (48 caractères au plus), et présents dans `SERVER_SERVICES` (sinon l'application ne les affiche pas) ;
- **jamais** `ssh`, `sshd`, `tailscaled`, `dbus`, `dbus-broker`, `polkit`, `networking`, `iwd`, ni `systemd-…`, même s'ils sont listés : un redémarrage raté couperait l'accès à la machine ;
- au-delà de 45 secondes, la réponse est `pending` : systemd termine le redémarrage, l'état se relit dans la santé.

Pour la tour, c'est `TOWER_RESTARTABLE`, dans la configuration **de la tour** : c'est elle qui décide (voir [`tower/README.md`](../tower/README.md#redémarrer-un-service)).

## Webcam

Brancher la webcam sur le serveur, puis trouver son nom stable (il ne change pas d'un branchement à l'autre) :

```bash
ls -l /dev/v4l/by-id/
```

Chaque caméra y apparaît deux fois : prendre la ligne qui finit par `-video-index0`. Sur un portable, la caméra intégrée y figure aussi (souvent `…Integrated_Webcam…`) : ne pas la confondre avec la webcam branchée. Dans `/etc/homelab/homelab.conf` :

```bash
WEBCAM_DEVICE="/dev/v4l/by-id/usb-…-video-index0"
WEBCAM_PORT="8080"
WEBCAM_RESOLUTION="1280x720"
WEBCAM_FPS=5
```

Puis relancer `install.sh`. Il :

- installe le serveur vidéo `ustreamer` (paquet Debian) et le lance comme service, `homelab-webcam`, avec un compte temporaire sans aucun droit, qui n'a accès qu'aux caméras ;
- le fait écouter sur `127.0.0.1` seulement. En plus, le service ne peut échanger avec aucune autre machine (`IPAddressDeny=any`), même si cette adresse était mal réglée ;
- vérifie que c'est bien ustreamer, et lui seul, qui répond sur ce port : sinon le tunnel mènerait à un autre programme, et l'installation s'arrête ;
- autorise le compte `homelab` à ouvrir **un seul** tunnel, vers `127.0.0.1:WEBCAM_PORT` (`AllowTcpForwarding local` et `PermitOpen` dans le réglage SSH, vérifiés avec `sshd -T`) ;
- donne aux clés « actions » l'option `port-forwarding,permitopen="127.0.0.1:PORT"`, y compris à celles déjà autorisées.

La plupart des webcams compressent elles-mêmes leurs images : ustreamer les transmet telles quelles, sans calcul. Quand personne ne regarde, il ralentit à 1 image par seconde au plus. Débit, à titre d'estimation : en 1280x720 à 5 images par seconde, environ 25 Mo par minute regardée (en 4G, `640x480` divise environ par 3). Caméra débranchée : le service l'attend, et l'application affiche un écran noir marqué « NO LIVE VIDEO ».

Pour la redémarrer depuis l'application si elle se fige : ajouter `homelab-webcam` à `SERVER_SERVICES` et à `SERVER_RESTARTABLE`.

Un autre serveur vidéo reste possible : `WEBCAM_DEVICE` vide et `WEBCAM_PORT` seul. Il doit alors n'écouter que sur `127.0.0.1` (vérifier avec `ss -ltnp`). L'application lit le flux MJPEG à l'adresse `/stream`, celle d'ustreamer. Avec `WEBCAM_PORT` vide, plus aucun tunnel n'est possible.

## Détection de mouvement

Tant que quelque chose bouge devant la webcam, le serveur prend 2 photos par seconde, et note le début et la fin de chaque mouvement dans un journal. L'application affiche la liste des mouvements sous la vidéo en direct, avec leurs photos.

Dans `/etc/homelab/homelab.conf` :

```bash
MOTION_DETECT="yes"
MOTION_THRESHOLD_PCT=1     # part de l'image qui doit changer, en %
MOTION_KEEP_DAYS=7         # photos effacées après ce nombre de jours
```

Puis relancer `install.sh`. Il :

- installe `motion` (paquet Debian) et le lance comme service, `homelab-motion`, avec son propre compte système (`homelab-motion`), sans droits ni connexion possible ;
- lui fait lire le **flux local** de la webcam (`http://127.0.0.1:WEBCAM_PORT/stream`), sans ouvrir la caméra : une caméra ne sert en général qu'un programme à la fois, et l'application doit continuer à la voir. Le service n'a d'ailleurs accès à aucun périphérique (`PrivateDevices=yes`) ;
- désactive le service `motion` du paquet Debian s'il est actif, car lui ouvrirait la caméra directement (le paquet reste installé) ;
- coupe le flux et la page de contrôle propres à motion : rien de nouveau n'écoute sur le réseau, et le service ne peut joindre que `127.0.0.1` ;
- ajoute le compte `homelab` au groupe `homelab-motion`, pour que l'application puisse lire les photos (en lecture seule) ;
- fait effacer les photos après `MOTION_KEEP_DAYS` jours, selon leur date d'écriture (`/etc/tmpfiles.d/homelab-motion.conf`, appliqué une fois par jour par systemd).

Comment ça décide :

- motion compare chaque image (2 par seconde, son minimum) aux précédentes. Il faut que `MOTION_THRESHOLD_PCT` % des pixels changent pendant 3 images d'affilée, soit 1,5 s ;
- si plus de 40 % de l'image change d'un coup (lumière allumée, nuage), c'est ignoré ;
- chaque image où ça bouge est gardée : 2 photos par seconde de mouvement. Un mouvement se termine après 30 s sans rien qui bouge : deux allers-retours à moins de 30 s d'écart forment donc un seul mouvement ;
- 1 % par défaut, d'après une mesure sur une vraie webcam 1280x720 : une personne qui passe devant une porte à environ 3 m change, après le filtre anti-bruit de motion, de 13 000 à 18 000 pixels, soit 1,4 à 1,9 % de l'image. À 2 %, elle passait inaperçue. Pour mesurer avec ta caméra : lancer motion avec `setup_mode on` et `log_level 7`, et lire les lignes `Raw changes` (le deuxième nombre est celui comparé au seuil) ;
- motion compare la **luminosité**, pas les couleurs : un objet de la même luminosité que le fond peut passer inaperçu. Il détecte ce qui bouge, il ne reconnaît pas une personne. Un écran allumé ou un rideau qui bouge peut déclencher des photos : monter `MOTION_THRESHOLD_PCT` dans ce cas.

Où tout se trouve, dans `/var/lib/homelab-motion` :

| Chemin | Contenu |
|---|---|
| `events/AAAAMMJJ-HHMMSS/` | Un dossier par mouvement, nommé par son heure de début |
| `events/…/HHMMSS-NN.jpg` | Les photos : heure de prise à la seconde, puis numéro dans la seconde |
| `events.log` | Le journal : une ligne au début et une à la fin de chaque mouvement, avec le nombre de photos et la durée. Au-delà de 1 Mo, l'ancien devient `events.log.1` |

```bash
sudo cat /var/lib/homelab-motion/events.log
# 2026-12-18 14:30:05  début   20261218-143005
# 2026-12-18 14:31:12  fin     20261218-143005  134 photos, 1 min 07
```

Pour récupérer les photos d'un mouvement sur une autre machine, depuis celle-ci :

```bash
ssh -t UTILISATEUR@SERVEUR 'sudo tar -C /var/lib/homelab-motion/events -cf - AAAAMMJJ-HHMMSS' | tar -xf -
```

Depuis le téléphone, deux actions de la clé « actions », en lecture seule et non journalisées :

| Action | Réponse |
|---|---|
| `motion-events [N]` | Les N derniers mouvements (1 à 200, 50 par défaut) : début, fin (heure de la dernière photo), nombre de photos et leurs noms. Au-delà de 400 photos, une partie seulement est listée, répartie sur toute la durée, la dernière toujours comprise |
| `motion-picture ID PHOTO` | Une photo, en JPEG encodé en base64 (3 Mo au plus). Exemple : `motion-picture 20261218-143005 143007-01` |

Les dossiers sont écrits par motion : chaque nom est vérifié avant usage, et un lien symbolique est refusé, même s'il est posé entre la vérification et la lecture (lecture avec `dd iflag=nofollow`).

Coût, mesuré en test avec motion 4.6 sur un flux 1280x720 : environ 2 % d'un cœur et 75 Mo de mémoire. Le service est de toute façon plafonné à un demi-cœur. Motion regarde le flux en permanence : ustreamer ne ralentit donc plus à 1 image par seconde, mais il transmet les images sans les recalculer. Une photo pèse environ 20 à 150 Ko selon ce qu'elle montre, soit de 2,5 à 18 Mo par minute de mouvement. Un rideau qui bouge toute une journée peut remplir plusieurs Go : c'est le cas où monter `MOTION_THRESHOLD_PCT`.

Au démarrage, le journal du service affiche une fois `Error capturing first image` : motion n'a pas encore reçu d'image, et se connecte une seconde plus tard. Ce n'est pas un problème.

Mise à jour depuis la version 0.9.0 (compte temporaire, photos rangées par jour) : `install.sh` reprend le dossier de photos tel quel. Les anciennes photos ne s'affichent pas dans l'application, et s'effacent à leur date.

## Surveillances

Un serveur qu'on ne peut plus joindre ne sert plus à rien, et personne n'est sur place pour le relancer. Deux surveillances facultatives, dans `/etc/homelab/homelab.conf` :

```
LINK_WATCHDOG="yes"
NET_WATCHDOG_CONNECTION="nom-de-ta-connexion"
```

- `LINK_WATCHDOG="yes"` : toutes les 2 minutes, si le câble vers la tour n'a plus de signal, la carte `LINK_INTERFACE` est relancée (minuteur `homelab-link-watchdog.timer`).
- `NET_WATCHDOG_CONNECTION` : le nom de la connexion du serveur, lu dans `nmcli connection show`. Chaque minute, le serveur vérifie qu'Internet répond (`homelab-net-watchdog.timer`). Après 5 et 15 minutes de coupure, il coupe puis rallume le Wi-Fi et relance cette connexion. Après 30 minutes, il redémarre, une fois par 6 heures au plus.

Puis relancer `sudo ~/homelab-control/server/install.sh`. Une valeur vide retire le minuteur. Le journal : `journalctl -t homelab-watchdog`.

## Sauvegarde

Le serveur ne sauvegarde rien lui-même : c'est la tour qui vient chercher, quand elle est allumée (voir [`tower/README.md`](../tower/README.md#sauvegarde-du-serveur)). Côté serveur, il suffit de dire quoi exporter, dans `/etc/homelab/homelab.conf` :

```
BACKUP_SOURCES="/chemin/vers/tes/donnees /etc/homelab/homelab.conf"
BACKUP_KEY_FROM="192.0.2.2,100.64.0.0/10"
```

Puis relancer `sudo ~/homelab-control/server/install.sh`, et autoriser la clé affichée par l'installation de la tour :

```
sudo ~/homelab-control/server/install.sh add-backup-key "ssh-ed25519 AAAA… homelab-sauvegarde"
```

Cette clé est posée sur ton compte, mais elle ne donne ni session, ni tunnel, ni choix de commande : elle lance `homelab-backup-export`, qui envoie une archive des chemins de `BACKUP_SOURCES`, et rien d'autre. Seuls les fichiers lisibles par ton compte sont exportés.

## Allumage programmé

Dans `/etc/homelab/homelab.conf`, `WAKE_SCHEDULE` contient une ou plusieurs dates au format des minuteurs systemd (`OnCalendar`), séparées par `;` :

```bash
WAKE_SCHEDULE="Mon..Fri *-*-* 07:45:00; Sat *-*-* 10:00:00"
```

Puis relancer `sudo ~/homelab-control/server/install.sh` : il vérifie chaque date (`systemd-analyze calendar`), crée le minuteur `homelab-wake.timer` et affiche les dates retenues. À l'heure dite, le serveur lance `homelab wake` avec le compte `homelab`, exactement comme le téléphone (inscrit `timer` dans le journal). Une valeur vide supprime le minuteur.

- Prochains allumages : `systemctl list-timers homelab-wake.timer`
- Tester une date avant de l'écrire : `systemd-analyze calendar "Mon..Fri *-*-* 07:45:00"`
- Si la tour est déjà allumée, rien ne se passe (`already_on`) ; l'extinction automatique de la tour s'applique ensuite normalement.

## Journal

`/var/log/homelab/actions.log` : une ligne JSON par action qui change quelque chose (réveil, extinction, prolongation…) et par commande refusée, avec l'heure et l'adresse d'origine. Au-delà de 1 Mo, l'ancien journal devient `actions.log.1`. La tour tient son propre journal, au même emplacement.

## En cas de problème

| Symptôme | Cause probable, et solution |
|---|---|
| `wake` répond `sent` mais la tour ne s'allume pas | Réveil par le réseau désactivé dans le BIOS ou dans la carte réseau de la tour ; câble débranché (`link.carrier` à `false`) |
| `relay_failed` alors que la tour est allumée | Clé du serveur pas encore autorisée sur la tour (`tower/install.sh add-key`), `TOWER_KEY_FROM` sans l'adresse du serveur, ou pare-feu de la tour |
| `relay_failed` après une réinstallation de la tour | Son empreinte a changé : `sudo -u homelab rm /var/lib/homelab/.ssh/known_hosts_tower`, puis réessayer |
| Webcam : « NO LIVE VIDEO » dans l'application | Caméra débranchée, ou mauvais `WEBCAM_DEVICE` (`ls -l /dev/v4l/by-id/`) ; `journalctl -u homelab-webcam -n 20` |
| Détection de mouvement : aucune photo | `journalctl -u homelab-motion -n 30` ; la webcam doit marcher (`homelab-webcam` actif) ; seuil trop haut (baisser `MOTION_THRESHOLD_PCT`) |
| Détection de mouvement : trop de photos | Lumière, écran ou rideau dans le champ : monter `MOTION_THRESHOLD_PCT`, ou orienter la caméra autrement |
| Test à la main depuis le serveur | `sudo -u homelab ssh -i /var/lib/homelab/.ssh/id_tower -o HostKeyAlias=homelab-tower -o UserKnownHostsFile=/var/lib/homelab/.ssh/known_hosts_tower homelab@ADRESSE_DE_LA_TOUR status` |

## Désinstaller

```bash
sudo ~/homelab-control/server/install.sh uninstall
```

Retire les scripts, le minuteur d'allumage, le serveur vidéo de la webcam, la détection de mouvement, la règle `sudo` et le réglage SSH. La configuration, le journal, le compte `homelab` et les photos déjà prises sont conservés (les photos jusqu'à leur date d'effacement) : la commande pour effacer le reste est affichée.
