#!/bin/bash
###############################################################################
# Linux Mint 27 (Adrien) Post-Installation - GRAFISCHE Version (zenity)
#
# Grafischer Umbau von 27.sh:
#   * Alle Ja/Nein-Abfragen -> zenity-Checklisten (vorab, gebuendelt)
#   * Privilegierter Installationslauf -> einmalig per pkexec als root
#   * Fortschrittsanzeige -> zenity --progress (Stufen-Labels + Logdatei)
#   * Benutzerspezifische dconf-Einstellungen -> danach in der User-Sitzung
#
# Aufruf: einfach ausfuehren (Doppelklick / ./27-gui.sh) in einer
#         grafischen Sitzung. Root wird per pkexec (Polkit) angefordert.
#
# Das Skript ruft sich fuer den Root-Teil selbst erneut auf:
#   pkexec bash <script> --root-phase <choices-datei>
###############################################################################

set -o pipefail

SELF="$(readlink -f "$0")"

# Fortschritts-Marker ausgeben; bricht ab, wenn der Benutzer im
# Ausgabefenster "Abbrechen" bestaetigt hat (Flag-Datei $ABORTFLAG).
step() {
	if [ -n "$ABORTFLAG" ] && [ -e "$ABORTFLAG" ]; then
		echo "==> ABGEBROCHEN auf Wunsch des Benutzers."
		exit 130
	fi
	echo "$1"
}

