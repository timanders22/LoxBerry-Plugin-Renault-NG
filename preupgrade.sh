#!/bin/bash
# Wird VOR einem Plugin-Update ausgefuehrt (als Benutzer loxberry).
#
# ===================================================================
# WAS DER INSTALLER BEIM UPDATE ABRAEUMT - gemessen, nicht vermutet
# ===================================================================
#
# Gemessen an sbin/plugininstall.pl, Zweig master (2054 Zeilen, 65 120
# Byte, geholt am 04.09.2026): die Unterroutine purge_installation hat ZWEI
# Aufrufstellen - eine bei der Deinstallation und eine im Upgrade-Zweig,
# unmittelbar NACH diesem Skript. Ihr Loeschblock steht unter
# "if ($pfolder)" OHNE Pruefung auf die Betriebsart und entfernt:
#
#     config/plugins/<ordner>/          <- weg, auch beim Update
#     data/plugins/<ordner>/            <- weg, auch beim Update
#     bin/plugins/<ordner>/
#     templates/plugins/<ordner>/
#     webfrontend/htmlauth/plugins/<ordner>/
#     webfrontend/html/plugins/<ordner>/
#
# Nur log/plugins/<ordner>/ haengt an der Betriebsart und bleibt beim
# Update stehen.
#
# Bis 2.1.5 stand hier das Gegenteil: "Seit 1.6.0 liegen die Daten dort, wo
# LoxBerry sie ohnehin stehen laesst … Damit braucht es weder Sicherung noch
# Wiederherstellung." Fuer log/ stimmt das, fuer config/ fing es die
# Zweitschrift ab - fuer data/ fing es nichts. Die Ladehistorie
# (database*.csv) war nach jedem Auto-Update fort, ohne Meldung, waehrend
# die Oberflaeche im Reiter Ladehistorie versprach, die Datei ueberlebe
# Updates und Neuinstallationen.
#
# Deshalb retten Konfiguration UND Aufzeichnung jetzt auf dieselbe Weise:
# NEBEN den Ordner, der geloescht wird. postupgrade.sh holt beides zurueck.
#
# Rueckgabewert: 0 in Ordnung, 1 Warnung (die Installation laeuft weiter), 2 Abbruch VOR
# purge_installation (Marke nicht anlegbar, Konfiguration ohne heile Zweitschrift oder - seit
# 2.1.22 - Ladehistorie nicht zu retten).
# Auf jedes Kopieren folgt die Pruefung, ob es geklappt hat - ein <OK> fuer
# etwas, das nicht geschehen ist, ist schlechter als gar keine Meldung.

# [upgrade_daten] Argumente des Installers festhalten - unten sichert der gemeinsame Baustein
# [upgrade_daten] upgrade_daten.sh (neben diesem Skript) den ganzen Datenordner.
UPGD_ORDNER="$3"; UPGD_WURZEL="$5"
[ -f "$(dirname "$0")/upgrade_daten.sh" ] || { echo "<FAIL> Der Baustein upgrade_daten.sh fehlt neben $(basename "$0") - das Paket ist unvollstaendig, nichts angefasst."; exit 2; }
# [upgrade_daten] Einstellungen und Dienstmerker festhalten; nach einem abgebrochenen Update zuerst dessen Stand herstellen.
. "$(dirname "$0")/upgrade_daten.sh" && upgrade_daten_anfang "$UPGD_ORDNER" "$UPGD_WURZEL" "$(dirname "$0")"

# 2.1.35: die Anmeldung (Gigya-Token, Kamereon-Konto) traegt diese Linie bewusst nicht ueber das Update - sie wird
# neu geholt (wie bisher, Abschnitt 2 unten). Angabe fuer den Baustein 1.1.0 (UPGD_OHNE).
# Dazu befehle/: die Befehlsbruecke legt den Ordner samt Optionsdatei beim Start neu an (Regeln/06,
# Entscheidung des Hausherrn 15.11.2026).
UPGD_OHNE="anmeldung befehle"

KONF="REPLACELBPCONFIGDIR"
DATEN="REPLACELBPDATADIR"
PROT="REPLACELBPLOGDIR"
ALT="REPLACELBPHTMLAUTHDIR"

rc=0

