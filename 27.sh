#!/bin/bash
# Sprache der Ausgaben: --lang de|en, sonst UILANG aus der Umgebung,
# sonst Systemsprache (de_* = Deutsch, alles andere Englisch).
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
export UILANG
L() { if [ "$UILANG" = de ]; then printf '%s' "$1"; else printf '%s' "$2"; fi; }

# Das Skript braucht ein Terminal (Fragen per read, sudo-Passwort).
# Per Doppelklick ohne Terminal gestartet -> in einem Terminal neu starten.
if [ ! -t 0 ]
then
	for term in x-terminal-emulator gnome-terminal xfce4-terminal mate-terminal konsole
	do
		command -v $term >/dev/null 2>&1 && exec $term -e bash "$(readlink -f "$0")" "$@"
	done
	echo "$(L 'Bitte das Skript in einem Terminal starten: ./27.sh' 'Please run the script in a terminal: ./27.sh')" >&2
	exit 1
fi
# sudo-Passwort einmal vorab abfragen, solange Ein-/Ausgabe noch direkt am
# Terminal haengen; danach bleibt es durch den Hintergrund-Refresh gueltig.
sudo -v || exit 1
( while kill -0 $$ 2>/dev/null; do sudo -n -v 2>/dev/null; sleep 50; done ) &

