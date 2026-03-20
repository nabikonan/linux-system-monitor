#!/bin/bash
# ==============================================================================
#  SCRIPT DE MAINTENANCE ET MONITORING SYSTÈME
#  Auteur        : Administrateur Système
#  Version       : 1.0
#  Compatibilité : Ubuntu Desktop 24.04 LTS
#  Description   : Ce script effectue deux grandes tâches automatiquement :
#                  1) Vérifier et installer/mettre à jour les logiciels essentiels #OFF
#                  2) Surveiller les performances du système toutes les heures
#                     et envoyer un rapport par e-mail à l'administrateur
# ==============================================================================


# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                          SECTION 1 — CONFIGURATION                           ║
# ║   Modifiez ces variables selon votre environnement avant de lancer le script ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# Adresse e-mail de l'administrateur système qui recevra les rapports
EMAIL_ADMIN="nabikonanjm@gmail.com","guyroland879@gmail.com","mantsouakaarthur10@gmail.com"

# Sujet de l'e-mail de rapport
SUJET_EMAIL="[Rapport Système] $(hostname) — $(date '+%d/%m/%Y %H:%M')"

# Chemin complet du fichier de log de monitoring
FICHIER_LOG="/var/log/monitoring.log"

# Intervalle de monitoring en secondes (3600 = 1 heure)
INTERVALLE_MONITORING=21600

# Seuils d'alerte (en pourcentage) — au-delà, le rapport signale un problème
SEUIL_CPU=80      # Alerte si CPU utilisé > 80%
SEUIL_RAM=85      # Alerte si RAM utilisée > 85%
SEUIL_DISQUE=90   # Alerte si disque utilisé > 90%


# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                      SECTION 2 — FONCTIONS UTILITAIRES                       ║
# ║    Petits outils réutilisés dans tout le script                              ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ------------------------------------------------------------------------------
# afficher_titre : Affiche un titre encadré dans le terminal
# Usage          : afficher_titre "Mon Titre"
# ------------------------------------------------------------------------------
afficher_titre() {
    local titre="$1"
    echo ""
    echo "════════════════════════════════════════════════════════════"
    echo "  $titre"
    echo "════════════════════════════════════════════════════════════"
}

# ------------------------------------------------------------------------------
# afficher_info : Affiche un message d'information avec horodatage
# Usage         : afficher_info "Message"
# ------------------------------------------------------------------------------
afficher_info() {
    echo "[$(date '+%H:%M:%S')] ℹ️  $1"
}

# ------------------------------------------------------------------------------
# afficher_succes : Affiche un message de succès
# Usage           : afficher_succes "Message"
# ------------------------------------------------------------------------------
afficher_succes() {
    echo "[$(date '+%H:%M:%S')] ✅ $1"
}

# ------------------------------------------------------------------------------
# afficher_erreur : Affiche un message d'erreur
# Usage           : afficher_erreur "Message"
# ------------------------------------------------------------------------------
afficher_erreur() {
    echo "[$(date '+%H:%M:%S')] ❌ $1"
}

# ------------------------------------------------------------------------------
# afficher_alerte : Affiche un avertissement
# Usage           : afficher_alerte "Message"
# ------------------------------------------------------------------------------
afficher_alerte() {
    echo "[$(date '+%H:%M:%S')] ⚠️  $1"
}

# ------------------------------------------------------------------------------
# verifier_root : Vérifie que le script est lancé en tant que root (sudo)
#                 Sans les droits root, on ne peut pas installer de logiciels
# ------------------------------------------------------------------------------
verifier_root() {
    if [[ $EUID -ne 0 ]]; then
        afficher_erreur "Ce script doit être exécuté avec les droits administrateur (sudo)."
        afficher_info  "Relancez-le ainsi : sudo bash $0"
        exit 1
    fi
}