# ---------------------------------------------------------------------------
# ============================  ROOT-PHASE  =================================
#  Wird per pkexec als root gestartet. Liest alle Entscheidungen aus der
#  Choices-Datei ($2). Gibt "# ..."-Zeilen fuer das zenity-Fortschrittslabel
#  aus; die vollstaendige Ausgabe wird von der GUI-Phase in ein Log geleitet.
# ---------------------------------------------------------------------------
if [ "$1" = "--root-phase" ]; then
	# Codenamen aus /etc/os-release (Mint 27: adrien / Ubuntu 26.04: resolute)
	. /etc/os-release
	MINT_CODENAME="${VERSION_CODENAME:-adrien}"
	UBUNTU_CODENAME="${UBUNTU_CODENAME:-resolute}"
	UBUNTU_VERSION="$(. /etc/upstream-release/lsb-release 2>/dev/null; echo "${DISTRIB_RELEASE:-26.04}")"

	CHOICES="$2"
	if [ ! -r "$CHOICES" ]; then
		echo "Choices-Datei nicht lesbar: $CHOICES" >&2
		exit 1
	fi
	# shellcheck disable=SC1090
	. "$CHOICES"          # setzt opt_*, CONFIG, DE, USERLIST ...

	export DEBIAN_FRONTEND=noninteractive
	config="$CONFIG"

	pakete=""
	paketerec="digikam exiv2 imagemagick hw-probe arctica-greeter-guest-session"
	remove=""
	service=""
	rep=""

	# --- Fastly-Repository ---------------------------------------------------
	step "# Richte Paketquellen (Mirrors) ein ..."
	SRC=/etc/apt/sources.list.d/official-package-repositories.sources
	MINTM="https://ftp-stud.hs-esslingen.de/pub/Mirrors/packages.linuxmint.com http://ftp.rz.uni-frankfurt.de/pub/mirrors/linux-mint/packages"
	UBUM="http://ftp.uni-mainz.de/ubuntu http://ftp-stud.hs-esslingen.de/ubuntu http://ftp.rrzn.uni-hannover.de/pub/mirror/linux/ubuntu"
	if [ -f $SRC ]
	then
		# Mint 27: deb822-Format, zusaetzliche Mirrors in die URIs-Zeile (mintsources kann die Datei neu schreiben)
		grep -q fastly.linuxmint.io $SRC || sed -i 's|^URIs: http://packages.linuxmint.com$|URIs: http://fastly.linuxmint.io http://packages.linuxmint.com|' $SRC
		if grep -q Europe/Berlin /etc/timezone
		then
			grep -q ftp.rz.uni-frankfurt.de $SRC || sed -i "s|^URIs: \(.*\)http://packages.linuxmint.com$|URIs: \1$MINTM http://packages.linuxmint.com|" $SRC
			grep -q ftp.uni-mainz.de $SRC || sed -i "s|^URIs: http://archive.ubuntu.com/ubuntu$|URIs: $UBUM http://archive.ubuntu.com/ubuntu|" $SRC
		fi
	else
		echo "$SRC nicht gefunden - Mirrors werden nicht eingetragen."
	fi

	step "# Aktualisiere Paketlisten und installiere nala ..."
	apt-get update
	apt-get -y install nala
	nala full-upgrade -y

	# --- KDE Connect --------------------------------------------------------
	if [ "$opt_kdeconnect" = 1 ]; then
		pakete="$pakete kdeconnect"
	fi

	# --- Thunderbird / Evolution -------------------------------------------
	step "# Konfiguriere Mail-Client ..."
	if [ "$opt_thunderbird" != 1 ]; then
		pakete="$pakete evolution"
		remove="$remove thunderbird*"
		sed -i 's/^.*x-scheme-handler\/mailto=thunderbird.desktop.*$/x-scheme-handler\/mailto=org.gnome.Evolution.desktop/' /etc/xdg/mimeapps.list 2>/dev/null
		sed -i 's/^.*"thunderbird.desktop",.*$/"org.gnome.Evolution.desktop",/' "$config/.config/cinnamon/spices/panel-launchers@cinnamon.org/18.json" 2>/dev/null
	else
		if grep -q "thunderbird" /etc/xdg/mimeapps.list 2>/dev/null; then
			sed -i 's/^.*x-scheme-handler\/mailto=thunderbird.desktop.*$/x-scheme-handler\/mailto=org.gnome.Evolution.desktop/' /etc/xdg/mimeapps.list
			sed -i 's/^.*"org.gnome.Evolution.desktop",.*$/"thunderbird.desktop",/' "$config/.config/cinnamon/spices/panel-launchers@cinnamon.org/18.json" 2>/dev/null
		fi
	fi
	mkdir -p /etc/xdg/
	cp -rf "$config/etc/xdg/mimeapps.list" /etc/xdg/mimeapps.list

	# --- Standard-Konfigurationsdateien in die Home-Verzeichnisse -----------
	# (Hinweis: In der Original-22-3.sh war diese Abfrage invertiert -
	#  "j" fuehrte zum NICHT-Schreiben. Hier bedeutet die Checkbox das,
	#  was ihr Text sagt: angehakt = Konfigs schreiben.)
	if [ "$opt_writeconfigs" = 1 ]; then
		step "# Schreibe Standard-Konfigurationen in die Home-Verzeichnisse ..."
		for i in $(ls /home); do
			[ "$i" = "lost+found" ] && continue

			# Dayon
			mkdir -p "/home/$i/.dayon"
			cp -rf "$config/.dayon" "/home/$i"

			# Remotely / Dayon Assistant / Matrix
			mkdir -p "/home/$i/.local/share/applications"
			cp -f "$config"/.local/share/applications/* "/home/$i/.local/share/applications/" 2>/dev/null

			if [ ! -f "/home/$i/.config/Element/config.json" ]; then
				mkdir -p "/home/$i/.config/Element"
				cp -f "$config/.config/Element/config.json" "/home/$i/.config/Element/"
			fi

			# KDE Connect Cinnamon-Applet
			if [ "$opt_kdeconnect" = 1 ] && [ -f "/usr/bin/cinnamon" ]; then
				if [ ! -d "/home/$i/.config/cinnamon/spices/kdecapplet@joejoetv" ]; then
					mkdir -p "/home/$i/.config/cinnamon/spices/"
					cp -rf "$config/.config/cinnamon/spices/kdecapplet@joejoetv" "/home/$i/.config/cinnamon/spices/"
				fi
				if [ ! -d "/home/$i/.local/share/cinnamon/applets/kdecapplet@joejoetv" ]; then
					mkdir -p "/home/$i/.local/share/cinnamon/applets/"
					cp -rf "$config/.local/share/cinnamon/applets/kdecapplet@joejoetv" "/home/$i/.local/share/cinnamon/applets/"
				fi
			fi

			# Nemo-Actions
			nemofile="/home/$i/.config/nemo/actions-tree.json"
			if [ ! -f "$nemofile" ] || [ "$opt_ow_nemo" = 1 ]; then
				[ "$opt_ow_nemo" = 1 ] && rm -f "$nemofile"
				mkdir -p "/home/$i/.config/nemo/"
				cp -f "$config/.config/nemo/actions-tree.json" "/home/$i/.config/nemo/"
				if [ "$DE" != 1 ]; then
					sed -i -e 's/Senden an/send to/g' "/home/$i/.config/nemo/actions-tree.json"
				fi
			fi
			mkdir -p "/home/$i/.local/share/nemo/actions/"
			cp -rf "$config"/.local/share/nemo/actions/* "/home/$i/.local/share/nemo/actions/" 2>/dev/null

			# Gajim
			if [ ! -d "/home/$i/.config/gajim" ] || [ "$opt_ow_gajim" = 1 ]; then
				[ "$opt_ow_gajim" = 1 ] && rm -rf "/home/$i/.config/gajim"
				mkdir -p "/home/$i/.config"
				cp -rf "$config/.config/gajim" "/home/$i/.config"
			fi

			# Google Chrome
			if [ ! -d "/home/$i/.config/google-chrome" ] || [ "$opt_ow_chrome" = 1 ]; then
				[ "$opt_ow_chrome" = 1 ] && rm -rf "/home/$i/.config/google-chrome"
				mkdir -p "/home/$i/.config"
				cp -rf "$config/.config/google-chrome" "/home/$i/.config"
			fi

			# Vivaldi
			if [ ! -d "/home/$i/.config/vivaldi" ] || [ "$opt_ow_vivaldi" = 1 ]; then
				[ "$opt_ow_vivaldi" = 1 ] && rm -rf "/home/$i/.config/vivaldi"
				mkdir -p "/home/$i/.config"
				cp -rf "$config/.config/vivaldi" "/home/$i/.config"
			fi

			# Firefox: alte Profile in ~/.mozilla, neue (Mint 27) nach XDG in
			# ~/.config/mozilla. Firefox nimmt ~/.mozilla, wenn vorhanden.
			ffziel="/home/$i/.mozilla"
			if [ ! -d "/home/$i/.mozilla" ] && [ -d "/home/$i/.config/mozilla" ]; then
				ffziel="/home/$i/.config/mozilla"
			fi
			if [ ! -d "$ffziel" ] || [ "$opt_ow_firefox" = 1 ]; then
				[ "$opt_ow_firefox" = 1 ] && rm -rf "$ffziel"
				mkdir -p "$ffziel"
				cp -rf "$config/.mozilla/." "$ffziel/"
			fi

			# Cinnamon-Applet/-Extension (Download)
			if [ ! -d "/home/$i/.local/share/cinnamon/applets/CinnVIIStarkMenu@NikoKrause" ]; then
				mkdir -p "/home/$i/.local/share/cinnamon/applets/"
				cp -rf "$config/.local/share/cinnamon/applets/CinnVIIStarkMenu@NikoKrause" "/home/$i/.local/share/cinnamon/applets/"
			fi
			if [ ! -d "/home/$i/.local/share/cinnamon/extensions/cinnamon-maximus@fmete" ]; then
				mkdir -p "/home/$i/.local/share/cinnamon/extensions/"
				cp -rf "$config/.local/share/cinnamon/extensions/cinnamon-maximus@fmete" "/home/$i/.local/share/cinnamon/extensions/"
			fi

			chown -R "$i:$i" "/home/$i"
		done
	fi

	# --- Nextcloud Desktop --------------------------------------------------
	[ "$opt_nextcloud" = 1 ] && pakete="$pakete nextcloud-desktop nemo-nextcloud"

	# --- HPLIP GUI ----------------------------------------------------------
	[ "$opt_hplip" = 1 ] && pakete="$pakete hplip-gui"

	# --- MangoHud -----------------------------------------------------------
	[ "$opt_mangohud" = 1 ] && pakete="$pakete mangohud"

	# --- Gaming AMD/Intel (Mesa) -------------------------------------------
	if [ "$opt_gaming" = 1 ]; then
		step "# Fuege Mesa-PPA (kisak) hinzu ..."
		add-apt-repository -y ppa:kisak/kisak-mesa
		pakete="$pakete mesa-vulkan-drivers mesa-vulkan-drivers:i386"
	fi

	# --- Vivaldi ------------------------------------------------------------
	if [ "$opt_vivaldi" = 1 ]; then
		step "# Richte Vivaldi-Repository ein ..."
		wget -qO- https://repo.vivaldi.com/archive/linux_signing_key.pub | gpg --dearmor | dd of=/usr/share/keyrings/vivaldi-browser.gpg
		echo "deb [signed-by=/usr/share/keyrings/vivaldi-browser.gpg arch=$(dpkg --print-architecture)] https://repo.vivaldi.com/archive/deb/ stable main" | dd of=/etc/apt/sources.list.d/vivaldi-archive.list
		pakete="$pakete vivaldi-stable"
	fi

	# --- Gajim --------------------------------------------------------------
	if [ "$opt_gajim" = 1 ]; then
		pakete="$pakete gajim"
		if [ "$opt_gajim_autostart" = 1 ] && [ ! -f /etc/xdg/autostart/gajim.desktop ]; then
			{
				echo "[Desktop Entry]"
				echo "Type=Application"
				echo "Name=gajim"
				echo "Exec=gajim"
			} > /etc/xdg/autostart/gajim.desktop
		fi
	fi

	# --- Flathub ------------------------------------------------------------
	step "# Richte Flathub ein ..."
	flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

	# --- RustDesk -----------------------------------------------------------
	step "# Richte RustDesk-Paketquellen ein ..."
	# RustDesk aus ppa:jokergermany/ppa, OBS home:JokerGermany als Backup
	add-apt-repository -y ppa:jokergermany/ppa
	OBS="https://download.opensuse.org/repositories/home:/JokerGermany/xUbuntu_${UBUNTU_VERSION}"
	if curl -fsSL --retry 3 --retry-all-errors --connect-timeout 15 -o /dev/null "$OBS/Release"; then
		curl -fsSL "$OBS/Release.key" | gpg --dearmor | tee /usr/share/keyrings/jokergermany-obs.gpg >/dev/null
		echo "deb [signed-by=/usr/share/keyrings/jokergermany-obs.gpg] $OBS/ /" | tee /etc/apt/sources.list.d/jokergermany-obs.list
		# Bei gleicher Version das PPA bevorzugen
		printf 'Package: *\nPin: release o=LP-PPA-jokergermany\nPin-Priority: 600\n' | tee /etc/apt/preferences.d/jokergermany-ppa >/dev/null
	else
		echo "OBS-Repo $OBS nicht erreichbar (curl Exit $?) - nur PPA wird genutzt."
	fi
	pakete="$pakete rustdesk"

	# --- Roger Router (Fritz!Box) ------------------------------------------
	if [ "$opt_roger" = 1 ]; then
		step "# Installiere Roger Router ..."
		flatpak -y install flathub org.tabos.roger
	fi

	# --- Laptop / TLP -------------------------------------------------------
	if [ "$opt_laptop" = 1 ]; then
		step "# Installiere TLP / TLPUI ..."
		# TLP kollidiert mit power-profiles-daemon (Mint-Standard); vorher entfernen,
		# sonst bricht nala die gesamte Paketliste ab. Ohne Laptop bleibt power-profiles-daemon.
		apt-get purge -y power-profiles-daemon
		pakete="$pakete tlp tlp-rdw smartmontools ethtool"
		service="$service tlp.service"
		flatpak -y install flathub com.github.d4nj1.tlpui
	fi

	# --- Standard-Paketliste ------------------------------------------------
	pakete="$pakete synaptic krita krita-l10n ubuntu-restricted-extras pidgin nfs-common language-pack-kde-de libdvd-pkg smartmontools unoconv mediathekview python3-axolotl python3-gnupg language-pack-de fonts-symbola vlc libxvidcore4 libfaac0t64 gnupg2 lutris dayon kate konsole element-desktop qpwgraph kasts meld pavucontrol"
	remove="$remove casper"

	step "# Entferne nicht benoetigte Pakete ..."
	nala purge -y $remove

	# --- Fremd-Repositories -------------------------------------------------
	step "# Richte Element- und Dayon-Repositories ein ..."
	cd /root/ || cd /
	nala install -y wget apt-transport-https
	wget -O /usr/share/keyrings/element-io-archive-keyring.gpg https://packages.element.io/debian/element-io-archive-keyring.gpg
	echo "deb [signed-by=/usr/share/keyrings/element-io-archive-keyring.gpg] https://packages.element.io/debian/ default main" | tee /etc/apt/sources.list.d/element-io.list
	add-apt-repository -y ppa:regal/dayon

	IFS=" "
	for i in $rep; do
		add-apt-repository -y "$i"
	done

	step "# Fuehre System-Upgrade durch ..."
	nala full-upgrade -y
	step "# Installiere empfohlene Basis-Pakete ..."
	# Microsoft-Schriften (ubuntu-restricted-extras): Lizenz vorab akzeptieren,
	# sonst scheitert ttf-mscorefonts-installer ohne Rueckfrage
	echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | debconf-set-selections
	nala install -y --no-install-recommends $paketerec
	step "# Installiere ausgewaehlte Pakete (das kann dauern) ..."
	nala install -y $pakete
	# mint-meta-codecs separat mit apt-get: es zieht libavcodec-extra, das libavcodec62
	# ersetzt. apt-get loest diesen Tausch auf, nala bricht daran die ganze Liste ab.
	env DEBIAN_FRONTEND=noninteractive apt-get install -y mint-meta-codecs
	# ttf-mscorefonts-installer zieht ueber update-notifier-common/update-manager-core
	# Ubuntu Pro und Ubuntus Release-Upgrader mit. Auf Mint stilllegen (Schriften bleiben).
	for unit in ua-timer.timer ubuntu-advantage.service ua-reboot-cmds.service
	do
		if [ -e /usr/lib/systemd/system/$unit ]
		then
			systemctl disable --now $unit 2>/dev/null
			systemctl mask $unit
		fi
	done
	if [ -f /etc/update-manager/release-upgrades ]
	then
		sed -i 's/^Prompt=.*/Prompt=never/' /etc/update-manager/release-upgrades
	fi
	# RustDesk-Dienst nicht dauerhaft laufen lassen, nur bei bewusstem Start.
	# mask statt disable: das Paket aktiviert den Dienst bei Updates sonst wieder.
	if [ -e /usr/lib/systemd/system/rustdesk.service ]
	then
		systemctl disable --now rustdesk.service
		systemctl mask rustdesk.service
		pkill -f '/usr/share/rustdesk/rustdesk --(server|tray)' 2>/dev/null
	fi

	# --- Applikations-/Icon-/Bin-Dateien -----------------------------------
	step "# Kopiere Anwendungsdateien ..."
	cp "$config"/usr/share/applications/* /usr/share/applications/ 2>/dev/null
	cp "$config"/usr/share/icons/* /usr/share/icons/ 2>/dev/null
	cp "$config"/usr/local/bin/* /usr/local/bin/ 2>/dev/null

	update-alternatives --set x-terminal-emulator /usr/bin/konsole 2>/dev/null

	step "# Konfiguriere libdvd-pkg ..."
	dpkg-reconfigure libdvd-pkg

	if [ -n "$service" ]; then
		systemctl enable $service
	fi
	nala install --fix-broken -y

	# --- Auto-Update --------------------------------------------------------
	step "# Aktiviere automatische Updates ..."
	if grep -q "Linux Mint" /etc/issue; then
		mintupdate-automation upgrade enable
		# Automatische Bereinigung: mintupdate-automation kennt "autoremove" unter Mint 27 nicht mehr
		tee /etc/systemd/system/apt-autoremove.service >/dev/null <<'EOF'
[Unit]
Description=Nicht mehr benoetigte Pakete entfernen (Kernel bereinigt Mint selbst)
After=network-online.target mintupdate-automation-upgrade.service

[Service]
Type=oneshot
CPUQuota=50%
IOWeight=20
ExecStart=/usr/bin/apt-get autoremove --purge -y
EOF
		tee /etc/systemd/system/apt-autoremove.timer >/dev/null <<'EOF'
[Unit]
Description=Woechentliche Paketbereinigung

[Timer]
OnCalendar=weekly
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
		systemctl daemon-reload
		systemctl enable --now apt-autoremove.timer
	else
		dpkg-reconfigure -plow unattended-upgrades
		cp -f "$config/50unattended-upgrades" /etc/apt/apt.conf.d/50unattended-upgrades
	fi

	# --- Gast-Benutzer (LightDM) -------------------------------------------
	# arctica-greeter-guest-session (in paketerec, ohne Recommends/openbox) liefert
	# guest-account-script und lightdm.conf.d/91-...conf mit allow-guest=true
	# zusaetzlich in lightdm.conf aktivieren (im Test auf Mint 27 noetig)
	sed -i 's/^#allow-guest=true$/allow-guest=true/' /etc/lightdm/lightdm.conf
	# AppArmor: Unity-zeitliches Gast-Profil blockt u.a. systemd-cat (im-config_wayland.sh) und /proc/1/cgroup (cinnamon-session)
	# -> Fehlermeldung bzw. schwarzer Bildschirm. Ausnahmen in local/ (Regeln aus Complain-Mode-Log auf Mint 27)
	P=/etc/apparmor.d/lightdm-guest-session
	if [ -f $P ]
	then
		grep -q 'local/lightdm-guest-session' $P || sed -i 's|^}$|  include if exists <local/lightdm-guest-session>\n}|' $P
		tee /etc/apparmor.d/local/lightdm-guest-session >/dev/null <<'EOF'
/run/systemd/journal/stdout rw,
@{PROC}/1/cgroup r,
@{PROC}/[0-9]*/comm r,
@{PROC}/[0-9]*/cmdline r,
owner @{PROC}/[0-9]*/oom_score_adj rw,
unix (bind, listen) addr="@printer-applet-lock-*",
/run/systemd/journal/dev-log w,
/run/spice-vdagentd/spice-vdagent-sock rw,
@{PROC}/sys/kernel/overflowuid r,
@{PROC}/sys/kernel/overflowgid r,
@{PROC}/sys/kernel/cap_last_cap r,
owner @{PROC}/[0-9]*/fd/ r,
unix (bind) addr="@*/bus/systemctl/",
EOF
		apparmor_parser -r $P
	fi

	# --- Hardware-Probe -----------------------------------------------------
	if [ "$opt_hwprobe" = 1 ]; then
		step "# Fuehre anonyme Hardware-Probe durch ..."
		hw-probe -all -upload
	fi
	nala purge -y hw-probe

	step "# Root-Phase abgeschlossen."
	exit 0