# Gesamte Terminalausgabe zusaetzlich als Textdatei im Home-Verzeichnis speichern
# (ANSI-Farbcodes entfernt, \r von Fortschrittsbalken als Zeilenumbruch)
LOG="$HOME/mint27-installation-$(date +%Y-%m-%d_%H-%M-%S).txt"
exec > >(tee >(sed -u -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r/\n/g' >> "$LOG")) 2>&1
echo "$(L 'Terminalausgabe wird gespeichert in:' 'Terminal output is saved to:') $LOG"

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
#(awk '{ print $2 }' /var/log/installer/media-info )
rep=""
# Codenamen aus /etc/os-release (Mint 27: adrien / Ubuntu 26.04: resolute)
. /etc/os-release
MINT_CODENAME="${VERSION_CODENAME:-adrien}"
UBUNTU_CODENAME="${UBUNTU_CODENAME:-resolute}"
UBUNTU_VERSION="$(. /etc/upstream-release/lsb-release 2>/dev/null; echo "${DISTRIB_RELEASE:-26.04}")"
pakete=""
service="" #be careful not fully implemented now!
remove=""   

# Add fastly repository
SRC=/etc/apt/sources.list.d/official-package-repositories.sources
MINTM="https://ftp-stud.hs-esslingen.de/pub/Mirrors/packages.linuxmint.com http://ftp.rz.uni-frankfurt.de/pub/mirrors/linux-mint/packages"
UBUM="http://ftp.uni-mainz.de/ubuntu http://ftp-stud.hs-esslingen.de/ubuntu http://ftp.rrzn.uni-hannover.de/pub/mirror/linux/ubuntu"
if [ -f $SRC ]
then
	# Mint 27: deb822-Format, zusaetzliche Mirrors in die URIs-Zeile (mintsources kann die Datei neu schreiben)
	grep -q fastly.linuxmint.io $SRC || sudo sed -i 's|^URIs: http://packages.linuxmint.com$|URIs: http://fastly.linuxmint.io http://packages.linuxmint.com|' $SRC
	if grep -q Europe/Berlin /etc/timezone
	then
		grep -q ftp.rz.uni-frankfurt.de $SRC || sudo sed -i "s|^URIs: \(.*\)http://packages.linuxmint.com$|URIs: \1$MINTM http://packages.linuxmint.com|" $SRC
		grep -q ftp.uni-mainz.de $SRC || sudo sed -i "s|^URIs: http://archive.ubuntu.com/ubuntu$|URIs: $UBUM http://archive.ubuntu.com/ubuntu|" $SRC
	fi
else
	echo "$SRC $(L 'nicht gefunden - Mirrors werden nicht eingetragen.' 'not found - mirrors are not added.')"
fi
sudo apt-get update
# -o Dpkg::Use-Pty=0: dpkg ohne Pseudo-Terminal, sonst landen ~20 Fortschrittszeilen
# ("Reading database ... x%") pro Aufruf im Log
sudo apt -y -o Dpkg::Use-Pty=0 install nala
#sudo nala fetch
sudo nala full-upgrade -y

export DEBIAN_FRONTEND=noninteractive
if [ "$MINT_CODENAME" != "adrien" ]
then 
	read -p "$(L 'Du benutzt kein Linux Mint der Version 27 (Adrien)! Wenn du das Skript trotzdem fortsetzen möchtest, drücke j!' 'You are not using Linux Mint 27 (Adrien)! If you want to continue anyway, press y!')"
	echo    # (optional) move to a new line
	if [[ ! $REPLY =~ ^[JjYy]$ ]]
	then
    		exit 1
	fi
fi
if [ $(uname -m) = x86_64 ]
then
	Bit=64
elif [ $(uname -m) = i686 ]
then
	Bit=32
else
	echo "$(L 'Konnte weder eine 32-Bit- noch eine 64-Bit-Version vorfinden!' 'Could find neither a 32-bit nor a 64-bit system!')"
	echo "$(L 'Breche ab!' 'Aborting!')"
	exit 1
fi

#Config-Daten
verzeichnis=$(pwd)
config=$(pwd)/download

read -p "$(L 'Soll das Programm KDE Connect (Zugriff von und aufs Handy) installiert werden? Dann drücke j!' 'Do you want to install KDE Connect (access from and to your phone)? Then press y!')"
#echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	pakete=`echo "$pakete kdeconnect"`
	if [ -f "/usr/bin/cinnamon" ] 
	then
		cinnamon_kdeconnect=true
	fi
fi

read -p "$(L 'Soll statt Evolution Thunderbird genutzt werden? Dann drücke j!' 'Do you want to use Thunderbird instead of Evolution? Then press y!')"
if [[ ! $REPLY =~ ^[JjYy]$ ]]
then
	pakete=`echo "$pakete evolution"`
	remove=`echo "$remove thunderbird*"`
	sudo sed -i 's/^.*x-scheme-handler\/mailto=thunderbird.desktop.*$/x-scheme-handler\/mailto=org.gnome.Evolution.desktop/' /etc/xdg/mimeapps.list 
	sudo sed -i 's/^.*"thunderbird.desktop",.*$/"org.gnome.Evolution.desktop",/' $config/.config/cinnamon/spices/panel-launchers@cinnamon.org/18.json
else
	if grep "thunderbird" /etc/xdg/mimeapps.list 
	then
	sudo sed -i 's/^.*x-scheme-handler\/mailto=thunderbird.desktop.*$/x-scheme-handler\/mailto=org.gnome.Evolution.desktop/' /etc/xdg/mimeapps.list 
	sudo sed -i 's/^.*"org.gnome.Evolution.desktop",.*$/"thunderbird.desktop",/' $config/.config/cinnamon/spices/panel-launchers@cinnamon.org/18.json
	fi
fi
	sudo mkdir -p /etc/xdg/
	sudo cp -rf $config/etc/xdg/mimeapps.list  /etc/xdg/mimeapps.list 

#Kopiere bei Bedarf Firefox, Chromium und gajim Einstellungen
read -p "$(L 'Sollen Standard-Konfigurationsdateien ins Home-Verzeichnis geschrieben werden? Dann drücke j!' 'Do you want to write the default configuration files to the home folder? Then press y!')"
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	
for i in $(ls /home); do
if [ $i != "lost+found" ]		
then
	# Ueberschreib-Antworten gelten nur fuer diesen Benutzer
	overwriteNemo=false; overwriteGajim=false; overwriteChrome=false; overwriteVivaldi=false
    #dayon
    sudo mkdir -p /home/$i/.dayon
	sudo cp -rf $config/.dayon /home/$i
	#Add Remotely, hide Dayon Assistant and Matrix - Avoiding confusion with Dayon Assisted and Element Desktop
	sudo mkdir -p /home/$i/.local/share/applications
	sudo cp -f $config/.local/share/applications/* /home/$i/.local/share/applications/
	
	if [ ! -f /home/$i/.config/Element/config.json ] 
	then
		sudo mkdir -p /home/$i/.config/Element
		sudo cp -f $config/.config/Element/config.json /home/$i/.config/Element/
	fi	
	
	#kdeconnect-cinnamon
	if [ "$cinnamon_kdeconnect" == true ]
	then
		if [ ! -d /home/$i/.config/cinnamon/spices/kdecapplet@joejoetv ] 
		then
			sudo mkdir -p /home/$i/.config/cinnamon/spices/
			sudo cp -rf $config/.config/cinnamon/spices/kdecapplet@joejoetv /home/$i/.config/cinnamon/spices/
		fi
		if [ ! -d /home/$i/.local/share/cinnamon/applets/kdecapplet@joejoetv ] 
		then
			sudo mkdir -p /home/$i/.local/share/cinnamon/applets/
			sudo cp -rf $config/.local/share/cinnamon/applets/kdecapplet@joejoetv /home/$i/.local/share/cinnamon/applets/
		fi
	fi
	#nemo-actions
	declare file=/home/$i/.config/nemo/actions-tree.json
	if [ -f $file ] 
	then
		read -p "$(L 'Die Datei .config/nemo/actions-tree.json existiert schon, soll sie überschrieben werden? Dann drücke j!' 'The file .config/nemo/actions-tree.json already exists, do you want to overwrite it? Then press y!')"
	#	echo    # (optional) move to a new line
		if [[ ! $REPLY =~ ^[JjYy]$ ]]
		then
			echo "$(L 'kopiere .config/nemo/actions-tree.json nicht' 'not copying .config/nemo/actions-tree.json')"
		else
		    overwriteNemo=true
		    sudo rm -f $file
		fi
	fi
	if [ ! -f $file ] || [ "$overwriteNemo" == true ]
	then
		#echo $dir
		sudo mkdir -p /home/$i/.config/nemo/
		sudo cp -f $config/.config/nemo/actions-tree.json /home/$i/.config/nemo/
		if ! grep -q de_ <<< "$LANG"
		then
			sed -i -e 's/Senden an/send to/g' /home/$i/.config/nemo/actions-tree.json
		fi
	fi	
	sudo cp -rf $config/.local/share/nemo/actions/* /home/$i/.local/share/nemo/actions/
	
	#gajim
	declare dir=/home/$i/.config/gajim
	if [ -d $dir ] 
	then
		read -p "$(L "Das Verzeichnis .config/gajim existiert schon, soll es überschrieben werden? Dann drücke j!" "The folder .config/gajim already exists, do you want to overwrite it? Then press y!")"
	#	echo    # (optional) move to a new line
		if [[ ! $REPLY =~ ^[JjYy]$ ]]
		then
			echo "$(L 'kopiere gajim nicht' 'not copying gajim')"
		else
		    overwriteGajim=true
		    sudo rm -rf /home/$i/.config/gajim
		fi
	fi
	if [ ! -d $dir ] || [ "$overwriteGajim" == true ]
	then
		#echo $dir
		sudo mkdir -p /home/$i/.config
		sudo cp -rf $config/.config/gajim /home/$i/.config								 
	fi		
	
	#Google Chrome
	declare dir=/home/$i/.config/google-chrome
	if [ -d $dir ] 
	then
		read -p "$(L "Das Verzeichnis .config/google-chrome existiert schon, soll es überschrieben werden? Dann drücke j!" "The folder .config/google-chrome already exists, do you want to overwrite it? Then press y!")"
	#	echo    # (optional) move to a new line
		if [[ ! $REPLY =~ ^[JjYy]$ ]]
		then
			echo "$(L 'kopiere Google Chrome nicht' 'not copying Google Chrome')"
		else
		    overwriteChrome=true
		    sudo rm -rf /home/$i/.config/google-chrome
		fi
	fi
	if [ ! -d $dir ] || [ "$overwriteChrome" == true ]
	then
		#echo $dir
		sudo mkdir -p /home/$i/.config
		sudo cp -rf $config/.config/google-chrome /home/$i/.config								 
	fi		
	
	#Vivaldi
	declare dir=/home/$i/.config/vivaldi
	if [ -d $dir ] 
	then
		read -p "$(L "Das Verzeichnis .config/vivaldi existiert schon, soll es überschrieben werden? Dann drücke j!" "The folder .config/vivaldi already exists, do you want to overwrite it? Then press y!")"
	#	echo    # (optional) move to a new line
		if [[ ! $REPLY =~ ^[JjYy]$ ]]
		then
			echo "$(L 'kopiere Vivaldi nicht' 'not copying Vivaldi')"
		else
		    overwriteVivaldi=true
		    sudo rm -rf /home/$i/.config/vivaldi
		fi
	fi
	if [ ! -d $dir ] || [ "$overwriteVivaldi" == true ]
	then
		#echo $dir
		sudo mkdir -p /home/$i/.config
		sudo cp -rf $config/.config/vivaldi /home/$i/.config								 
	fi	
	
	#firefox: aeltere Profile liegen in ~/.mozilla, neue Firefox-Versionen (Mint 27)
	#legen sie nach XDG in ~/.config/mozilla an. Firefox nimmt ~/.mozilla, wenn vorhanden.
	ffziel=/home/$i/.mozilla
	if [ ! -d /home/$i/.mozilla ] && [ -d /home/$i/.config/mozilla ]
	then
		ffziel=/home/$i/.config/mozilla
	fi
	overwriteFirefox=false
	if [ -d $ffziel ]
	then
		read -p "$(L "Das Firefox-Profil ($ffziel) existiert schon, soll es überschrieben werden? Dann drücke j!" "The Firefox profile ($ffziel) already exists, do you want to overwrite it? Then press y!")"
		echo    # (optional) move to a new line
		if [[ ! $REPLY =~ ^[JjYy]$ ]]
		then
			echo "$(L 'kopiere Firefox nicht' 'not copying Firefox')"
		else
		    overwriteFirefox=true
		    sudo rm -rf $ffziel
		fi
	fi
	if [ ! -d $ffziel ] || [ "$overwriteFirefox" == true ]
	then
		sudo mkdir -p $ffziel
		sudo cp -rf $config/.mozilla/. $ffziel/
	fi
	#autostart
	#sudo mkdir -p /home/$i/.config/autostart/
	#sudo cp -rf $config/.config/autostart/* /home/$i/.config/autostart/
		
	#cinnamon download
	if [ ! -d /home/$i/.local/share/cinnamon/applets/CinnVIIStarkMenu@NikoKrause ]
	then
		#echo $dir
		sudo mkdir -p /home/$i/.local/share/cinnamon/applets/
		sudo cp -rf $config/.local/share/cinnamon/applets/CinnVIIStarkMenu@NikoKrause /home/$i/.local/share/cinnamon/applets/ 
	fi	
	if [ ! -d /home/$i/.local/share/cinnamon/extensions/cinnamon-maximus@fmete ]
	then
		#echo $dir
		sudo mkdir -p /home/$i/.local/share/cinnamon/extensions/
		sudo cp -rf $config/.local/share/cinnamon/extensions/cinnamon-maximus@fmete /home/$i/.local/share/cinnamon/extensions/ 
	fi	
	sudo chown -R $i:$i /home/$i	
	fi
	done
	#cinnamon config
    declare dir=~/.config/cinnamon/spices
	if spices_unveraendert $dir
	then
		spicesFrisch=true
	else
		read -p "$(L "Das Verzeichnis .config/cinnamon/spices existiert schon, soll es überschrieben werden? Dann drücke j!" "The folder .config/cinnamon/spices already exists, do you want to overwrite it? Then press y!")"
	#	echo    # (optional) move to a new line
		if [[ ! $REPLY =~ ^[JjYy]$ ]]
		then
			echo "$(L 'kopiere .config/cinnamon/spices nicht' 'not copying .config/cinnamon/spices')"
		else
		    overwriteCinnamon=true
		    rm -rf $dir
		fi
	fi
	if [ "$spicesFrisch" == true ] || [ "$overwriteCinnamon" == true ]
	then
		#echo $dir
		rm -rf $dir
		mkdir -p $dir
		cp -rf $config/.config/cinnamon/spices/* ~/.config/cinnamon/spices/
		# Aussehen waehlen: im grafischen Dialog mit Vorschaubildern,
		# ohne Display (oder bei Fehler) im Terminal
		layout=""
		auswahl=$(python3 $config/layout/layout-auswahl.py $config/layout ubuntumate $UILANG 2>/dev/null)
		case $? in
			0) [ "$auswahl" = windows ] && layout=2 || layout=1 ;;
			1) layout=1; echo "$(L 'Auswahl abgebrochen - verwende Ubuntu MATE' 'Selection cancelled - using Ubuntu MATE')" ;;
		esac
		if [ -z "$layout" ]
		then
			echo
			echo "$(L 'Welches Aussehen soll Cinnamon bekommen? (Vorschaubilder:' 'Which layout should Cinnamon use? (preview images:') $config/layout/)"
			echo "$(L ' 1) Ubuntu MATE: zwei Leisten. Oben Startmenü, Programmstarter, Infobereich und Uhr;' ' 1) Ubuntu MATE: two panels. Top: start menu, launchers, system tray and clock;')"
			echo "$(L '    unten Fensterliste und Arbeitsflächen-Umschalter.' '    bottom: window list and workspace switcher.')"
			echo "$(L ' 2) Windows:     eine Leiste unten wie die Windows-Taskleiste: links Startmenü,' ' 2) Windows:     one panel at the bottom like the Windows taskbar: start menu on the left,')"
			echo "$(L '    daneben die offenen Fenster, rechts Infobereich und Uhr.' '    open windows next to it, system tray and clock on the right.')"
			read -p "$(L 'Bitte 1 oder 2 eingeben (Standard 1): ' 'Please enter 1 or 2 (default 1): ')" layout
		fi
		if [ "$layout" = 2 ]
		then
			dconf load /org/cinnamon/ < $config/dconf/cinnamon-stock.conf
		else
			dconf load /org/cinnamon/ < $config/dconf/cinnamon-ubuntumate.conf
		fi
		dconf write /org/cinnamon/enabled-extensions "['cinnamon-maximus@fmete']"
	fi	
fi

#Nextcloud Desktop Client
read -p "$(L 'Soll der Nextcloud Desktop Client installiert werden? Dann drücke j!' 'Do you want to install the Nextcloud desktop client? Then press y!')"
echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	pakete=`echo "$pakete nextcloud-desktop nemo-nextcloud"`
fi

#HP-lip gui
read -p "$(L 'Möchtest du den Tinten- oder Tonerstand eines HP-Druckers abfragen können? Dann drücke j!' 'Do you want to check the ink or toner levels of an HP printer? Then press y!')"
echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	pakete=`echo "$pakete hplip-gui"`
fi

#MangoHud
read -p "$(L 'Möchtest du MangoHud installieren? Dann drücke j!' 'Do you want to install MangoHud? Then press y!')"
echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	pakete=`echo "$pakete mangohud"`
fi

#Gaming on AMD/Intel
read -p "$(L 'Möchtest du Spiele spielen und hast eine AMD-/Intel-Grafikkarte? Dann drücke j!' 'Do you want to play games and have an AMD/Intel graphics card? Then press y!')"
echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
  sudo add-apt-repository -y ppa:kisak/kisak-mesa
	pakete=`echo "$pakete mesa-vulkan-drivers mesa-vulkan-drivers:i386"`
fi

#Vivaldi (Chromium based Browser)
read -p "$(L 'Soll Vivaldi (Chromium-basierter Browser) installiert werden? Dann drücke j!' 'Do you want to install Vivaldi (Chromium-based browser)? Then press y!')"
echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	wget -qO- https://repo.vivaldi.com/archive/linux_signing_key.pub | gpg --dearmor | sudo dd of=/usr/share/keyrings/vivaldi-browser.gpg    
    echo "deb [signed-by=/usr/share/keyrings/vivaldi-browser.gpg arch=$(dpkg --print-architecture)] https://repo.vivaldi.com/archive/deb/ stable main" | sudo dd of=/etc/apt/sources.list.d/vivaldi-archive.list
    pakete=`echo "$pakete vivaldi-stable"`
fi

#gajim
read -p "$(L 'Soll Gajim installiert werden? Dann drücke j!' 'Do you want to install Gajim? Then press y!')"
#echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	pakete=`echo "$pakete gajim"`
	read -p "$(L 'Soll Gajim für alle Benutzer automatisch gestartet werden? Dann drücke j!' 'Do you want Gajim to start automatically for all users? Then press y!')"
    #echo    # (optional) move to a new line
    if [[ $REPLY =~ ^[JjYy]$ ]]
    then
		if [ ! -f /etc/xdg/autostart/gajim.desktop ] 
		then
			sudo sh -c 'echo "[Desktop Entry]" > /etc/xdg/autostart/gajim.desktop'
			sudo sh -c 'echo "Type=Application" >> /etc/xdg/autostart/gajim.desktop'
			sudo sh -c 'echo "Name=gajim" >> /etc/xdg/autostart/gajim.desktop'
			sudo sh -c 'echo "Exec=gajim" >> /etc/xdg/autostart/gajim.desktop'
		fi
    fi
fi

#flathub
sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

# RustDesk aus ppa:jokergermany/ppa, OBS home:JokerGermany als Backup
sudo add-apt-repository -y ppa:jokergermany/ppa
OBS="https://download.opensuse.org/repositories/home:/JokerGermany/xUbuntu_${UBUNTU_VERSION}"
if curl -fsSL --retry 3 --retry-all-errors --connect-timeout 15 -o /dev/null "$OBS/Release"
then
	curl -fsSL "$OBS/Release.key" | gpg --dearmor | sudo tee /usr/share/keyrings/jokergermany-obs.gpg >/dev/null
	echo "deb [signed-by=/usr/share/keyrings/jokergermany-obs.gpg] $OBS/ /" | sudo tee /etc/apt/sources.list.d/jokergermany-obs.list
	# Bei gleicher Version das PPA bevorzugen
	printf 'Package: *
Pin: release o=LP-PPA-jokergermany
Pin-Priority: 600
' | sudo tee /etc/apt/preferences.d/jokergermany-ppa >/dev/null
else
	obsrc=$?
	echo "OBS-Repo $OBS $(L 'nicht erreichbar' 'not reachable') (curl exit $obsrc) - $(L 'nur PPA wird genutzt.' 'using the PPA only.')"
fi
pakete="$pakete rustdesk"

#Fritz!Box
read -p "$(L 'Soll das Programm Roger Router (ehemals ffgtk) für die Fritz!Box installiert werden? Dann drücke j!' 'Do you want to install Roger Router (formerly ffgtk) for the Fritz!Box? Then press y!')"
echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
sudo flatpak -y install flathub org.tabos.roger  
fi

#Regenschirm (Wetter-App)
read -p "$(L 'Soll die Wetter-App Regenschirm (DWD-Daten, unsigniertes Flatpak-Repo) installiert werden? Dann drücke j!' 'Do you want to install the weather app Regenschirm (DWD data, unsigned Flatpak repo)? Then press y!')"
echo    # (optional) move to a new line
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	# Bewusst als Benutzer (--user): Das Repo ist nicht GPG-signiert. Systemweit
	# installiert, liesse es sich ohne root nicht aktualisieren ("Can't pull from
	# untrusted non-gpg verified remote").
	flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
	flatpak remote-add --user --if-not-exists --no-gpg-verify regenschirm https://bartkrauler.github.io/Regenschirm/repo/
	flatpak install --user -y regenschirm io.github.bartkrauler.Regenschirm \
		|| echo "$(L 'WARNUNG: Regenschirm konnte nicht installiert werden.' 'WARNING: Regenschirm could not be installed.')"
fi

#Laptop Akkulaufzeit
# Laptop erkennen: eingebauter Akku (scope != Device schliesst Maus-/Headset-Akkus
# aus) oder ein tragbares Gehaeuse laut DMI. Ohne Laptop wird gar nicht erst gefragt.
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
REPLY=n
if ist_laptop
then
	read -p "$(L 'Laptop erkannt. Soll die Akkulaufzeit erhöht werden (TLP)? Dann drücke j!' 'Laptop detected. Do you want to improve the battery life (TLP)? Then press y!')"
	echo    # (optional) move to a new line
else
	echo "$(L 'Kein Laptop erkannt, TLP wird nicht installiert.' 'No laptop detected, TLP will not be installed.')"
fi
if [[ $REPLY =~ ^[JjYy]$ ]]
then
	# TLP kollidiert mit power-profiles-daemon (Mint-Standard); vorher entfernen,
	# sonst bricht nala die gesamte Paketliste ab. Ohne Laptop bleibt power-profiles-daemon.
	sudo apt-get -o Dpkg::Use-Pty=0 purge -y power-profiles-daemon
	pakete=`echo "$pakete tlp tlp-rdw smartmontools ethtool"`
	service=`echo "$service tlp.service"`
	sudo flatpak -y install flathub com.github.d4nj1.tlpui
	#TODO Find PPA for TLPUI - https://github.com/d4nj1/TLPUI
fi

#no 22.04 yet
#y-ppa-manager
#Entfernen
#pluma löschen, da ersatz ist konsole und kate
#read -p "Soll pluma gelöscht werden? Dann drücke j!"
#echo    # (optional) move to a new line
#if [[ $REPLY =~ ^[JjYy]$ ]]
#then
#	remove=`echo "$remove pluma*"`
#fi

paketerec="digikam exiv2 imagemagick hw-probe edid-decode arctica-greeter-guest-session"
pakete=`echo "$pakete synaptic krita krita-l10n ubuntu-restricted-extras pidgin nfs-common language-pack-kde-de libdvd-pkg smartmontools unoconv mediathekview python3-axolotl python3-gnupg language-pack-de fonts-symbola vlc libxvidcore4 libfaac0t64 gnupg2 lutris dayon kate konsole element-desktop qpwgraph kasts meld pavucontrol"`
remove=`echo "$remove casper"`

#sudo snap remove firefox
sudo nala purge -y $remove

#Updaten
cd ~/Downloads/
sudo nala install -y wget apt-transport-https
sudo wget -O /usr/share/keyrings/element-io-archive-keyring.gpg https://packages.element.io/debian/element-io-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/element-io-archive-keyring.gpg] https://packages.element.io/debian/ default main" | sudo tee /etc/apt/sources.list.d/element-io.list

sudo add-apt-repository -y ppa:regal/dayon
#no 22.04 yet
#sudo add-apt-repository -y ppa:webupd8team/y-ppa-manager

#Aktiviert die Standard Ubuntu Quellen für Fremd-Software-Entwickler
#sudo add-apt-repository -y "deb http://archive.canonical.com/ubuntu $(lsb_release -sc) partner" 

echo $rep > rep.log

IFS=" "
oIFS=$IFS
for i in $rep; do
	sudo add-apt-repository -y $i
done
#fi

sudo nala full-upgrade -y
echo $paketerec > paketerec.log
# Microsoft-Schriften (ubuntu-restricted-extras): Lizenz vorab akzeptieren,
# sonst scheitert ttf-mscorefonts-installer ohne Rueckfrage
echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | sudo debconf-set-selections
sudo nala install -y --no-install-recommends $paketerec
echo $pakete > pakete.log
sudo nala install -y $pakete
# nala laesst bereits installierte Pakete auf "automatisch installiert" stehen, auch wenn
# sie ausdruecklich angefordert werden (apt markiert sie dann als manuell). Sonst entfernt
# z. B. "nala purge hw-probe" am Ende smartmontools gleich mit.
if [ -n "$paketerec$pakete" ]
then
	auto=$(apt-mark showauto $paketerec $pakete)
	[ -n "$auto" ] && sudo apt-mark manual $auto
fi
# mint-meta-codecs separat mit apt-get: es zieht libavcodec-extra, das libavcodec62
# ersetzt. apt-get loest diesen Tausch auf, nala bricht daran die ganze Liste ab.
sudo env DEBIAN_FRONTEND=noninteractive apt-get -o Dpkg::Use-Pty=0 install -y mint-meta-codecs
# ttf-mscorefonts-installer zieht ueber update-notifier-common/update-manager-core
# Ubuntu Pro und Ubuntus Release-Upgrader mit. Auf Mint stilllegen (Schriften bleiben).
for unit in ua-timer.timer ubuntu-advantage.service ua-reboot-cmds.service
do
	if [ -e /usr/lib/systemd/system/$unit ]
	then
		sudo systemctl disable --now $unit 2>/dev/null
		sudo systemctl mask $unit
	fi
done
if [ -f /etc/update-manager/release-upgrades ]
then
	sudo sed -i 's/^Prompt=.*/Prompt=never/' /etc/update-manager/release-upgrades
fi
# RustDesk-Dienst nicht dauerhaft laufen lassen, nur bei bewusstem Start.
# mask statt disable: das Paket aktiviert den Dienst bei Updates sonst wieder.
if [ -e /usr/lib/systemd/system/rustdesk.service ]
then
	sudo systemctl disable --now rustdesk.service
	sudo systemctl mask rustdesk.service
	sudo pkill -f '/usr/share/rustdesk/rustdesk --(server|tray)' 2>/dev/null
fi

#Add Remotely, hide Dayon Assistant 
sudo cp $config/usr/share/applications/* /usr/share/applications/
sudo cp $config/usr/share/icons/* /usr/share/icons/
sudo cp $config/usr/local/bin/* /usr/local/bin/

sudo update-alternatives --set x-terminal-emulator /usr/bin/konsole
dconf write /org/cinnamon/desktop/applications/terminal/exec "'konsole'"
dconf load /org/cinnamon/desktop/peripherals/touchpad/ < $config/dconf/touchpad.conf
dconf load /org/nemo/desktop/ < $config/dconf/desktop.conf
#<super>L = locking screen
dconf load /org/cinnamon/desktop/keybindings/ < $config/dconf/keybindings.conf
dconf write /org/cinnamon/desktop/wm/preferences/num-workspaces 2
dconf write /org/cinnamon/desktop/interface/gtk-theme "'Mint-Y-Dark-Aqua'"
dconf write /org/cinnamon/settings-daemon/plugins/color/night-light-enabled true
#dconf write /org/cinnamon/settings-daemon/plugins/color/night-light-temperature 'uint32 1700'

sudo dpkg-reconfigure libdvd-pkg


#sudo snap install carnet

if [ ! -z $service ]
then
sudo systemctl enable $service
fi
sudo nala install --fix-broken -y

#Auto-Update
if grep "Linux Mint" /etc/issue
then 
	sudo mintupdate-automation upgrade enable
	# Automatische Bereinigung: mintupdate-automation kennt "autoremove" unter Mint 27 nicht mehr
	sudo tee /etc/systemd/system/apt-autoremove.service >/dev/null <<'EOF'
[Unit]
Description=Nicht mehr benoetigte Pakete entfernen (Kernel bereinigt Mint selbst)
After=network-online.target mintupdate-automation-upgrade.service

[Service]
Type=oneshot
CPUQuota=50%
IOWeight=20
ExecStart=/usr/bin/apt-get autoremove --purge -y
EOF
	sudo tee /etc/systemd/system/apt-autoremove.timer >/dev/null <<'EOF'
[Unit]
Description=Woechentliche Paketbereinigung

[Timer]
OnCalendar=weekly
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
	sudo systemctl daemon-reload
	sudo systemctl enable --now apt-autoremove.timer
	#flatpack and cinnamon-spices autoupdates and Hiding linuxmint updates when not necessary
	dconf load /com/linuxmint/updates/ < $config/dconf/linuxmint-updates.conf
else
	sudo dpkg-reconfigure -plow unattended-upgrades
	sudo cp -f $config/50unattended-upgrades /etc/apt/apt.conf.d/50unattended-upgrades
fi

#Enable guest user: arctica-greeter-guest-session (in paketerec) liefert
#guest-account-script + /etc/lightdm/lightdm.conf.d/91-arctica-greeter-guest-session.conf (allow-guest=true)
#zusaetzlich in lightdm.conf aktivieren (im Test auf Mint 27 noetig)
sudo sed -i 's/^#allow-guest=true$/allow-guest=true/' /etc/lightdm/lightdm.conf
# AppArmor: Unity-zeitliches Gast-Profil blockt u.a. systemd-cat (im-config_wayland.sh) und /proc/1/cgroup (cinnamon-session)
# -> Fehlermeldung bzw. schwarzer Bildschirm. Ausnahmen in local/ (Regeln aus Complain-Mode-Log auf Mint 27)
P=/etc/apparmor.d/lightdm-guest-session
if [ -f $P ]
then
	grep -q 'local/lightdm-guest-session' $P || sudo sed -i 's|^}$|  include if exists <local/lightdm-guest-session>\n}|' $P
	sudo tee /etc/apparmor.d/local/lightdm-guest-session >/dev/null <<'EOF'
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
	sudo apparmor_parser -r $P
fi

#Hardware probe
sudo hw-probe -all -upload
sudo nala purge -y hw-probe edid-decode

#Aufräumen
rm -rf $verzeichnis/Install-Skript