# Die Pfade oben setzt der LoxBerry-Installer ein. Ruft jemand dieses
# Skript aus einem ausgepackten Archiv heraus auf, stehen dort keine Pfade ab
# der Wurzel, und bis 2.1.10 legte es dann Ordner mit dem Namen des
# Platzhalters im aktuellen Verzeichnis an. Ohne brauchbare Pfade: warnen,
# nichts tun.
for rn_pfad in "$KONF" "$DATEN" "$PROT" "$ALT"; do
    case "$rn_pfad" in
        /?*) ;;
        *) echo "<WARNING> preupgrade.sh wurde nicht vom LoxBerry-Installer aufgerufen (Pfad ohne Wurzel: $rn_pfad) - es wird nichts gesichert."
           exit 2 ;;
    esac
done

# ===================================================================
# 0. DIE UPGRADE-MARKE (Entscheidung 1 des Hausherrn, 29.09.2026; Befund I1)
# ===================================================================
# data/plugins/<ordner>.upgrade_laeuft sagt postinstall.sh und postupgrade.sh,
# dass dies eine AKTUALISIERUNG ist: nur dann wird aus Zweitschrift und
# Rettungsordner zurueckgespielt; ohne Marke legt postinstall.sh beides als
# <name>.alt beiseite (Neuinstallation). Entschieden wird allein am
# Vorhandensein, nicht am Alter. Sie liegt NEBEN dem Datenordner -
# purge_installation loescht nur den Ordner selbst -, und postupgrade.sh
# entfernt sie an seinem Ende (trap). Bis 2.1.12 gab es sie nicht: eine
# Neuinstallation spielte eine liegengebliebene Zweitschrift samt Kennwort und
# altem Token ein (in WSL gemessen, Faelle N2 und N3), und postupgrade.sh
# entschied am Alter des Rettungsordners (Fall U5).
#
# Lag die Marke schon VOR diesem Lauf, ist ein frueherer Versuch DIESES
# Updates nach preupgrade.sh abgebrochen (Abschnitt 2). Laesst sie sich nicht
# anlegen, bricht das Update hier ab, vor dem Sichern und vor
# purge_installation: ohne Marke hielte postinstall.sh es fuer eine
# Neuinstallation und legte die Einstellungen beiseite.
MARKE="${DATEN}.upgrade_laeuft"
RN_MARKE_VORHER=0
[ -f "$MARKE" ] && RN_MARKE_VORHER=1
if { date +%s > "$MARKE"; } 2>/dev/null && [ -s "$MARKE" ]; then
    echo "<OK> Marke fuer die laufende Aktualisierung angelegt ($MARKE)."
else
    echo "<FAIL> Die Marke $MARKE liess sich nicht anlegen. Ohne sie hielte postinstall.sh"
    echo "<FAIL> dieses Update fuer eine Neuinstallation und legte die Einstellungen beiseite."
    echo "<FAIL> Die Aktualisierung wird abgebrochen; die bisherige Fassung bleibt installiert."
    exit 2
fi

# ===================================================================
# 0a. AUF EINEN LAUFENDEN ABRUF WARTEN (2.1.37, Frage 48a, Entscheidung des Hausherrn 18.11.2026)
# ===================================================================
# Die Abrufsperre log/plugins/<ordner>/abruf.lock teilen cron.03min, cron.10min, der Endpunkt
# (aktion=abruf) und der vom Minutentakt angestossene Abruf (flock -n -o). Gemessen in WSL
# (util-linux 2.39.3): die Datei entsteht beim ersten Lauf (exec 9>, 0 Byte) und bleibt danach
# liegen - "ein Abruf laeuft" heisst "die Sperre ist gehalten", nicht "die Datei ist da". Ein
# Abruf, der beim Start dieses Skripts schon laeuft, schriebe sonst waehrend des Sicherens weiter
# in den Datenordner. Deshalb: bis zu RN_SPERRE_WARTEN Sekunden auf die Sperre warten, dann
# weiter und melden. Geoeffnet wird lesend (<): eine fehlende Sperrdatei wird nicht angelegt.
# Die Sperre bleibt bis zum Ende dieses Skripts gehalten (Deskriptor 7): ein Takt der BISHERIGEN
# Fassung (der die Marke noch nicht kennt) und ein Endpunkt-Abruf enden in dieser Zeit an ihrer
# Sperre (flock -n), statt waehrend des Sicherens zu schreiben. Kinder, die laenger leben
# koennten, bekommen den Deskriptor nicht (7<&- unten bei der Befehlsbruecke).
RN_SPERRE="${PROT}/abruf.lock"
RN_SPERRE_WARTEN=60
if [ ! -f "$RN_SPERRE" ]; then
    echo "<INFO> Abrufsperre $RN_SPERRE nicht vorhanden - es lief noch kein Abruf, es wird nicht gewartet."
