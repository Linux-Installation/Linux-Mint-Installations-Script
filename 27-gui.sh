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
#         Sprache: ./27-gui.sh --lang en (oder de), sonst Systemsprache.
#
# Das Skript ruft sich fuer den Root-Teil selbst erneut auf:
#   pkexec bash <script> --root-phase <choices-datei>
###############################################################################

set -o pipefail

SELF="$(readlink -f "$0")"

# Sprache der Oberflaeche: --lang de|en, sonst UILANG aus der Umgebung,
# sonst Systemsprache (de_* = Deutsch, alles andere Englisch).
# In der Root-Phase kommt UILANG aus der Choices-Datei.
# L "deutscher Text" "english text" gibt den Text in dieser Sprache aus.
args=("$@")
for ((n=0; n<${#args[@]}; n++)); do
	case "${args[n]}" in
		--lang=*) UILANG="${args[n]#--lang=}" ;;
		--lang)   UILANG="${args[n+1]}" ;;
	esac
done
case "$UILANG" in
	de|en) ;;
	*) case "${LC_ALL:-${LC_MESSAGES:-$LANG}}" in de*) UILANG=de ;; *) UILANG=en ;; esac ;;
esac
L() { if [ "$UILANG" = de ]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

# Fortschritts-Marker ausgeben; bricht ab, wenn der Benutzer im
# Ausgabefenster "Abbrechen" bestaetigt hat (Flag-Datei $ABORTFLAG).
step() {
	if [ -n "$ABORTFLAG" ] && [ -e "$ABORTFLAG" ]; then
		echo "==> $(L 'ABGEBROCHEN auf Wunsch des Benutzers.' 'CANCELLED by the user.')"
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
		echo "$(L 'Choices-Datei nicht lesbar:' 'Choices file not readable:') $CHOICES" >&2
		exit 1
	fi
	# shellcheck disable=SC1090
	. "$CHOICES"          # setzt opt_*, CONFIG, DE, UILANG ...

	export DEBIAN_FRONTEND=noninteractive
	config="$CONFIG"

	pakete=""
	paketerec="digikam exiv2 imagemagick arctica-greeter-guest-session"
	# hw-probe nur fuer die (optionale) Hardware-Probe; wird danach wieder entfernt
	[ "$opt_hwprobe" = 1 ] && paketerec="$paketerec hw-probe edid-decode"
	remove=""
	service=""
	rep=""

	# --- Fastly-Repository ---------------------------------------------------
	step "# $(L 'Richte Paketquellen (Mirrors) ein ...' 'Setting up package sources (mirrors) ...')"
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
		echo "$SRC $(L 'nicht gefunden - Mirrors werden nicht eingetragen.' 'not found - mirrors are not added.')"
	fi

	step "# $(L 'Aktualisiere Paketlisten und installiere nala ...' 'Updating package lists and installing nala ...')"
	apt-get update
	# -o Dpkg::Use-Pty=0: dpkg ohne Pseudo-Terminal, sonst landen ~20 Fortschrittszeilen
	# ("Reading database ... x%") pro Aufruf im Log
	apt-get -y -o Dpkg::Use-Pty=0 install nala
	nala full-upgrade -y

	# --- KDE Connect --------------------------------------------------------
	if [ "$opt_kdeconnect" = 1 ]; then
		pakete="$pakete kdeconnect"
	fi

	# --- Thunderbird / Evolution -------------------------------------------
	step "# $(L 'Konfiguriere Mail-Client ...' 'Configuring the mail client ...')"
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
		step "# $(L 'Schreibe Standard-Konfigurationen in die Home-Verzeichnisse ...' 'Writing default configurations to the home folders ...')"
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
		step "# $(L 'Fuege Mesa-PPA (kisak) hinzu ...' 'Adding the Mesa PPA (kisak) ...')"
		add-apt-repository -y ppa:kisak/kisak-mesa
		pakete="$pakete mesa-vulkan-drivers mesa-vulkan-drivers:i386"
	fi

	# --- Vivaldi ------------------------------------------------------------
	if [ "$opt_vivaldi" = 1 ]; then
		step "# $(L 'Richte Vivaldi-Repository ein ...' 'Setting up the Vivaldi repository ...')"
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
	step "# $(L 'Richte Flathub ein ...' 'Setting up Flathub ...')"
	flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

	# --- RustDesk -----------------------------------------------------------
	step "# $(L 'Richte RustDesk-Paketquellen ein ...' 'Setting up RustDesk package sources ...')"
	# RustDesk aus ppa:jokergermany/ppa, OBS home:JokerGermany als Backup
	add-apt-repository -y ppa:jokergermany/ppa
	OBS="https://download.opensuse.org/repositories/home:/JokerGermany/xUbuntu_${UBUNTU_VERSION}"
	if curl -fsSL --retry 3 --retry-all-errors --connect-timeout 15 -o /dev/null "$OBS/Release"; then
		curl -fsSL "$OBS/Release.key" | gpg --dearmor | tee /usr/share/keyrings/jokergermany-obs.gpg >/dev/null
		echo "deb [signed-by=/usr/share/keyrings/jokergermany-obs.gpg] $OBS/ /" | tee /etc/apt/sources.list.d/jokergermany-obs.list
		# Bei gleicher Version das PPA bevorzugen
		printf 'Package: *\nPin: release o=LP-PPA-jokergermany\nPin-Priority: 600\n' | tee /etc/apt/preferences.d/jokergermany-ppa >/dev/null
	else
		obsrc=$?
		echo "OBS-Repo $OBS $(L 'nicht erreichbar' 'not reachable') (curl exit $obsrc) - $(L 'nur PPA wird genutzt.' 'using the PPA only.')"
	fi
	pakete="$pakete rustdesk"

	# --- Roger Router (Fritz!Box) ------------------------------------------
	if [ "$opt_roger" = 1 ]; then
		step "# $(L 'Installiere Roger Router ...' 'Installing Roger Router ...')"
		flatpak -y install flathub org.tabos.roger
	fi

	# --- Laptop / TLP -------------------------------------------------------
	if [ "$opt_laptop" = 1 ]; then
		step "# $(L 'Installiere TLP / TLPUI ...' 'Installing TLP / TLPUI ...')"
		# TLP kollidiert mit power-profiles-daemon (Mint-Standard); vorher entfernen,
		# sonst bricht nala die gesamte Paketliste ab. Ohne Laptop bleibt power-profiles-daemon.
		apt-get -o Dpkg::Use-Pty=0 purge -y power-profiles-daemon
		pakete="$pakete tlp tlp-rdw smartmontools ethtool"
		service="$service tlp.service"
		flatpak -y install flathub com.github.d4nj1.tlpui
	fi

	# --- Standard-Paketliste ------------------------------------------------
	pakete="$pakete synaptic krita krita-l10n ubuntu-restricted-extras pidgin nfs-common language-pack-kde-de libdvd-pkg smartmontools unoconv mediathekview python3-axolotl python3-gnupg language-pack-de fonts-symbola vlc libxvidcore4 libfaac0t64 gnupg2 lutris dayon kate konsole element-desktop qpwgraph kasts meld pavucontrol"
	remove="$remove casper"

	step "# $(L 'Entferne nicht benoetigte Pakete ...' 'Removing unneeded packages ...')"
	nala purge -y $remove

	# --- Fremd-Repositories -------------------------------------------------
	step "# $(L 'Richte Element- und Dayon-Repositories ein ...' 'Setting up the Element and Dayon repositories ...')"
	cd /root/ || cd /
	nala install -y wget apt-transport-https
	wget -O /usr/share/keyrings/element-io-archive-keyring.gpg https://packages.element.io/debian/element-io-archive-keyring.gpg
	echo "deb [signed-by=/usr/share/keyrings/element-io-archive-keyring.gpg] https://packages.element.io/debian/ default main" | tee /etc/apt/sources.list.d/element-io.list
	add-apt-repository -y ppa:regal/dayon

	IFS=" "
	for i in $rep; do
		add-apt-repository -y "$i"
	done

	step "# $(L 'Fuehre System-Upgrade durch ...' 'Running the system upgrade ...')"
	nala full-upgrade -y
	step "# $(L 'Installiere empfohlene Basis-Pakete ...' 'Installing recommended base packages ...')"
	# Microsoft-Schriften (ubuntu-restricted-extras): Lizenz vorab akzeptieren,
	# sonst scheitert ttf-mscorefonts-installer ohne Rueckfrage
	echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | debconf-set-selections
	nala install -y --no-install-recommends $paketerec
	step "# $(L 'Installiere ausgewaehlte Pakete (das kann dauern) ...' 'Installing the selected packages (this may take a while) ...')"
	nala install -y $pakete
	# nala laesst bereits installierte Pakete auf "automatisch installiert" stehen, auch wenn
	# sie ausdruecklich angefordert werden (apt markiert sie dann als manuell). Sonst entfernt
	# z. B. "nala purge hw-probe" am Ende smartmontools gleich mit.
	if [ -n "$paketerec$pakete" ]
	then
		auto=$(apt-mark showauto $paketerec $pakete)
		[ -n "$auto" ] && apt-mark manual $auto
	fi
	# mint-meta-codecs separat mit apt-get: es zieht libavcodec-extra, das libavcodec62
	# ersetzt. apt-get loest diesen Tausch auf, nala bricht daran die ganze Liste ab.
	env DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Use-Pty=0 install -y mint-meta-codecs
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
	step "# $(L 'Kopiere Anwendungsdateien ...' 'Copying application files ...')"
	cp "$config"/usr/share/applications/* /usr/share/applications/ 2>/dev/null
	cp "$config"/usr/share/icons/* /usr/share/icons/ 2>/dev/null
	cp "$config"/usr/local/bin/* /usr/local/bin/ 2>/dev/null

	update-alternatives --set x-terminal-emulator /usr/bin/konsole 2>/dev/null

	step "# $(L 'Konfiguriere libdvd-pkg ...' 'Configuring libdvd-pkg ...')"
	dpkg-reconfigure libdvd-pkg

	if [ -n "$service" ]; then
		systemctl enable $service
	fi
	nala install --fix-broken -y

	# --- Auto-Update --------------------------------------------------------
	step "# $(L 'Aktiviere automatische Updates ...' 'Enabling automatic updates ...')"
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
		step "# $(L 'Fuehre anonyme Hardware-Probe durch ...' 'Running the anonymous hardware probe ...')"
		hw-probe -all -upload
		nala purge -y hw-probe edid-decode
	fi

	step "# $(L 'Root-Phase abgeschlossen.' 'Root phase finished.')"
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
	echo "$(L 'Dieses Skript benoetigt eine grafische Sitzung (kein DISPLAY gefunden).' 'This script needs a graphical session (no DISPLAY found).')" >&2
	exit 1
fi

if ! command -v zenity >/dev/null 2>&1; then
	if command -v pkexec >/dev/null 2>&1; then
		pkexec apt-get install -y zenity || {
			echo "$(L 'zenity konnte nicht installiert werden.' 'zenity could not be installed.')" >&2
			exit 1
		}
	else
		echo "$(L 'Weder zenity noch pkexec vorhanden - Abbruch.' 'Neither zenity nor pkexec available - aborting.')" >&2
		exit 1
	fi
fi

if ! command -v pkexec >/dev/null 2>&1; then
	zenity --error --title="$(L 'Fehlende Abhaengigkeit' 'Missing dependency')" \
		--text="$(L "pkexec (Polkit) wird benoetigt, ist aber nicht installiert.\nBitte 'policykit-1' installieren." "pkexec (Polkit) is required but not installed.\nPlease install 'policykit-1'.")"
	exit 1
fi

# --- Sprache / Pfade --------------------------------------------------------
# DE = Systemsprache (fuer die Beschriftung der Nemo-Aktionen, passend zum
# Nemo-Menue); die Sprache dieser Oberflaeche steuert UILANG (siehe oben).
if grep -q de_ <<< "$LANG"; then DE=1; else DE=0; fi
SCRIPTDIR="$(dirname "$SELF")"
CONFIG="$SCRIPTDIR/download"
INVOKING_USER="$(id -un)"

if [ ! -d "$CONFIG" ]; then
	zenity --error --title="$(L 'Konfigurationsordner fehlt' 'Configuration folder missing')" \
		--text="$(L "Der Ordner 'download' wurde neben dem Skript nicht gefunden:" "The folder 'download' was not found next to the script:")\n$CONFIG\n\n$(L "Bitte das komplette Repository (inkl. 'download') entpacken." "Please extract the complete repository (including 'download').")"
	exit 1
fi

# --- Begruessung ------------------------------------------------------------
zenity --info --title="Linux Mint 27 Post-Installation" \
	--width=460 \
	--text="$(L 'Willkommen!\n\nDieses Skript richtet ein frisch installiertes Linux Mint 27 (Adrien) ein.\n\nGleich waehlst du die gewuenschten Komponenten aus. Anschliessend wird einmalig das Administrator-Passwort abgefragt (pkexec), und die Installation laeuft in einem Fortschrittsfenster.' 'Welcome!\n\nThis script sets up a freshly installed Linux Mint 27 (Adrien).\n\nNext you choose the components you want. Then the administrator password is requested once (pkexec), and the installation runs in a progress window.')" || exit 0

# --- Versionspruefung -------------------------------------------------------
. /etc/os-release
if [ "$VERSION_CODENAME" != "adrien" ]; then
	zenity --question --title="$(L 'Warnung: Andere Version' 'Warning: different version')" \
		--width=420 \
		--text="$(L 'Du benutzt offenbar kein Linux Mint 27 (Adrien).\n\nTrotzdem fortfahren?' 'You do not seem to be using Linux Mint 27 (Adrien).\n\nContinue anyway?')" || exit 0
fi

# --- Komponenten-Auswahl ----------------------------------------------------
has() { case "|$1|" in *"|$2|"*) return 0;; *) return 1;; esac; }

# Laptop erkennen: eingebauter Akku (scope != Device schliesst Maus-/Headset-Akkus
# aus) oder ein tragbares Gehaeuse laut DMI (8 Portable, 9 Laptop, 10 Notebook,
# 11 Hand Held, 14 Sub Notebook, 30 Tablet, 31 Convertible, 32 Detachable).
ist_laptop() {
	local ps
	for ps in /sys/class/power_supply/*; do
		[ "$(cat "$ps/type" 2>/dev/null)" = Battery ] || continue
		[ "$(cat "$ps/scope" 2>/dev/null)" = Device ] && continue
		return 0
	done
	case "$(cat /sys/class/dmi/id/chassis_type 2>/dev/null)" in
		8|9|10|11|14|30|31|32) return 0;;
	esac
	return 1
}
if ist_laptop; then
	LAPTOP_ERKANNT=1; LAPTOP_DEFAULT=TRUE
	LAPTOP_HINWEIS="$(L '(Laptop erkannt)' '(laptop detected)')"
else
	LAPTOP_ERKANNT=0; LAPTOP_DEFAULT=FALSE
	LAPTOP_HINWEIS="$(L '(kein Laptop erkannt)' '(no laptop detected)')"
fi

SEL=$(zenity --list --checklist \
	--title="$(L 'Komponenten auswaehlen' 'Select components')" \
	--width=640 --height=560 \
	--text="$(L 'Waehle aus, was installiert/konfiguriert werden soll:' 'Choose what should be installed/configured:')" \
	--column="$(L 'Aktiv' 'Active')" --column="$(L 'Kennung' 'ID')" --column="$(L 'Beschreibung' 'Description')" \
	--hide-column=2 --print-column=2 --separator="|" \
	TRUE  writeconfigs     "$(L 'Standard-Konfigurationsdateien in die Home-Verzeichnisse schreiben' 'Write the default configuration files to the home folders')" \
	FALSE kdeconnect       "$(L 'KDE Connect (Zugriff von/auf das Handy)' 'KDE Connect (access from/to your phone)')" \
	FALSE thunderbird      "$(L 'Thunderbird statt Evolution als Mail-Client verwenden' 'Use Thunderbird instead of Evolution as mail client')" \
	FALSE nextcloud        "$(L 'Nextcloud Desktop Client (+ Nemo-Integration)' 'Nextcloud desktop client (+ Nemo integration)')" \
	FALSE hplip            "$(L 'HP-Drucker: Fuellstand abfragen (hplip-gui)' 'HP printers: check ink/toner levels (hplip-gui)')" \
	FALSE mangohud         "$(L 'MangoHud (FPS-/Performance-Overlay)' 'MangoHud (FPS/performance overlay)')" \
	FALSE gaming           "$(L 'Gaming auf AMD/Intel (aktuelle Mesa-Treiber, kisak-PPA)' 'Gaming on AMD/Intel (current Mesa drivers, kisak PPA)')" \
	FALSE vivaldi          "$(L 'Vivaldi Browser (Chromium-basiert)' 'Vivaldi browser (Chromium-based)')" \
	FALSE gajim            "Gajim (XMPP)" \
	FALSE gajim_autostart  "$(L 'Gajim fuer alle Nutzer automatisch starten' 'Start Gajim automatically for all users')" \
	FALSE roger            "$(L 'Roger Router (Fritz!Box, ehem. ffgtk)' 'Roger Router (Fritz!Box, formerly ffgtk)')" \
	FALSE regenschirm      "$(L 'Regenschirm (Wetter-App mit DWD-Daten, unsigniertes Flatpak-Repo)' 'Regenschirm (weather app using DWD data, unsigned Flatpak repo)')" \
	$LAPTOP_DEFAULT laptop "$(L 'Laptop: Akkulaufzeit erhoehen (TLP + TLPUI)' 'Laptop: improve battery life (TLP + TLPUI)') $LAPTOP_HINWEIS" \
	TRUE  hwprobe          "$(L 'Am Ende anonyme Hardware-Probe an linux-hardware.org senden' 'At the end, send an anonymous hardware probe to linux-hardware.org')")

# Abbruch (Cancel) -> beenden
[ $? -ne 0 ] && exit 0

opt_writeconfigs=0; opt_kdeconnect=0; opt_thunderbird=0; opt_nextcloud=0
opt_hplip=0; opt_mangohud=0; opt_gaming=0; opt_vivaldi=0; opt_gajim=0
opt_gajim_autostart=0; opt_roger=0; opt_regenschirm=0; opt_laptop=0; opt_hwprobe=0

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
has "$SEL" regenschirm     && opt_regenschirm=1
has "$SEL" laptop          && opt_laptop=1
has "$SEL" hwprobe         && opt_hwprobe=1

# TLP ersetzt power-profiles-daemon; ohne erkannten Laptop lieber nachfragen.
if [ "$opt_laptop" = 1 ] && [ "$LAPTOP_ERKANNT" = 0 ]; then
	zenity --question --width=460 --title="$(L 'Kein Laptop erkannt' 'No laptop detected')" \
		--ok-label="$(L 'Trotzdem installieren' 'Install anyway')" --cancel-label="$(L 'TLP weglassen' 'Skip TLP')" \
		--text="$(L 'Du hast "Laptop: Akkulaufzeit erhoehen" gewaehlt, aber es wurde weder ein Akku noch ein Laptop-Gehaeuse erkannt.\n\nTLP ersetzt power-profiles-daemon und ist nur auf Laptops sinnvoll. Trotzdem installieren?' 'You selected "Laptop: improve battery life", but neither a battery nor a laptop chassis was detected.\n\nTLP replaces power-profiles-daemon and is only useful on laptops. Install anyway?')" \
		|| opt_laptop=0
fi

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
	[ -e "$HOME/.config/nemo/actions-tree.json" ] && OWLIST+=(FALSE ow_nemo  "$(L 'Nemo-Aktionen' 'Nemo actions') (~/.config/nemo/actions-tree.json)")
	spices_unveraendert "$HOME/.config/cinnamon/spices" || OWLIST+=(FALSE ow_cinnamon "$(L 'Cinnamon-Spices (Applet-Einstellungen)' 'Cinnamon spices (applet settings)') (~/.config/cinnamon/spices)")
	if [ ${#OWLIST[@]} -gt 0 ]; then
		OW=$(zenity --list --checklist \
			--title="$(L 'Vorhandene Konfigurationen ueberschreiben?' 'Overwrite existing configurations?')" \
			--width=600 --height=420 \
			--text="$(L 'Diese Konfigurationen existieren bereits.\nWelche duerfen ueberschrieben werden?\n(Nicht angehakt = vorhandene bleiben erhalten)' 'These configurations already exist.\nWhich ones may be overwritten?\n(Not ticked = the existing ones are kept)')" \
			--column="$(L 'Ueberschreiben' 'Overwrite')" --column="$(L 'Kennung' 'ID')" --column="$(L 'Beschreibung' 'Description')" \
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
	LAYOUT=$(python3 "$CONFIG/layout/layout-auswahl.py" "$CONFIG/layout" ubuntumate "$UILANG")
	lrc=$?
	[ "$lrc" -eq 1 ] && exit 0
	if [ "$lrc" -ne 0 ]; then
		for bild in "$CONFIG/layout/ubuntumate.png" "$CONFIG/layout/windows.png"; do
			[ -f "$bild" ] && xdg-open "$bild" >/dev/null 2>&1 &
		done
		LAYOUT=$(zenity --list --radiolist --width=760 --height=300 \
			--title="$(L 'Aussehen waehlen' 'Choose layout')" \
			--text="$(L 'Welches Aussehen soll Cinnamon bekommen?\n(Die Vorschaubilder wurden in der Bildanzeige geoeffnet.)' 'Which layout should Cinnamon use?\n(The preview images were opened in the image viewer.)')" \
			--column="" --column="$(L 'Kennung' 'ID')" --column="$(L 'Aussehen' 'Layout')" --column="$(L 'Was ist anders?' 'What is different?')" \
			--hide-column=2 --print-column=2 \
			TRUE  ubuntumate "Ubuntu MATE" "$(L 'Zwei Leisten: oben Startmenue, Starter, Infobereich, Uhr; unten Fensterliste und Arbeitsflaechen.' 'Two panels: top with start menu, launchers, system tray, clock; bottom with window list and workspaces.')" \
			FALSE windows    "Windows"     "$(L 'Eine Leiste unten wie die Windows-Taskleiste: links Startmenue, daneben offene Fenster, rechts Infobereich und Uhr.' 'One panel at the bottom like the Windows taskbar: start menu on the left, open windows next to it, system tray and clock on the right.')")
		[ $? -ne 0 ] && exit 0
	fi
	[ "$LAYOUT" = windows ] && opt_layout=windows
fi

CHOICES="$(mktemp --tmpdir mint-setup-choices.XXXXXX)"
LOG="$HOME/mint27-installation-$(date +%Y-%m-%d_%H-%M-%S).txt"

{
	echo "CONFIG=$(printf '%q' "$CONFIG")"
	echo "DE=$DE"
	echo "UILANG=$UILANG"
	for v in opt_writeconfigs opt_kdeconnect opt_thunderbird opt_nextcloud \
		opt_hplip opt_mangohud opt_gaming opt_vivaldi opt_gajim \
		opt_gajim_autostart opt_roger opt_regenschirm opt_laptop opt_hwprobe \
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
	step "# $(L 'Uebernehme Cinnamon-/Nemo-Einstellungen ...' 'Applying Cinnamon/Nemo settings ...')"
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

	step "# $(L 'Setze Terminal, Theme, Tastenkuerzel ...' 'Setting terminal, theme and keyboard shortcuts ...')"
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
	if [ "$opt_regenschirm" = 1 ]; then
		step "# $(L 'Installiere Regenschirm ...' 'Installing Regenschirm ...')"
		# Bewusst als Benutzer (--user): Das Repo ist nicht GPG-signiert. Systemweit
		# installiert, liesse es sich ohne root nicht aktualisieren ("Can't pull from
		# untrusted non-gpg verified remote").
		flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
		flatpak remote-add --user --if-not-exists --no-gpg-verify regenschirm https://bartkrauler.github.io/Regenschirm/repo/
		flatpak install --user -y regenschirm io.github.bartkrauler.Regenschirm \
			|| echo "$(L 'WARNUNG: Regenschirm konnte nicht installiert werden.' 'WARNING: Regenschirm could not be installed.')"
	fi
	step "# $(L 'Benutzer-Einstellungen abgeschlossen.' 'User settings finished.')"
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
	# Gewaehlte Optionen protokollieren, damit sich ein Lauf spaeter nachvollziehen laesst
	echo "==> $(L 'Gewaehlte Optionen:' 'Selected options:') $(grep -E '^opt_' "$CHOICES" | tr '\n' ' ')"
	echo "==> $(L 'Laptop erkannt:' 'Laptop detected:') $LAPTOP_ERKANNT ($(L 'Gehaeusetyp' 'chassis type') $(cat /sys/class/dmi/id/chassis_type 2>/dev/null || echo '?'))"
	echo "==> $(L 'Warte auf Administrator-Passwort (pkexec) ...' 'Waiting for the administrator password (pkexec) ...')"
	pkexec bash "$SELF" --root-phase "$CHOICES" 2>&1
	rc=$?
	echo "$rc" > "$RCFILE"
	if [ "$rc" -eq 0 ]; then
		( user_phase ) 2>&1
		urc=$?
		[ "$urc" -ne 0 ] && echo "$urc" > "$RCFILE"
		echo
		echo "==> $(L 'FERTIG. Dieses Fenster kann mit OK geschlossen werden.' 'DONE. You can close this window with OK.')"
	else
		echo
		echo "==> $(L 'Root-Phase endete mit Code' 'Root phase ended with code') $rc. $(L 'Siehe Ausgabe oben.' 'See the output above.')"
	fi
} 2>&1 | sed -u -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r/\n/g' -e 's/^# /==> /' > "$LOG" &
WORKPID=$!

# Ausgabefenster; wird es geschlossen, solange die Installation laeuft,
# fragt das Skript nach und oeffnet es sonst erneut.
while :; do
	tail -n +1 -f --pid="$WORKPID" "$LOG" 2>/dev/null \
	  | zenity --text-info --auto-scroll \
		--title="$(L 'Installation laeuft – Terminalausgabe' 'Installation running – terminal output')" \
		--width=900 --height=600 \
		--font="Monospace 9"
	kill -0 "$WORKPID" 2>/dev/null || break
	if zenity --question --width=480 --title="$(L 'Installation abbrechen?' 'Cancel installation?')" \
		--ok-label="$(L 'Abbrechen' 'Cancel')" --cancel-label="$(L 'Weiter anzeigen' 'Keep showing')" \
		--text="$(L 'Die Installation laeuft noch.\n\nBei Abbruch stoppt sie nach dem aktuellen Schritt. Ein gerade laufender Paketvorgang wird noch zu Ende gefuehrt, damit das System nicht halb installiert zurueckbleibt.' 'The installation is still running.\n\nIf you cancel, it stops after the current step. A package operation that is already running is finished first, so the system is not left half installed.')"; then
		touch "$ABORTFLAG"
	fi
done
wait "$WORKPID"

RC="$(cat "$RCFILE" 2>/dev/null)"
RC="${RC:-1}"

# --- Abschluss --------------------------------------------------------------
if [ "$RC" -eq 126 ]; then
	zenity --warning --width=420 --title="$(L 'Abgebrochen' 'Cancelled')" \
		--text="$(L 'Die Passwortabfrage wurde abgebrochen.\nEs wurde nichts veraendert.' 'The password prompt was cancelled.\nNothing was changed.')"
	exit 0
fi
if [ "$RC" -eq 130 ]; then
	zenity --warning --width=480 --title="$(L 'Abgebrochen' 'Cancelled')" \
		--text="$(L 'Die Installation wurde auf Wunsch abgebrochen.\n\nBereits erledigte Schritte bleiben bestehen. Das Log liegt unter:' 'The installation was cancelled as requested.\n\nSteps already completed remain in place. The log is at:')\n$LOG"
	exit 130
fi
if [ "$RC" -ne 0 ]; then
	zenity --error --width=520 \
		--title="$(L 'Fehler waehrend der Installation' 'Error during installation')" \
		--text="$(L 'Die privilegierte Installationsphase endete mit Fehlercode' 'The privileged installation phase ended with error code') $RC.\n\n$(L 'Das vollstaendige Log liegt unter:' 'The complete log is at:')\n$LOG"
	exit "$RC"
fi

zenity --info --width=460 \
	--title="$(L 'Fertig' 'Done')" \
	--text="$(L 'Die Installation ist abgeschlossen.\n\nEin Neustart wird empfohlen, damit alle Einstellungen (Theme, Cinnamon, Auto-Updates) wirksam werden.' 'The installation is complete.\n\nA restart is recommended so that all settings (theme, Cinnamon, automatic updates) take effect.')\n\nLog: $LOG"

exit 0