# ------------------------------------------------------------------------------
# verifier_dependances : Vérifie que les outils nécessaires au monitoring
#                        sont installés (sysstat pour iostat, etc.)
# ------------------------------------------------------------------------------
verifier_dependances() {
    afficher_info "Vérification des outils de monitoring..."

    # 'sysstat' fournit la commande 'iostat' pour mesurer le disque
    if ! command -v iostat &>/dev/null; then
        afficher_info "Installation de 'sysstat' (outil de monitoring disque)..."
        apt-get install -y sysstat &>/dev/null
    fi

    # 'sSMTP' ouutil alernatif à 'mailutils' permet d'envoyer des e-mails depuis le terminal
    if ! command -v mail &>/dev/null; then
        afficher_info "Installation de 'sSMTP' (outil d'envoi de mail)..."
        apt-get install -y ssmtp &>/dev/null
    fi

    # 'ifstat' mesure la bande passante réseau
    if ! command -v ifstat &>/dev/null; then
        afficher_info "Installation de 'ifstat' (outil de monitoring réseau)..."
        apt-get install -y ifstat &>/dev/null
    fi

    afficher_succes "Tous les outils de monitoring sont disponibles."
}


# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║              SECTION 3 — GESTION DES MISES A JOUR LOGICIELS                  ║
# ║  Vérifie, installe et met à jour les logiciels de la liste                   ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ------------------------------------------------------------------------------
# mettre_a_jour_sources : Met à jour la liste des paquets disponibles (apt update)
#                         Nécessaire avant toute installation ou mise à jour
# ------------------------------------------------------------------------------
mettre_a_jour_sources() {
    afficher_titre "MISE À JOUR DE LA LISTE DES PAQUETS"
    afficher_info "Mise à jour de la liste des paquets apt..."

    if apt-get update -qq; then
        afficher_succes "Liste des paquets mise à jour avec succès."
    else
        afficher_erreur "Échec de la mise à jour des sources. Vérifiez votre connexion Internet."
        exit 1
    fi
}


# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║              SECTION 3 — COLLECTE DES MÉTRIQUES SYSTÈME                      ║
# ║  Mesure CPU, RAM, Disque et Réseau                                           ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ------------------------------------------------------------------------------
# mesurer_cpu : Retourne le pourcentage d'utilisation du CPU
#               Utilise /proc/stat pour calculer l'utilisation sur 1 seconde
# ------------------------------------------------------------------------------
mesurer_cpu() {
    # Lit les valeurs CPU au temps T, attend 1 seconde, relit au temps T+1
    # et calcule le pourcentage de temps passé hors "idle"
    local cpu_ligne_1 cpu_ligne_2
    cpu_ligne_1=$(grep '^cpu ' /proc/stat)
    sleep 1
    cpu_ligne_2=$(grep '^cpu ' /proc/stat)

    # Extrait les valeurs individuelles (user, nice, system, idle, ...)
    read -r _ u1 n1 s1 i1 _ <<< "$cpu_ligne_1"
    read -r _ u2 n2 s2 i2 _ <<< "$cpu_ligne_2"

    local total1=$(( u1 + n1 + s1 + i1 ))
    local total2=$(( u2 + n2 + s2 + i2 ))
    local delta_total=$(( total2 - total1 ))
    local delta_idle=$(( i2 - i1 ))

    # Pourcentage d'utilisation = 100 - % idle
    if [[ $delta_total -gt 0 ]]; then
        echo $(( 100 - (delta_idle * 100 / delta_total) ))
    else
        echo "0"
    fi
}

# ------------------------------------------------------------------------------
# mesurer_ram : Retourne les statistiques RAM (utilisée, disponible, total, %)
# ------------------------------------------------------------------------------
mesurer_ram() {
    # /proc/meminfo contient toutes les infos mémoire en kB
    local mem_total mem_disponible mem_utilisee pourcentage

    mem_total=$(grep '^MemTotal:' /proc/meminfo | awk '{print $2}')
    mem_disponible=$(grep '^MemAvailable:' /proc/meminfo | awk '{print $2}')
    mem_utilisee=$(( mem_total - mem_disponible ))
    pourcentage=$(( mem_utilisee * 100 / mem_total ))

    # Conversion en Mo pour plus de lisibilité (1 kB = 1024 B → /1024 pour Mo)
    local total_mo=$(( mem_total / 1024 ))
    local utilisee_mo=$(( mem_utilisee / 1024 ))
    local disponible_mo=$(( mem_disponible / 1024 ))

    echo "$pourcentage|$utilisee_mo|$disponible_mo|$total_mo"
}