fi

###############################################################################
# ============================  GUI-PHASE (User)  ==========================
###############################################################################

# Prueft, ob ~/.config/cinnamon/spices noch dem Auslieferungszustand entspricht:
# fehlt das Verzeichnis oder hat in allen Applet-Einstellungen jeder Wert
# ("value") noch seinen Standard ("default"), gilt es als unveraendert.
spices_unveraendert() {
	[ -d "$1" ] || return 0
	python3 - "$1" <<'PYEOF'
import json, pathlib, sys
for f in pathlib.Path(sys.argv[1]).rglob("*.json"):
    try:
        data = json.loads(f.read_text(encoding="utf-8"))
    except Exception:
        sys.exit(1)
    if not isinstance(data, dict):
        continue
    for entry in data.values():
        if isinstance(entry, dict) and "value" in entry and "default" in entry \
                and entry["value"] != entry["default"]:
            sys.exit(1)
sys.exit(0)
PYEOF
}

# --- Vorbedingungen ---------------------------------------------------------
if [ -z "$DISPLAY" ] && [ -z "$WAYLAND_DISPLAY" ]; then
	echo "Dieses Skript benoetigt eine grafische Sitzung (kein DISPLAY gefunden)." >&2
	exit 1
fi

if ! command -v zenity >/dev/null 2>&1; then
	if command -v pkexec >/dev/null 2>&1; then
		pkexec apt-get install -y zenity || {
			echo "zenity konnte nicht installiert werden." >&2
			exit 1
		}
	else
		echo "Weder zenity noch pkexec vorhanden - Abbruch." >&2
		exit 1
	fi