elif ! command -v flock >/dev/null 2>&1; then
    echo "<WARNING> Das Programm flock fehlt - ob gerade ein Abruf laeuft, liess sich nicht pruefen; es wird nicht gewartet."
    rc=1
elif ! { exec 7<"$RN_SPERRE"; } 2>/dev/null; then
    echo "<WARNING> Die Abrufsperre $RN_SPERRE liess sich nicht oeffnen - ob gerade ein Abruf laeuft, liess sich nicht pruefen; es wird nicht gewartet."
    rc=1
elif flock -n 7; then
    echo "<INFO> Kein Abruf laeuft (Abrufsperre frei) - es wird sofort gesichert."
else
    rn_warte_ab=$(date +%s 2>/dev/null)
    echo "<INFO> Ein Abruf laeuft gerade (Abrufsperre $RN_SPERRE belegt) - es wird bis zu $RN_SPERRE_WARTEN s auf sein Ende gewartet."
    if flock -w "$RN_SPERRE_WARTEN" 7; then
        echo "<OK> Der laufende Abruf ist beendet (nach $(( $(date +%s 2>/dev/null) - rn_warte_ab )) s gewartet) - es wird gesichert."
    else
        echo "<WARNING> Der laufende Abruf war nach $RN_SPERRE_WARTEN s nicht beendet. Die Aktualisierung geht trotzdem weiter;"
        echo "<WARNING> was er nach dem Sichern noch in den Datenordner schreibt, ist im Stand nach dem Update nicht enthalten."
        rc=1
    fi
fi

# ===================================================================
# 0a2. AUF EINEN LAUFENDEN MINUTENTAKT WARTEN (2.1.38, Frage 63, Entscheidung des Hausherrn 18.11.2026)
# ===================================================================
# Die Taktsperre log/plugins/<ordner>/takt.lock haelt cron.01min fuer die Dauer eines Laufs (exec 8>,
# flock -n 8). Am Geraet gemessen (18.11.2026): der Minutentakt schreibt bei jedem Lauf zaehler und
# beruehrt befehle/; zaehler war eine der vier Dateien, die beim Update auf 2.1.36 verloren gingen. Die
# Marke (Abschnitt 0) haelt nur Takte an, die nach ihr beginnen; ein Takt, der beim Start dieses
# Skripts schon laeuft, schriebe sonst nach dem Sichern weiter. Bauart wie Abschnitt 0a: bis zu
# RN_TAKT_WARTEN Sekunden auf die Sperre warten, dann weiter und melden. Geoeffnet wird lesend (<):
# eine fehlende Sperrdatei wird nicht angelegt. Die Sperre bleibt bis zum Ende dieses Skripts gehalten
# (Deskriptor 6): ein Takt der BISHERIGEN Fassung endet in dieser Zeit an seiner Sperre (flock -n 8),
# statt waehrend des Sicherens zu schreiben. Kinder, die laenger leben koennten, bekommen den
# Deskriptor nicht (6<&- unten bei der Befehlsbruecke).
RN_TAKT="${PROT}/takt.lock"
RN_TAKT_WARTEN=60
if [ ! -f "$RN_TAKT" ]; then
    echo "<INFO> Taktsperre $RN_TAKT nicht vorhanden - es lief noch kein Minutentakt, es wird nicht gewartet."
elif ! command -v flock >/dev/null 2>&1; then
    echo "<WARNING> Das Programm flock fehlt - ob gerade ein Minutentakt laeuft, liess sich nicht pruefen; es wird nicht gewartet."
    rc=1
elif ! { exec 6<"$RN_TAKT"; } 2>/dev/null; then
    echo "<WARNING> Die Taktsperre $RN_TAKT liess sich nicht oeffnen - ob gerade ein Minutentakt laeuft, liess sich nicht pruefen; es wird nicht gewartet."
    rc=1
elif flock -n 6; then
    echo "<INFO> Kein Minutentakt laeuft (Taktsperre frei) - es wird sofort gesichert."