# ------------------------------------------------------------------------------
# mesurer_disque : Retourne l'utilisation du disque principal (partition /)
# ------------------------------------------------------------------------------
mesurer_disque() {
    # df affiche l'utilisation des systèmes de fichiers
    # On cible la partition racine "/"
    local ligne
    ligne=$(df -h / | grep '/')

    local utilise disponible pourcentage total
    total=$(echo "$ligne" | awk '{print $2}')
    utilise=$(echo "$ligne" | awk '{print $3}')
    disponible=$(echo "$ligne" | awk '{print $4}')
    pourcentage=$(echo "$ligne" | awk '{print $5}' | tr -d '%')

    echo "$pourcentage|$utilise|$disponible|$total"
}

# ------------------------------------------------------------------------------
# mesurer_reseau : Retourne la bande passante réseau (Ko/s entrant et sortant)
#                  Utilise /proc/net/dev pour calculer sur 2 secondes
# ------------------------------------------------------------------------------
mesurer_reseau() {
    # Détecte l'interface réseau active (exclut loopback 'lo')
    local interface
    interface=$(ip route get 8.8.8.8 2>/dev/null | grep -oP 'dev \K\S+' | head -1)

    if [[ -z "$interface" ]]; then
        echo "0|0|inconnue"
        return
    fi

    # Lit les octets reçus/envoyés au temps T
    local rx1 tx1 rx2 tx2
    rx1=$(grep "$interface:" /proc/net/dev | awk '{print $2}')
    tx1=$(grep "$interface:" /proc/net/dev | awk '{print $10}')

    sleep 2

    # Relit au temps T+2
    rx2=$(grep "$interface:" /proc/net/dev | awk '{print $2}')
    tx2=$(grep "$interface:" /proc/net/dev | awk '{print $10}')

    # Calcule la vitesse en Ko/s (différence sur 2 secondes ÷ 2 ÷ 1024)
    local vitesse_rx=$(( (rx2 - rx1) / 2 / 1024 ))
    local vitesse_tx=$(( (tx2 - tx1) / 2 / 1024 ))

    echo "$vitesse_rx|$vitesse_tx|$interface"
}


# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║              SECTION 4 — RAPPORT ET LOGGING                                ║
# ║  Génère le rapport, l'envoie par mail et le sauvegarde dans le log         ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ------------------------------------------------------------------------------
# generer_barre_progression : Crée une barre visuelle de type [████░░░░░░] 20%
# Arguments : $1 = pourcentage (0-100)
# ------------------------------------------------------------------------------
generer_barre_progression() {
    local pct="$1"
    local rempli=$(( pct / 5 ))     # Sur 20 caractères max
    local vide=$(( 20 - rempli ))
    local barre=""

    for ((i=0; i<rempli; i++)); do barre+="█"; done
    for ((i=0; i<vide; i++));   do barre+="░"; done

    echo "[$barre] ${pct}%"
}

# ------------------------------------------------------------------------------
# determiner_statut : Retourne un indicateur visuel selon le seuil
# Arguments : $1 = valeur actuelle, $2 = seuil d'alerte
# ------------------------------------------------------------------------------
determiner_statut() {
    local valeur="$1"
    local seuil="$2"
    if [[ $valeur -ge $seuil ]]; then
        echo "🔴 CRITIQUE"
    elif [[ $valeur -ge $(( seuil - 15 )) ]]; then
        echo "🟡 ATTENTION"
    else
        echo "🟢 NORMAL"
    fi
}