fi

if ! command -v pkexec >/dev/null 2>&1; then
	zenity --error --title="Fehlende Abhaengigkeit" \
		--text="pkexec (Polkit) wird benoetigt, ist aber nicht installiert.\nBitte 'policykit-1' installieren."
	exit 1
fi

# --- Sprache / Pfade --------------------------------------------------------
if grep -q de_ <<< "$LANG"; then DE=1; else DE=0; fi
SCRIPTDIR="$(dirname "$SELF")"
CONFIG="$SCRIPTDIR/download"
INVOKING_USER="$(id -un)"

if [ ! -d "$CONFIG" ]; then
	zenity --error --title="Konfigurationsordner fehlt" \
		--text="Der Ordner 'download' wurde neben dem Skript nicht gefunden:\n$CONFIG\n\nBitte das komplette Repository (inkl. 'download') entpacken."
	exit 1
fi

# --- Begruessung ------------------------------------------------------------
zenity --info --title="Linux Mint 27 Post-Installation" \
	--width=460 \
	--text="Willkommen!\n\nDieses Skript richtet ein frisch installiertes Linux Mint 27 (Adrien) ein.\n\nGleich waehlst du die gewuenschten Komponenten aus. Anschliessend wird einmalig das Administrator-Passwort abgefragt (pkexec), und die Installation laeuft in einem Fortschrittsfenster." || exit 0