else
    rn_warte_ab=$(date +%s 2>/dev/null)
    echo "<INFO> Ein Minutentakt laeuft gerade (Taktsperre $RN_TAKT belegt) - es wird bis zu $RN_TAKT_WARTEN s auf sein Ende gewartet."
    if flock -w "$RN_TAKT_WARTEN" 6; then
        echo "<OK> Der laufende Minutentakt ist beendet (nach $(( $(date +%s 2>/dev/null) - rn_warte_ab )) s gewartet) - es wird gesichert."
    else
        echo "<WARNING> Der laufende Minutentakt war nach $RN_TAKT_WARTEN s nicht beendet. Die Aktualisierung geht trotzdem weiter;"
        echo "<WARNING> was er nach dem Sichern noch in den Datenordner schreibt, ist im Stand nach dem Update nicht enthalten."
        rc=1
    fi
fi

# Hat eine Konfigurationsdatei INHALT? Rueckgabe 0 ja, 1 nein, 2 nicht pruefbar.
# $1 ist die Datei, $2 (wahlweise) die Zweitschrift, gegen die "ohne Token"
# gemessen wird.
#
# Das Urteil faellt die BIBLIOTHEK (rn_konfig_datei_urteil() in rn_lib.php) -
# dieselbe Frage, die rn_config_read() stellt (Befund I4). Bis 2.1.12 stand
# hier eine eigene Pruefung, die ein schliessendes ?> verlangte: eine von der
# Bibliothek als heil gelesene Konfiguration ohne ?> galt als leer, und die
# aeltere Zweitschrift kam zurueck (in WSL gemessen, Fall U3). Dieses Skript
# laeuft aus dem Auspackordner des NEUEN Archivs; die Bibliothek daneben ist
# die, die nach dem Update gilt. Fehlt sie, heisst das "nicht pruefbar".
RN_LIB_NEU="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/webfrontend/htmlauth/rn_lib.php"
RN_INHALT_PHP=$(cat <<'PHPEOF'
require $argv[1];
exit(rn_konfig_datei_urteil($argv[2], isset($argv[3]) ? $argv[3] : '') === '' ? 0 : 1);
PHPEOF
)
rn_hat_inhalt() {
    [ -f "$1" ] || return 1
    [ -f "$RN_LIB_NEU" ] || return 2
    php -r "$RN_INHALT_PHP" "$RN_LIB_NEU" "$1" "${2:-}" 2>/dev/null
    case "$?" in
        0) return 0 ;;
        1) return 1 ;;
        *) return 2 ;;
    esac
}

# Die beiden Rettungsorte liegen NEBEN dem jeweiligen Ordner. Der Installer
# loescht "<ordner>/" mit Schraegstrich; ein Nachbar gleichen Stammes bleibt
# davon unberuehrt.
SICH="${KONF}.backup.config.php"
RETTUNG="${DATEN}.rettung"

# V4 (Gruppe 40, T1-3/F2): eine Datei UNTEILBAR sichern - Wortlaut in preupgrade.sh
# und postupgrade.sh gleich. Bis 2.1.19 stand hier "cp -f": cp kuerzt das Ziel zuerst,
# und bei voller Karte (in WSL gemessen mit ulimit -f 2) blieb eine Zweitschrift von
# 2048 statt 4075 Byte - die heile war fort. Jetzt: gleiche Datei -> nichts tun;
# sonst Nebendatei mit umask 077 (Rechte 600 schon vor dem mv, kein 0644-Fenster),
# Vergleich, dann mv. rm -f trifft nur die eigene Nebendatei, nie Bestand.
rn_sicher_kopieren() {
    [ -f "$2" ] && cmp -s "$1" "$2" && return 0          # gleich: nichts kopieren
    ( umask 077 && cp -p "$1" "$2.tmp.$$" ) 2>/dev/null \
      && chmod 600 "$2.tmp.$$" 2>/dev/null \
      && cmp -s "$1" "$2.tmp.$$" \
      && mv -f "$2.tmp.$$" "$2" && return 0
    rm -f "$2.tmp.$$" 2>/dev/null
    return 1
}

# Scheitert die Sicherung, entscheidet die vorhandene Zweitschrift: hat sie Inhalt,
# wird sie nach dem Update zurueckgespielt (<ERROR>, rc 1); hat sie keinen, bricht
# das Update hier ab (exit 2, VOR purge_installation - master :888-891), damit die
# Einstellungen nicht verloren gehen.
rn_sicherung_gescheitert() {
    if rn_hat_inhalt "$SICH"; then
        echo "<ERROR> Konfiguration konnte nicht nach $SICH gesichert werden - die vorhandene"
        echo "<ERROR> Zweitschrift ist heil und wird nach dem Update zurueckgespielt."
        rc=1
        return 0
    fi
    echo "<FAIL> Die Konfiguration liess sich nicht sichern, und es gibt keine heile Zweitschrift - das Update wird abgebrochen, damit die Einstellungen nicht verloren gehen. Platz auf der Karte pruefen."
    [ "$RN_MARKE_VORHER" = 1 ] || rm -f "$MARKE" 2>/dev/null
    exit 2
}