# ------------------------------------------------------------------------------
# effectuer_monitoring : Collecte toutes les métriques et génère le rapport
# ------------------------------------------------------------------------------
effectuer_monitoring() {
    local horodatage
    horodatage=$(date '+%Y-%m-%d %H:%M:%S')

    afficher_titre "COLLECTE DES MÉTRIQUES SYSTÈME — $horodatage"
    afficher_info "Mesure en cours (environ 5 secondes)..."

    # ── Collecte ──────────────────────────────────────────────────────────────
    local cpu_pct
    cpu_pct=$(mesurer_cpu)

    local ram_data ram_pct ram_utilisee ram_disponible ram_total
    ram_data=$(mesurer_ram)
    IFS='|' read -r ram_pct ram_utilisee ram_disponible ram_total <<< "$ram_data"

    local disque_data disque_pct disque_utilise disque_disponible disque_total
    disque_data=$(mesurer_disque)
    IFS='|' read -r disque_pct disque_utilise disque_disponible disque_total <<< "$disque_data"

    local reseau_data reseau_rx reseau_tx reseau_interface
    reseau_data=$(mesurer_reseau)
    IFS='|' read -r reseau_rx reseau_tx reseau_interface <<< "$reseau_data"

    # ── Statuts ───────────────────────────────────────────────────────────────
    local statut_cpu statut_ram statut_disque
    statut_cpu=$(determiner_statut "$cpu_pct" "$SEUIL_CPU")
    statut_ram=$(determiner_statut "$ram_pct" "$SEUIL_RAM")
    statut_disque=$(determiner_statut "$disque_pct" "$SEUIL_DISQUE")

    # ── Barres de progression ─────────────────────────────────────────────────
    local barre_cpu barre_ram barre_disque
    barre_cpu=$(generer_barre_progression "$cpu_pct")
    barre_ram=$(generer_barre_progression "$ram_pct")
    barre_disque=$(generer_barre_progression "$disque_pct")

    # ── Construction du rapport texte ─────────────────────────────────────────
    local rapport
    rapport=$(cat <<RAPPORT
╔══════════════════════════════════════════════════════════════════╗
║           RAPPORT DE MONITORING SYSTÈME                          ║
║  Hôte    : $(hostname)
║  Date    : $horodatage
╚══════════════════════════════════════════════════════════════════╝

┌─────────────────────────────────────────────────────────────────┐
│  🖥️  PROCESSEUR (CPU)                                           
├─────────────────────────────────────────────────────────────────┤
│  Utilisation   : $barre_cpu
│  Statut        : $statut_cpu
│  Seuil alerte  : ${SEUIL_CPU}%
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────┐
│  🧠  MÉMOIRE RAM                                                
├─────────────────────────────────────────────────────────────────┤
│  Utilisation   : $barre_ram
│  Utilisée      : ${ram_utilisee} Mo  /  ${ram_total} Mo
│  Disponible    : ${ram_disponible} Mo
│  Statut        : $statut_ram
│  Seuil alerte  : ${SEUIL_RAM}%
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────┐
│  💾  DISQUE DUR (partition /)                                   
├─────────────────────────────────────────────────────────────────┤
│  Utilisation   : $barre_disque
│  Utilisé       : $disque_utilise  /  $disque_total
│  Disponible    : $disque_disponible
│  Statut        : $statut_disque
│  Seuil alerte  : ${SEUIL_DISQUE}%
└─────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────┐
│  🌐  RÉSEAU (interface : $reseau_interface)
├─────────────────────────────────────────────────────────────────┤
│  Réception     : ${reseau_rx} Ko/s  (↓ Download)
│  Émission      : ${reseau_tx} Ko/s  (↑ Upload)
└─────────────────────────────────────────────────────────────────┘

──────────────────────────────────────────────────────────────────
  Rapport généré automatiquement par le script system_monitor.sh
──────────────────────────────────────────────────────────────────
RAPPORT
)

    # ── Affichage dans le terminal ────────────────────────────────────────────
    echo "$rapport"

    # ── Envoi par e-mail ──────────────────────────────────────────────────────
    local statut_mail="SUCCÈS"
    if echo "$rapport" | mail -s "$SUJET_EMAIL" "$EMAIL_ADMIN" 2>/dev/null; then
        afficher_succes "Rapport envoyé par e-mail à $EMAIL_ADMIN"
    else
        afficher_erreur "Échec de l'envoi du rapport par e-mail."
        statut_mail="ÉCHEC"
    fi

    # ── Écriture dans le fichier de log ───────────────────────────────────────
    ecrire_log "$horodatage" "$cpu_pct" \
               "$ram_pct" "$ram_utilisee" "$ram_total" \
               "$disque_pct" "$disque_utilise" "$disque_total" \
               "$reseau_rx" "$reseau_tx" "$reseau_interface" \
               "$statut_mail"
}