# --- Versionspruefung -------------------------------------------------------
. /etc/os-release
if [ "$VERSION_CODENAME" != "adrien" ]; then
	zenity --question --title="Warnung: Andere Version" \
		--width=420 \
		--text="Du benutzt offenbar kein Linux Mint 27 (Adrien).\n\nTrotzdem fortfahren?" || exit 0
fi

# --- Komponenten-Auswahl ----------------------------------------------------
has() { case "|$1|" in *"|$2|"*) return 0;; *) return 1;; esac; }

SEL=$(zenity --list --checklist \
	--title="Komponenten auswaehlen" \
	--width=640 --height=560 \
	--text="Waehle aus, was installiert/konfiguriert werden soll:" \
	--column="Aktiv" --column="Kennung" --column="Beschreibung" \
	--hide-column=2 --print-column=2 --separator="|" \
	TRUE  writeconfigs     "Standard-Konfigurationsdateien in die Home-Verzeichnisse schreiben" \
	FALSE kdeconnect       "KDE Connect (Zugriff von/auf das Handy)" \
	FALSE thunderbird      "Thunderbird statt Evolution als Mail-Client verwenden" \
	FALSE nextcloud        "Nextcloud Desktop Client (+ Nemo-Integration)" \
	FALSE hplip            "HP-Drucker: Fuellstand abfragen (hplip-gui)" \
	FALSE mangohud         "MangoHud (FPS-/Performance-Overlay)" \
	FALSE gaming           "Gaming auf AMD/Intel (aktuelle Mesa-Treiber, kisak-PPA)" \
	FALSE vivaldi          "Vivaldi Browser (Chromium-basiert)" \
	FALSE gajim            "Gajim (XMPP) + Plugins" \
	FALSE gajim_autostart  "Gajim fuer alle Nutzer automatisch starten" \
	FALSE roger            "Roger Router (Fritz!Box, ehem. ffgtk)" \
	FALSE laptop           "Laptop: Akkulaufzeit erhoehen (TLP + TLPUI)" \
	TRUE  hwprobe          "Am Ende anonyme Hardware-Probe an linux-hardware.org senden")