# ===================================================================
# 0b. BEFEHLSBRUECKE ANHALTEN (Gruppe 40, 2.2)
# ===================================================================
# Vor dem Austausch der Dateien; die Marke liegt schon - der Waechter im
# Minutentakt startet sie bis zum Ende des Updates nicht neu. Bis 2.1.19 gab es
# keine Bruecke (dann fehlt die Datei).
BBSH="REPLACELBPBINDIR/befehlsbruecke.sh"
case "$BBSH" in
    /?*) if [ -f "$BBSH" ]; then
             echo "<INFO> Befehlsbruecke: $(timeout 40 bash "$BBSH" stop 6<&- 7<&- 2>&1 | head -n 1)"
         else
             echo "<INFO> Befehlsbruecke: noch nicht installiert - nichts anzuhalten."
         fi ;;
esac

mkdir -p "$KONF" 2>/dev/null

# ===================================================================
# 1. KONFIGURATION
# ===================================================================
if [ -f "$KONF/config.php" ]; then
    # Fall A: schon umgezogen (1.6.0 und neuer).
    #
    # Gesichert wird nur eine Konfiguration MIT Inhalt. Bis 2.1.10 wurde
    # config.php bedingungslos ueber die Zweitschrift kopiert - eine
    # abgeschnittene Datei ersetzte damit die heile Zweitschrift, und der
    # einzige Rueckweg war fort (in WSL gemessen, Pruefung-Renault-NG-2.1.11,
    # Fall K5).
    rn_hat_inhalt "$KONF/config.php" "$SICH"
    rn_k=$?
    if [ "$rn_k" = 1 ]; then
        # Nie ersatzlos verwerfen (Befund I4): die Datei kommt als
        # <ordner>.config.php.kaputt.<zeit> NEBEN den Ordner - purge_installation
        # loescht den Ordner gleich. Bis 2.1.12 ging eine teilweise lesbare
        # Konfiguration beim Update spurlos verloren (in WSL gemessen, Fall U6).
        # Angelegt mit umask 077, also nie lesbar fuer andere; uninstall raeumt
        # sie mit ab.
        if rn_hat_inhalt "$SICH"; then
            echo "<WARNING> Die Konfiguration $KONF/config.php ist unbrauchbar (leer, abgeschnitten"
            echo "<WARNING> oder ohne Token, waehrend die Zweitschrift eines traegt). Die vorhandene"
            echo "<WARNING> Zweitschrift $SICH bleibt unberuehrt und wird nach dem Update zurueckgespielt."
        else
            echo "<WARNING> Weder die Konfiguration noch die Zweitschrift hat Inhalt - nach dem"
            echo "<WARNING> Update bitte die Einstellungen neu eintragen."
        fi
        RN_KAPUTT="${KONF}.config.php.kaputt.$(date +%Y%m%d%H%M%S 2>/dev/null)"
        if ( umask 077 && cp "$KONF/config.php" "$RN_KAPUTT" ) 2>/dev/null; then
            echo "<WARNING> Die unbrauchbare Konfiguration liegt als $RN_KAPUTT daneben."
        else
            echo "<WARNING> Die unbrauchbare Konfiguration liess sich nicht beiseitelegen und geht"
            echo "<WARNING> mit dem Update verloren."
        fi
        rc=1
    else
        [ "$rn_k" = 2 ] && echo "<INFO> Der Inhalt der Konfiguration liess sich nicht pruefen (php) - sie wird gesichert wie vorgefunden."
        if rn_sicher_kopieren "$KONF/config.php" "$SICH"; then
            echo "<OK> Konfiguration gesichert nach $SICH."
        else
            rn_sicherung_gescheitert
        fi
    fi
