# Linux Mint Installation - Installations Script
## Supported Distributions
In general all Linux Mint flavours should work, but this script was made for Linux Mint Cinnamon.  
This script is not testet with LMDE! For LMDE you can use [this](https://github.com/Linux-Installation/LMDE-Installations-Script) script, which admittedly isn't maintained as well as this one.  
Despite the intended effects of this script can only be reached with Linux Mint, the script should work on Ubuntu, too.

## Why
This is my post Installation script, which "automate" tasks which I do after installing Linux Mint.

## Video
The graphical version `27-gui.sh` on a fresh Linux Mint 27 (click to watch on YouTube):

[![Video: 27-gui.sh on a fresh Linux Mint 27](https://img.youtube.com/vi/uV8tYkHhrtw/mqdefault.jpg)](https://youtu.be/uV8tYkHhrtw)

## Contents
### Configuration Files
- [Dayon](https://github.com/RetGal/Dayon)
- Firefox
- Gajim
- Google Chrome
- Chromium

### software repositories
- Additional mirrors: [fastly](http://fastly.linuxmint.io) and, if the timezone is Europe/Berlin, German mirrors (Esslingen, Frankfurt, Mainz, Hannover) in `official-package-repositories.sources`
- [Element](https://element.io/get-started)
- [Dayon PPA](https://launchpad.net/~regal/+archive/ubuntu/dayon)
- [JokerGermany PPA](https://launchpad.net/~jokergermany/+archive/ubuntu/ppa) and as fallback [OBS home:JokerGermany](https://build.opensuse.org/project/show/home:JokerGermany)
- (Optional) [Vivaldi](https://vivaldi.com/de/)
- (Optional) [Mesa for Gaming on AMD/Intel](https://github.com/ValveSoftware/Proton/wiki/Requirements#amdintel)

### Flatpak packages/repository
New Flatpak Repository: [Flathub](https://flathub.org)

(Optional) [Regenschirm](https://bartkrauler.github.io/Regenschirm/) (not GPG-signed, added for the current user only)
#### Flatpak Packages
- (Optional) [Roger Router](https://flathub.org/apps/details/org.tabos.roger)
- (Optional) [Regenschirm](https://github.com/bartkrauler/Regenschirm) (weather app)
- (Optional) [TLPUI](https://flathub.org/apps/com.github.d4nj1.tlpui)

### Additional installed Software
- (Optional) [TLP](https://linrunner.de/tlp/)
- (Optional) [Vivaldi](https://vivaldi.com/de/)-stable
- (Optional) [Gajim](https://gajim.org/)
- (Optional) [Mesa for Gaming on AMD/Intel](https://github.com/ValveSoftware/Proton/wiki/Requirements#amdintel)
- (Optional) [Evolution](https://wiki.gnome.org/Apps/Evolution)
- (Optional) [Nextcloud-Desktop](https://github.com/nextcloud/desktop)
- (Optional) [Nemo-nextcloud](https://packages.ubuntu.com/resolute/nemo-nextcloud)
- (Optional) [hplip-gui](https://community.linuxmint.com/software/view/hplip-gui)
- (Optional) [MangoHud](https://github.com/flightlessmango/MangoHud)
- [digiKam](https://www.digikam.org/) + [exiv2](https://exiv2.org/) + [ImageMagick](https://imagemagick.org/)
- [arctica-greeter-guest-session](https://packages.ubuntu.com/resolute/arctica-greeter-guest-session) (guest login)
- [Synaptic](https://www.nongnu.org/synaptic/)
- [Krita](https://krita.org)
- [ubuntu-restricted-extras](https://help.ubuntu.com/community/RestrictedFormats)
- [mint-meta-codecs](https://community.linuxmint.com/software/view/mint-meta-codecs)
- [pidgin](https://www.pidgin.im/)
- nfs-common
- language-pack-kde-de
- [libdvd-pkg](https://www.videolan.org/developers/libdvdcss.html)
- [smartmontools](https://www.smartmontools.org/)
- [unoconv](https://github.com/unoconv/unoconv)
- [mediathekview](https://mediathekview.de/)
- [python3-gnupg](https://pypi.org/project/python-gnupg/)
- [fonts-symbola](https://fontlibrary.org/de/font/symbola)
- [vlc](https://www.videolan.org/vlc/index.de.html)
- Codecs (libxvidcore4 + libfaac0t64)
- [gnupg2](https://gnupg.org/)
- [lutris](https://lutris.net/)
- [Dayon](https://github.com/RetGal/Dayon)
- [Rustdesk](https://rustdesk.com)
- [kate](https://kate-editor.org)
- [konsole](https://konsole.kde.org/)
- [element-desktop](https://element.io/get-started)
- [nala](https://gitlab.com/volian/nala)
- [qpwgraph](https://github.com/rncbc/qpwgraph)
- [kasts](https://apps.kde.org/de/kasts/)
- [meld](https://meldmerge.org/)
- [pavucontrol](https://freedesktop.org/software/pulseaudio/pavucontrol/)

### Additional installed Cinnamon Applets
- (Optional) [KDE Connect Applet](https://cinnamon-spices.linuxmint.com/applets/view/334)
- [CinnVIIStarkMenu](https://cinnamon-spices.linuxmint.com/applets/view/281)

### Additional installed Cinnamon Extensions
- [Cinnamon Maximus](https://cinnamon-spices.linuxmint.com/extensions/view/73)

### Additional installed Nemo actions
- [Move Into a New Folder](https://cinnamon-spices.linuxmint.com/actions/view/27)
- [GNOME System Monitor](https://cinnamon-spices.linuxmint.com/actions/view/6)
- [Send as Attachment](https://cinnamon-spices.linuxmint.com/actions/view/2)
- [Send with KDE Connect](https://cinnamon-spices.linuxmint.com/actions/view/5)
- [Open in Remote Terminal](https://cinnamon-spices.linuxmint.com/actions/view/21)
- [File shredder](https://cinnamon-spices.linuxmint.com/actions/view/31)

### Cinnamon layout
If the Cinnamon configuration is written (fresh profile or overwrite confirmed), the script shows preview images and asks for the layout:
- **Ubuntu MATE** (`download/dconf/cinnamon-ubuntumate.conf`): two panels, top with menu, launchers, tray and clock; bottom with window list and workspace switcher
- **Windows** (`download/dconf/cinnamon-stock.conf`): one panel at the bottom like the Windows taskbar

Cinnamon Maximus is enabled for both layouts.

### Guest session
The LightDM guest login is enabled. Because the guest AppArmor profile is from the Unity era, the script adds the rules Cinnamon needs in `/etc/apparmor.d/local/lightdm-guest-session`.

### Log file
The whole terminal output is saved as `~/mint27-installation-<date>.txt`.

### other
At the end of the script hardware probe will anonymously collect hardware details of the computers (devices information and depersonalized system logs) for helping people to collaboratively debug hardware related issues, check for Linux-compatibility and find drivers. For more Informations look here: https://linux-hardware.org/

## How to Use
Click on Code, then on Download ZIP.
Extract the Zip.

### After a fresh install of Linux Mint 27 or upgrade from an old Linux Mint Version
Make 27.sh executable and execute it..  
Therefore:  
Open Nemo, go to the extracted folder, right click on a free space and click open in new Terminal. Type `./27.sh` 

Alternatively there is a graphical version `27-gui.sh` (zenity + pkexec), which asks all questions in dialogs at the beginning and shows the output in a window.
![open in terminal](https://github.com/user-attachments/assets/188d952d-17b6-48ac-9f39-784a2177d836)

### Language
Both scripts speak German or English. By default they follow the system language (German for `de_*`, English otherwise). To choose explicitly, start them with `--lang`:
```
./27.sh --lang en
./27-gui.sh --lang de
```
Questions in `27.sh` accept `j` as well as `y` for "yes".


## TODO
- [ ] [Translate to english](https://github.com/Ubuntu-Installation/Installations-Script/issues/1)