# Abbruch (Cancel) -> beenden
[ $? -ne 0 ] && exit 0

opt_writeconfigs=0; opt_kdeconnect=0; opt_thunderbird=0; opt_nextcloud=0
opt_hplip=0; opt_mangohud=0; opt_gaming=0; opt_vivaldi=0; opt_gajim=0
opt_gajim_autostart=0; opt_roger=0; opt_laptop=0; opt_hwprobe=0

has "$SEL" writeconfigs    && opt_writeconfigs=1
has "$SEL" kdeconnect      && opt_kdeconnect=1
has "$SEL" thunderbird     && opt_thunderbird=1
has "$SEL" nextcloud       && opt_nextcloud=1
has "$SEL" hplip           && opt_hplip=1
has "$SEL" mangohud        && opt_mangohud=1
has "$SEL" gaming          && opt_gaming=1
has "$SEL" vivaldi         && opt_vivaldi=1
has "$SEL" gajim           && opt_gajim=1
has "$SEL" gajim_autostart && opt_gajim_autostart=1
has "$SEL" roger           && opt_roger=1
has "$SEL" laptop          && opt_laptop=1
has "$SEL" hwprobe         && opt_hwprobe=1

# gajim_autostart nur sinnvoll mit gajim
[ "$opt_gajim" = 1 ] || opt_gajim_autostart=0

# --- Ueberschreib-Auswahl (nur wenn Konfigs geschrieben werden) -------------
opt_ow_firefox=0; opt_ow_chrome=0; opt_ow_vivaldi=0
opt_ow_gajim=0; opt_ow_nemo=0; opt_ow_cinnamon=0