elif [ -f "$ALT/config.php" ]; then
    # Fall B: Update von 1.4 oder aelter - die Datei liegt noch beim
    # Programm. Gerettet wird sie ueber $SICH; die Kopie in den Konfigordner
    # ist nur fuer den Fall, dass postupgrade.sh nicht laeuft - der Ordner
    # selbst wird gleich ebenfalls geloescht.
    cp -f "$ALT/config.php" "$KONF/config.php" 2>/dev/null
    chmod 600 "$KONF/config.php" 2>/dev/null
    if rn_sicher_kopieren "$ALT/config.php" "$SICH"; then
        echo "<OK> Konfiguration aus dem Programmordner gesichert nach $SICH."
    else
        rn_sicherung_gescheitert
    fi
elif [ -f "$KONF/config.php.backup" ]; then
    # Fall C: nur die alte Zweitschrift ist noch da (Update von 2.0.x).
    if rn_sicher_kopieren "$KONF/config.php.backup" "$SICH"; then
        echo "<OK> Alte Zweitschrift aus dem Konfigordner herausgeholt."
    else
        rn_sicherung_gescheitert
    fi
else
    # Dieses Skript laeuft nur bei einem Update - "Erstinstallation" war hier
    # nie die richtige Erklaerung (Befund I3).
    echo "<INFO> Keine Konfiguration vorhanden - das Plugin wurde noch nicht eingerichtet."
fi

# ===================================================================
# 2. AUFZEICHNUNG (database*.csv) UND MERKER (session*)
# ===================================================================
# Die Ladehistorie waechst ueber Monate und laesst sich nicht neu beschaffen.
# Seit 2.1.20 (V2, T1-1) gehen auch die Zwischenspeicher session, session2..4
# mit: sie tragen die Merker "Meldung bei Akkustand gesendet" und "laedt" -
# bis 2.1.19 waren sie nach jedem Update fort, und eine laufende Ladung meldete
# sich danach noch einmal. Die Anmeldung (Datei anmeldung) wird NICHT gerettet:
# sie wird neu geholt (Pruefbericht "Nicht tun").
#
# Der Rettungsordner wird NEBEN seinem Platz gebaut (<rettung>.neu), jede
# Datei byteweise verglichen, und erst dann an seine Stelle gesetzt (Regeln/06,
# "Eine Sicherung wird neben ihrem Platz gebaut"). Bis 2.1.10 blieb er nach
# jedem Update liegen und wurde bei jedem spaeteren wieder eingespielt, auch
# eine Datei aus einem Update vor Monaten (in WSL gemessen,
# Pruefung-Renault-NG-2.1.11, Faelle L2 und L6).
#
# Seit 2.1.13 (Entscheidung 1, Befund I2) gibt es keine Datei "zeitpunkt" und
# keinen Altersvergleich mehr: postupgrade.sh spielt zurueck, wenn die Marke
# vorhanden ist. Damit dabei nie ein Bestand aus einem FRUEHEREN Vorgang
# eingespielt wird, raeumt dieses Skript einen vorhandenen Rettungsordner
# vorher weg - immer, nicht nur wenn ein neuer entsteht. Bis 2.1.12 blieb er
# ohne neue Ladehistorie liegen, und jedes weitere Update endete mit
# <WARNING> und Rueckgabewert 1 (in WSL gemessen, Fall U5). Einzige Ausnahme:
# lag die Marke schon vor diesem Lauf und gibt es nichts Neues zu retten, ist
# ein Versuch DIESES Updates nach dem Loeschen des Datenordners abgebrochen,
# und der Rettungsordner ist die einzige Abschrift der Ladehistorie.
#
# Dazu die Sitzung und die Ladehistorie einer Fassung 1.4 oder aelter: sie
# lagen im Programmordner, den der Installer gleich ebenfalls loescht. Sie
# gehoeren in den Rettungsordner, NICHT nach data/ (das wird mit
# abgeraeumt); bis 2.1.5 gingen sie genau dorthin.
#
# 2.1.22 (Fremdpruefung 1B/2A): mit gehen auch die Liste der Ladungen (ladungen.json), die
# Mitschriften einer laufenden Ladung (ladung_*.json) und die Sicherung der einmaligen Aufraeumung
# (database*.csv.vor_2120). Bis 2.1.21 lagen sie nur im Datenordner und waren nach jedem Update fort:
# die Aufraeumung lief deshalb bei JEDEM Update erneut und legte jedesmal eine neue .vor_2120 an
# (in WSL gemessen, g52r_probe_haken.sh Fall B1).
#
# 2.1.22 (Fremdpruefung 1A): ein alter Rettungsordner faellt erst unmittelbar vor dem mv, und
# scheitert das Retten, bricht das Update ab (exit 2). Bis 2.1.21 wurde er schon VOR dem Fuellen
# entfernt (die Meldung "bleibt unberuehrt" stimmte dann nicht), und ein Fehlschlag endete mit
# rc 1: plugininstall.pl bricht nur bei einem Rueckgabewert ueber 1 ab (am Geraet gelesen,
# LoxBerry 4.0.0.15, Zweig PREUPGRADE: "elsif ($exitcode > 1) ... &fail"), sonst folgt
# purge_installation, und die Ladehistorie war endgueltig weg (in WSL gemessen, Fall A2).
NEU="${RETTUNG}.neu"
zu_retten=0
ls "$DATEN"/database*.csv >/dev/null 2>&1 && zu_retten=1
for f in session session2 session3 session4 ladungen.json; do
    [ -f "$DATEN/$f" ] && zu_retten=1