# ------------------------------------------------------------------------------
# ecrire_log : Ajoute une ligne de monitoring dans le fichier de log
# ------------------------------------------------------------------------------
ecrire_log() {
    local date="$1" cpu="$2"
    local ram_pct="$3" ram_use="$4" ram_tot="$5"
    local disk_pct="$6" disk_use="$7" disk_tot="$8"
    local net_rx="$9" net_tx="${10}" net_iface="${11}"
    local mail_statut="${12}"

    # Format de la ligne de log (lisible et analysable)
    local ligne_log
    ligne_log=$(printf \
        "[%s] CPU:%3s%% | RAM:%3s%% (%s/%s Mo) | DISQUE:%3s%% (%s/%s) | RÉSEAU: ↓%s Ko/s ↑%s Ko/s (%s) | MAIL:%s" \
        "$date" "$cpu" \
        "$ram_pct" "$ram_use" "$ram_tot" \
        "$disk_pct" "$disk_use" "$disk_tot" \
        "$net_rx" "$net_tx" "$net_iface" \
        "$mail_statut"
    )

    # Crée le fichier s'il n'existe pas, puis ajoute la ligne
    echo "$ligne_log" >> "$FICHIER_LOG"
    afficher_succes "Entrée ajoutée dans $FICHIER_LOG"

    # Affiche les 5 dernières entrées pour info
    echo ""
    afficher_info "Dernières entrées du journal de monitoring :"
    echo "──────────────────────────────────────────────────────────────────"
    tail -5 "$FICHIER_LOG"
    echo "──────────────────────────────────────────────────────────────────"
}


# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                    SECTION 5 — BOUCLE PRINCIPALE                           ║
# ║  Point d'entrée du script — orchestre toutes les actions                   ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

main() {
    clear
    echo ""
    echo "  ███╗   ███╗ █████╗ ██╗███╗   ██╗████████╗███████╗███╗   ██╗ █████╗ ███╗   ██╗ ██████╗███████╗"
    echo "  ████╗ ████║██╔══██╗██║████╗  ██║╚══██╔══╝██╔════╝████╗  ██║██╔══██╗████╗  ██║██╔════╝██╔════╝"
    echo "  ██╔████╔██║███████║██║██╔██╗ ██║   ██║   █████╗  ██╔██╗ ██║███████║██╔██╗ ██║██║     █████╗  "
    echo "  ██║╚██╔╝██║██╔══██║██║██║╚██╗██║   ██║   ██╔══╝  ██║╚██╗██║██╔══██║██║╚██╗██║██║     ██╔══╝  "
    echo "  ██║ ╚═╝ ██║██║  ██║██║██║ ╚████║   ██║   ███████╗██║ ╚████║██║  ██║██║ ╚████║╚██████╗███████╗"
    echo "  ╚═╝     ╚═╝╚═╝  ╚═╝╚═╝╚═╝  ╚═══╝   ╚═╝   ╚══════╝╚═╝  ╚═══╝╚═╝  ╚═╝╚═╝  ╚═══╝ ╚═════╝╚══════╝"
    echo ""
    echo "       Script de Maintenance et Monitoring Système — Ubuntu 24.04"
    echo "       Démarré le : $(date '+%A %d %B %Y à %H:%M:%S')"
    echo ""

    # ── Étape 0 : Vérifications préalables ────────────────────────────────────
    verifier_root
    verifier_dependances

    # ── Étape 1 & 2 : Gestion des logiciels (au démarrage uniquement) ─────────
    mettre_a_jour_sources

    # ── Étape 3 & 4 : Boucle de monitoring toutes les heures ──────────────────
    afficher_titre "DÉMARRAGE DE LA BOUCLE DE MONITORING (toutes les ${INTERVALLE_MONITORING}s)"
    afficher_info "Le script va surveiller le système en continu."
    afficher_info "Appuyez sur Ctrl+C pour arrêter."

    # Première mesure immédiate au démarrage
    effectuer_monitoring

    # Ensuite, on répète toutes les INTERVALLE_MONITORING secondes
    while true; do
        afficher_info "Prochaine mesure dans ${INTERVALLE_MONITORING} secondes..."
        sleep "$INTERVALLE_MONITORING"
        effectuer_monitoring
    done
}

# ── Lancement du script ────────────────────────────────────────────────────────
main