if [ "$opt_writeconfigs" = 1 ]; then
	# Nur vorhandene (bzw. bei Cinnamon: veraenderte) Konfigurationen anbieten
	OWLIST=()
	if [ -e "$HOME/.mozilla" ]; then
		OWLIST+=(FALSE ow_firefox "Firefox (~/.mozilla)")
	elif [ -e "$HOME/.config/mozilla" ]; then
		OWLIST+=(FALSE ow_firefox "Firefox (~/.config/mozilla)")
	fi
	[ -e "$HOME/.config/google-chrome" ]       && OWLIST+=(FALSE ow_chrome   "Google Chrome (~/.config/google-chrome)")
	[ -e "$HOME/.config/vivaldi" ]             && OWLIST+=(FALSE ow_vivaldi  "Vivaldi (~/.config/vivaldi)")
	[ -e "$HOME/.config/gajim" ]               && OWLIST+=(FALSE ow_gajim    "Gajim (~/.config/gajim)")
	[ -e "$HOME/.config/nemo/actions-tree.json" ] && OWLIST+=(FALSE ow_nemo  "Nemo-Actions (~/.config/nemo/actions-tree.json)")
	spices_unveraendert "$HOME/.config/cinnamon/spices" || OWLIST+=(FALSE ow_cinnamon "Cinnamon-Spices (~/.config/cinnamon/spices)")
	if [ ${#OWLIST[@]} -gt 0 ]; then
		OW=$(zenity --list --checklist \
			--title="Vorhandene Konfigurationen ueberschreiben?" \
			--width=600 --height=420 \
			--text="Diese Konfigurationen existieren bereits.\nWelche duerfen ueberschrieben werden?\n(Nicht angehakt = vorhandene bleiben erhalten)" \
			--column="Ueberschreiben" --column="Kennung" --column="Beschreibung" \
			--hide-column=2 --print-column=2 --separator="|" \
			"${OWLIST[@]}")
		# Abbrechen -> Skript beenden (noch nichts veraendert)
		[ $? -ne 0 ] && exit 0
		has "$OW" ow_firefox  && opt_ow_firefox=1
		has "$OW" ow_chrome   && opt_ow_chrome=1
		has "$OW" ow_vivaldi  && opt_ow_vivaldi=1
		has "$OW" ow_gajim    && opt_ow_gajim=1
		has "$OW" ow_nemo     && opt_ow_nemo=1
		has "$OW" ow_cinnamon && opt_ow_cinnamon=1
	fi
fi

# --- Choices-Datei schreiben ------------------------------------------------
# --- Aussehen (nur wenn die Cinnamon-Konfiguration geschrieben wird) ---------
opt_layout=ubuntumate
if [ "$opt_writeconfigs" = 1 ] && { spices_unveraendert "$HOME/.config/cinnamon/spices" || [ "$opt_ow_cinnamon" = 1 ]; }; then
	# Auswahl mit eingebetteten Vorschaubildern (GTK); Doppelklick oeffnet ein Bild.
	# Exit 0 = gewaehlt, 1 = abgebrochen, sonst Ersatzdialog mit zenity.
	L=$(python3 "$CONFIG/layout/layout-auswahl.py" "$CONFIG/layout" ubuntumate)
	lrc=$?
	[ "$lrc" -eq 1 ] && exit 0
	if [ "$lrc" -ne 0 ]; then
		for bild in "$CONFIG/layout/ubuntumate.png" "$CONFIG/layout/windows.png"; do
			[ -f "$bild" ] && xdg-open "$bild" >/dev/null 2>&1 &
		done
		L=$(zenity --list --radiolist --width=760 --height=300 \
			--title="Aussehen waehlen" \
			--text="Welches Aussehen soll Cinnamon bekommen?\n(Die Vorschaubilder wurden in der Bildanzeige geoeffnet.)" \
			--column="" --column="Kennung" --column="Aussehen" --column="Was ist anders?" \
			--hide-column=2 --print-column=2 \
			TRUE  ubuntumate "Ubuntu MATE" "Zwei Leisten: oben Startmenue, Starter, Infobereich, Uhr; unten Fensterliste und Arbeitsflaechen." \
			FALSE windows    "Windows"     "Eine Leiste unten wie die Windows-Taskleiste: links Startmenue, daneben offene Fenster, rechts Infobereich und Uhr.")
		[ $? -ne 0 ] && exit 0
	fi
	[ "$L" = windows ] && opt_layout=windows
fi

CHOICES="$(mktemp --tmpdir mint-setup-choices.XXXXXX)"
LOG="$HOME/mint27-installation-$(date +%Y-%m-%d_%H-%M-%S).txt"

{
	echo "CONFIG=$(printf '%q' "$CONFIG")"
	echo "DE=$DE"
	for v in opt_writeconfigs opt_kdeconnect opt_thunderbird opt_nextcloud \
		opt_hplip opt_mangohud opt_gaming opt_vivaldi opt_gajim \
		opt_gajim_autostart opt_roger opt_laptop opt_hwprobe \
		opt_ow_firefox opt_ow_chrome opt_ow_vivaldi opt_ow_gajim \
		opt_ow_nemo opt_ow_cinnamon opt_layout; do
		echo "$v=${!v}"
	done
} > "$CHOICES"

RCFILE="$(mktemp --tmpdir mint-setup-rc.XXXXXX)"
ABORTFLAG="$(mktemp -u --tmpdir mint-setup-abort.XXXXXX)"
echo "ABORTFLAG=$(printf '%q' "$ABORTFLAG")" >> "$CHOICES"
trap 'rm -f "$CHOICES" "$RCFILE" "$ABORTFLAG"' EXIT

# ---------------------------------------------------------------------------
# Benutzer-Phase: dconf/Konfiguration in der aktuellen User-Sitzung
# ---------------------------------------------------------------------------
user_phase() {
	step "# Uebernehme Cinnamon-/Nemo-Einstellungen ..."
	if [ "$opt_writeconfigs" = 1 ]; then
		spicesdir="$HOME/.config/cinnamon/spices"
		if spices_unveraendert "$spicesdir" || [ "$opt_ow_cinnamon" = 1 ]; then
			rm -rf "$spicesdir"
			mkdir -p "$spicesdir"
			cp -rf "$CONFIG"/.config/cinnamon/spices/* "$spicesdir/" 2>/dev/null
			if [ "$opt_layout" = windows ]; then
				dconf load /org/cinnamon/ < "$CONFIG/dconf/cinnamon-stock.conf"
			else
				dconf load /org/cinnamon/ < "$CONFIG/dconf/cinnamon-ubuntumate.conf"
			fi
			dconf write /org/cinnamon/enabled-extensions "['cinnamon-maximus@fmete']"
		fi
	fi

	step "# Setze Terminal, Theme, Tastenkuerzel ..."
	dconf write /org/cinnamon/desktop/applications/terminal/exec "'konsole'"
	dconf load /org/cinnamon/desktop/peripherals/touchpad/ < "$CONFIG/dconf/touchpad.conf"
	dconf load /org/nemo/desktop/                          < "$CONFIG/dconf/desktop.conf"
	dconf load /org/cinnamon/desktop/keybindings/          < "$CONFIG/dconf/keybindings.conf"
	dconf write /org/cinnamon/desktop/wm/preferences/num-workspaces 2
	dconf write /org/cinnamon/desktop/interface/gtk-theme "'Mint-Y-Dark-Aqua'"
	dconf write /org/cinnamon/settings-daemon/plugins/color/night-light-enabled true

	if grep -q "Linux Mint" /etc/issue; then
		dconf load /com/linuxmint/updates/ < "$CONFIG/dconf/linuxmint-updates.conf"
	fi
	step "# Benutzer-Einstellungen abgeschlossen."
}

# ---------------------------------------------------------------------------
# Gesamtlauf: Root-Phase (pkexec) + Benutzer-Phase, Ausgabe LIVE im Fenster
#  - sed entfernt ANSI-Farbcodes und wandelt \r (Fortschrittsbalken) in
#    Zeilenumbrueche, damit die Ausgabe in zenity lesbar bleibt
#  - "# Text"-Marker werden als "==> Text" hervorgehoben
#  - die Installation laeuft im Hintergrund und schreibt ins Log; das Fenster
#    zeigt das Log. Schliessen/Abbrechen waehrend des Laufs fragt nach und
#    stoppt die Installation auf Wunsch nach dem aktuellen Schritt
# ---------------------------------------------------------------------------
{
	echo "==> Warte auf Administrator-Passwort (pkexec) ..."
	pkexec bash "$SELF" --root-phase "$CHOICES" 2>&1
	rc=$?
	echo "$rc" > "$RCFILE"
	if [ "$rc" -eq 0 ]; then
		( user_phase ) 2>&1
		urc=$?
		[ "$urc" -ne 0 ] && echo "$urc" > "$RCFILE"
		echo
		echo "==> FERTIG. Dieses Fenster kann mit OK geschlossen werden."
	else
		echo
		echo "==> Root-Phase endete mit Code $rc. Siehe Ausgabe oben."
	fi
} 2>&1 | sed -u -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r/\n/g' -e 's/^# /==> /' > "$LOG" &
WORKPID=$!

# Ausgabefenster; wird es geschlossen, solange die Installation laeuft,
# fragt das Skript nach und oeffnet es sonst erneut.
while :; do
	tail -n +1 -f --pid="$WORKPID" "$LOG" 2>/dev/null \
	  | zenity --text-info --auto-scroll \
		--title="Installation laeuft – Terminalausgabe" \
		--width=900 --height=600 \
		--font="Monospace 9"
	kill -0 "$WORKPID" 2>/dev/null || break
	if zenity --question --width=480 --title="Installation abbrechen?" \
		--ok-label="Abbrechen" --cancel-label="Weiter anzeigen" \
		--text="Die Installation laeuft noch.\n\nBei Abbruch stoppt sie nach dem aktuellen Schritt. Ein gerade laufender Paketvorgang wird noch zu Ende gefuehrt, damit das System nicht halb installiert zurueckbleibt."; then
		touch "$ABORTFLAG"
	fi
done
wait "$WORKPID"

RC="$(cat "$RCFILE" 2>/dev/null)"
RC="${RC:-1}"

# --- Abschluss --------------------------------------------------------------
if [ "$RC" -eq 126 ]; then
	zenity --warning --width=420 --title="Abgebrochen" \
		--text="Die Passwortabfrage wurde abgebrochen.\nEs wurde nichts veraendert."
	exit 0
fi
if [ "$RC" -eq 130 ]; then
	zenity --warning --width=480 --title="Abgebrochen" \
		--text="Die Installation wurde auf Wunsch abgebrochen.\n\nBereits erledigte Schritte bleiben bestehen. Das Log liegt unter:\n$LOG"
	exit 130
fi
if [ "$RC" -ne 0 ]; then
	zenity --error --width=520 \
		--title="Fehler waehrend der Installation" \
		--text="Die privilegierte Installationsphase endete mit Fehlercode $RC.\n\nDas vollstaendige Log liegt unter:\n$LOG"
	exit "$RC"
fi

zenity --info --width=460 \
	--title="Fertig" \
	--text="Die Installation ist abgeschlossen.\n\nEin Neustart wird empfohlen, damit alle Einstellungen (Theme, Cinnamon, Auto-Updates) wirksam werden.\n\nLog: $LOG"

exit 0