done
ls "$DATEN"/ladung_*.json "$DATEN"/database*.csv.vor_2120 >/dev/null 2>&1 && zu_retten=1
for f in session database.csv; do
    [ -f "$ALT/$f" ] && zu_retten=1
done

# Wie rn_sicherung_gescheitert(): Marke wieder weg (nur die eigene), Abbruch VOR purge_installation.
rn_rettung_gescheitert() {
    echo "<FAIL> $1"
    echo "<FAIL> Die Aktualisierung wird abgebrochen, damit die Ladehistorie nicht verloren geht; die"
    echo "<FAIL> bisherige Fassung bleibt installiert. Platz auf der Karte pruefen."
    [ "$RN_MARKE_VORHER" = 1 ] || rm -f "$MARKE" 2>/dev/null
    exit 2
}

if [ -d "$RETTUNG" ] && [ "$zu_retten" = 0 ]; then
    if [ "$RN_MARKE_VORHER" = 1 ]; then
        echo "<INFO> Der Rettungsordner $RETTUNG stammt aus einem abgebrochenen Versuch dieses"
        echo "<INFO> Updates und bleibt fuer postupgrade.sh liegen."
    elif rm -rf "$RETTUNG"; then
        echo "<INFO> Ein Rettungsordner aus einem frueheren Vorgang lag noch da; er ist entfernt,"
        echo "<INFO> damit er nie in dieses Update eingespielt wird."
    else
        echo "<ERROR> Der alte Rettungsordner $RETTUNG liess sich nicht entfernen."
        rc=1
    fi
fi
if [ "$zu_retten" = 1 ]; then
    rm -rf "$NEU"
    if mkdir -p "$NEU" 2>/dev/null; then
        gerettet=0
        fehler=0
        for f in "$DATEN"/database*.csv; do
            [ -f "$f" ] || continue
            ziel="$NEU/$(basename "$f")"
            if cp -p "$f" "$ziel" && cmp -s "$f" "$ziel"; then
                gerettet=$((gerettet + 1))
            else
                echo "<ERROR> $(basename "$f") konnte nicht gesichert werden."
                fehler=1
            fi
        done
        # V2: die Zwischenspeicher aus data/ (je Datei verglichen, wie die CSV).
        for f in session session2 session3 session4; do
            [ -f "$DATEN/$f" ] || continue
            if cp -p "$DATEN/$f" "$NEU/$f" && cmp -s "$DATEN/$f" "$NEU/$f"; then
                gerettet=$((gerettet + 1))
            else
                echo "<ERROR> $f konnte nicht gesichert werden."
                fehler=1
            fi
        done
        # 2.1.22: Ladekosten und die Sicherung der Aufraeumung (je Datei verglichen, wie die CSV).
        for z in "$DATEN/ladungen.json" "$DATEN"/ladung_*.json "$DATEN"/database*.csv.vor_2120; do
            [ -f "$z" ] || continue
            if cp -p "$z" "$NEU/$(basename "$z")" && cmp -s "$z" "$NEU/$(basename "$z")"; then
                gerettet=$((gerettet + 1))
            else
                echo "<ERROR> $(basename "$z") konnte nicht gesichert werden."
                fehler=1
            fi
        done
        for f in session database.csv; do
            [ -f "$ALT/$f" ] || continue
            # Was schon aus data/ kam, ist der juengere Stand.
            [ -f "$NEU/$f" ] && continue
            if cp -p "$ALT/$f" "$NEU/$f" && cmp -s "$ALT/$f" "$NEU/$f"; then
                echo "<OK> $f aus dem Programmordner gesichert."
            else
                echo "<ERROR> $f aus dem Programmordner liess sich nicht sichern."
                fehler=1
            fi
        done
        if [ "$fehler" = 0 ]; then
            # Ein alter Rettungsordner faellt erst hier (2.1.22, 1A). Die
            # Baustelle heisst nicht mehr "${RETTUNG}.alt": .alt ist seit 2.1.13
            # der Name des bei einer Neuinstallation beiseitegelegten Bestands
            # (postinstall.sh), und der darf hier nicht verschwinden.
            if [ -d "$RETTUNG" ]; then
                if rm -rf "$RETTUNG"; then
                    echo "<INFO> Ein Rettungsordner aus einem frueheren Vorgang lag noch da; er ist durch den neuen ersetzt."
                else
                    rn_rettung_gescheitert "Der alte Rettungsordner $RETTUNG liess sich nicht entfernen; die neue Kopie liegt unter $NEU."
                fi
            fi
            if mv "$NEU" "$RETTUNG"; then
                echo "<OK> $gerettet Datei(en) der Ladehistorie und Zwischenspeicher gesichert nach $RETTUNG."
            else
                rn_rettung_gescheitert "Der Rettungsordner liess sich nicht an seinen Platz setzen - die Kopie liegt unter $NEU."
            fi
        else
            rn_rettung_gescheitert "Die Ladehistorie liess sich nicht vollstaendig sichern; ein vorhandener Rettungsordner bleibt unberuehrt, die Teilkopie liegt unter $NEU."
        fi
    else
        rn_rettung_gescheitert "Rettungsordner $NEU liess sich nicht anlegen."
    fi
else
    echo "<INFO> Keine Ladehistorie vorhanden - nichts zu sichern."
fi

# ===================================================================
# 3. UPDATE VON 1.4 ODER AELTER: das Protokoll
# ===================================================================
# Damals lag auch das Protokoll im Programmordner. Es darf direkt nach log/
# (das bleibt stehen); Sitzung und Ladehistorie sind oben im
# Rettungsordner.
mkdir -p "$PROT" 2>/dev/null
for paar in "renault.log:$PROT" "renault.log.1:$PROT"; do
    f="${paar%%:*}"; ziel="${paar##*:}"
    if [ -f "$ALT/$f" ] && [ ! -f "$ziel/$f" ]; then
        if cp -f "$ALT/$f" "$ziel/$f"; then
            echo "<OK> $f in den dauerhaften Ordner geholt."
        else
            echo "<WARNING> $f liess sich nicht in den dauerhaften Ordner holen."
            rc=1
        fi
    fi
done

# 2.1.35: Rueckgabewert am Ende. Bis 2.1.34 stand hier "exit $rc" (0 in Ordnung, 1 Warnung; jeder Abbruch mit 2
# steht oben als eigenes exit). Darunter steht seit 2.1.35 der gemeinsame Baustein upgrade_daten.sh, und den setzt
# Werkzeuge/upgrade_daten_einbauen.py vor ein abschliessendes "exit 0". Damit eine Warnung (rc 1) trotzdem beim
# Installer ankommt, gibt die Falle beim Verlassen rc zurueck - aber nur, wenn das Skript mit 0 endet: ein Abbruch
# des Bausteins (exit 2) bleibt 2. Gemessen in WSL, bash: rc 0 -> 0, rc 1 -> 1, Baustein scheitert -> 2.
if [ "$rc" != 0 ]; then
    trap 'rn_ende=$?; if [ "$rn_ende" = 0 ]; then exit "$rc"; fi; exit "$rn_ende"' EXIT
fi
# [upgrade_daten] Gemeinsamer Baustein (Werkzeuge/gemeinsam/upgrade_daten.sh): den ganzen Datenordner
# [upgrade_daten] neben den Ordner sichern; misslingt das, bricht die Aktualisierung mit Rueckgabe 2 ab.
if [ -f "$(dirname "$0")/upgrade_daten.sh" ] && . "$(dirname "$0")/upgrade_daten.sh"; then
    upgrade_daten_sichern "$UPGD_ORDNER" "$UPGD_WURZEL" || exit 2
else
    echo "<FAIL> Der Baustein upgrade_daten.sh fehlt neben $(basename "$0") - die Aktualisierung wird abgebrochen,"
    echo "<FAIL> die bisherige Fassung bleibt installiert."
    exit 2
fi
exit 0
