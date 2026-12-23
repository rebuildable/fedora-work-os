# fedora-work-os

Fedora COSMIC Atomic 45 als eigenes Image für die Arbeit, mit niri als Ersatzsitzung. GitHub Actions baut es bei jedem Push (außer bei reinen `.md`-Änderungen) und jeden Montag neu, der Rechner holt sich Updates von selbst.

Läuft auf: ThinkPad T14 Gen 1 (AMD) am USB-C-Dock mit zwei 4K-Monitoren.

## Was drin ist

| Bereich | Inhalt |
|---|---|
| Desktop | COSMIC, dazu niri mit DankMaterialShell für den Notfall |
| Shell und CLI | zsh, fzf, zoxide, ripgrep, fd, bat, btop, neovim, helix, chezmoi |
| Container | Podman mit `docker` und `docker compose`, Port 80 ohne root |
| PHP | `php` und `composer` aus einem Container, mehrere Versionen |
| Windows-VM | libvirt, virt-manager, UEFI und TPM |
| VPN | OpenVPN für den NetworkManager |
| Apps (Flatpak) | siehe `default-flatpaks` in `recipes/recipe.yml` |
| Passwortspeicher | oo7, entsperrt sich beim Login (KWallet ist abgeschaltet) |

Eigene Befehle:

| Befehl | Zweck |
|---|---|
| `setup-folders` | legt die Ordnerstruktur im Home an |
| `php`, `composer` | laufen im Container, Version je Projekt |
| `build-php 8.3` | baut den Container dafür, einmal pro Version |
| `network-fix` | behebt Hänger am Netzwerkkabel |

Eigene Dateien unter `files/system/` landen an derselben Stelle im Image:

| Datei | Zweck |
|---|---|
| `bootc-fetch-apply-updates.service.d/10-kein-neustart.conf` | Updates nur bereitlegen, nicht sofort neu starten |
| `logind.conf.d/10-deckel.conf` | Start mit zugeklapptem Laptop am Netzteil, ohne einzuschlafen |
| `sysctl.d/90-ports.conf` | Container dürfen Port 80 benutzen |
| `xdg/kwalletrc` | KWallet abschalten, damit oo7 zuständig ist |
| `php-lokal/Containerfile` | Bauplan für den PHP-Container |
| `cosmic/com.system76.CosmicComp/v1/xkb_config` | Deutsche Tastatur im Login |
| `polkit-1/rules.d/50-libvirt-wheel.rules` | VMs verwalten ohne Passwort |
| `tmpfiles.d/mein-os-libvirt.conf` | Ordner für VMs beim Start anlegen |
| `xdg-desktop-portal/niri-portals.conf` | Bildschirmfreigabe und Dateidialoge unter niri |

## Neuinstallation

### 1. Auf das Image wechseln

Fedora COSMIC Atomic 45 installieren, dann:

```bash
sudo rpm-ostree reset                  # nur falls schon Pakete nachgelegt wurden
sudo bootc switch ghcr.io/rebuildable/fedora-work-os:latest
systemctl reboot
```

Nach dem Neustart einmalig auf die signierte Variante. Danach prüft der Rechner bei jedem Update die Signatur:

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/rebuildable/fedora-work-os:latest
systemctl reboot
rpm-ostree status                      # beim laufenden System muss "ostree-image-signed" stehen
```

### 2. Netzwerk am Kabel prüfen

Hängt das Netz am Kabel sekundenlang, ist im WLAN aber gut, bremsen sich Laptop und Router über die Flusskontrolle gegenseitig aus. Erst messen:

```bash
ping -c 60 $(ip route show default | awk 'NR==1{print $3}') | tail -2
```

Normal sind am Kabel unter 5 ms. Stehen dort Hunderte oder Tausende:

```bash
network-fix
```

Das merkt sich der NetworkManager für diese Verbindung. Prüfen mit `sudo ethtool -a enp2s0f0`: `RX` und `TX` müssen `off` sein. Rückgängig: `network-fix --zurueck`.

Beim Messen immer nur Kabel **oder** WLAN einschalten, sonst stimmt das Ergebnis nicht.

### 3. Ordner anlegen

Ohne `sudo`, danach ab- und wieder anmelden:

```bash
setup-folders --dry-run
setup-folders --cleanup-timer
```

Der Timer verschiebt wöchentlich alles, was über 30 Tage in `~/inbox` liegt, nach `~/archive`. Gelöscht wird nichts.

### 4. SSH-Keys

Keys aus dem Backup nach `~/.ssh` kopieren und die Rechte richten, sonst lehnt SSH sie ab:

```bash
chmod 700 ~/.ssh
chmod 600 ~/.ssh/*
chmod 644 ~/.ssh/*.pub
```

Heißt der Key nicht `id_rsa` oder `id_ed25519`, muss er in `~/.ssh/config` stehen. Solange die noch fehlt:

```bash
ssh -i ~/.ssh/<key> -o IdentitiesOnly=yes -T git@github.com
```

### 5. Dotfiles, Shell und Sprachen

`.zshrc`, Git- und SSH-Config liegen in einem eigenen, privaten Repo:

```bash
GIT_SSH_COMMAND="ssh -i ~/.ssh/<key>" chezmoi init --apply git@github.com:rebuildable/dotfiles.git
sudo usermod --shell /usr/bin/zsh "$USER"
curl https://mise.run | sh
~/.local/bin/mise use -g node@lts python@3 go@latest rust@latest starship@latest
```

Ab- und wieder anmelden, damit zsh aktiv wird.

### 6. PHP

PHP kommt nicht über mise, sondern aus einem Container. Darin sind auch `imap`, `imagick`, `sodium` und Xdebug. Einmal pro Version bauen, das dauert ein paar Minuten:

```bash
build-php 8.3 8.4
php -v
composer --version
```

- **Version je Projekt:** `echo 8.4 > .php-version` im Projektordner. Ohne diese Datei gilt 8.3.
- **Xdebug:** ist aus, einschalten mit `XDEBUG_MODE=debug php skript.php`.
- **Aktualisieren:** `build-php --neu 8.3`
- **Projekte mit eigenem PHP-Container:** `composer install --no-scripts` geht mit dem Befehl hier, `bin/console` im Container des Projekts aufrufen. Nur dort stimmen Pfade und Datenbank.

### 7. Container

Die Compose-Dateien liegen in einem eigenen, privaten Repo, die Daten unter `~/srv`:

```bash
git clone git@github.com:rebuildable/compose.git ~/code/compose
systemctl --user enable --now podman.socket podman-restart.service
mkdir -p ~/srv/mariadb
docker compose -f ~/code/compose/nginx/compose.yml up -d
docker compose -f ~/code/compose/mariadb/compose.yml up -d
curl -I http://localhost               # 503 ist richtig, solange keine App läuft
```

Nginx und Datenbank zuerst, sie legen die Netze `proxy` und `db` an. Ein Projekt hängt sich so an den Proxy:

```yaml
services:
  web:
    environment:
      VIRTUAL_HOST: projekt.localhost
      VIRTUAL_PORT: "80"               # Port im Container
    networks: [default, proxy, db]

networks:
  proxy:
    external: true
  db:
    external: true
```

Danach ist es unter `http://projekt.localhost` erreichbar. `503` heißt: Container läuft nicht oder hängt nicht im Netz `proxy`. `502` heißt: `VIRTUAL_PORT` stimmt nicht.

### 8. Monitore

Zwei 4K-Monitore mit 60 Hz bekommt das Dock unter diesem System nicht gleichzeitig hin. Deshalb in den COSMIC-Einstellungen für **beide**: 2560x1440, knapp 60 Hz, 100 %.

COSMIC speichert das pro Kombination von Bildschirmen, also zweimal einstellen: einmal mit offenem und einmal mit zugeklapptem Laptop. Danach dem Login mitgeben, der hat eigene Einstellungen:

```bash
sudo mkdir -p /var/lib/cosmic-greeter/.local/state/cosmic-comp
sudo cp ~/.local/state/cosmic-comp/outputs.ron /var/lib/cosmic-greeter/.local/state/cosmic-comp/
sudo chown -R cosmic-greeter: /var/lib/cosmic-greeter/.local
```

Nach jeder Änderung an den Monitoren wiederholen.

### 9. VPN

Die `.ovpn`-Datei gehört nicht in dieses Repo, darin stecken Schlüssel.

```bash
nmcli connection import type openvpn file <datei>.ovpn
nmcli connection modify <name> +vpn.data "username=<benutzer>"
nmcli connection modify <name> +vpn.data "password-flags=0"
IFS= read -rs "PW?VPN-Passwort: "; echo
nmcli connection modify <name> vpn.secrets "password=$(printf '%s' "$PW" | sed 's/[\\,]/\\&/g')"
unset PW
nmcli connection up <name>
```

Der Name ist der Dateiname ohne `.ovpn`. Mit gespeichertem Passwort klappt auch der Schalter oben in der Leiste.

`route`-Zeilen mit einem Hostnamen lehnt der Import ab. Dann die Zeile in einer Kopie entfernen und die Route mit der IP nachtragen:

```bash
nmcli connection modify <name> +ipv4.routes "<ip>/32"
```

Verbunden, aber nichts erreichbar? Erst das Netzwerk prüfen (Abschnitt 2), dann den Weg ohne NetworkManager versuchen: `sudo openvpn <datei>.ovpn`

Fehlersuche: `sudo journalctl -b --since "5 min ago" | grep nm-openvpn`. `AUTH_FAILED` heißt Benutzername oder Passwort falsch, `TLS key negotiation failed` heißt keine Antwort vom Server.

### 10. Der Rest

- **JetBrains:** Toolbox von der JetBrains-Seite laden und ins Home entpacken, darüber die IDEs installieren. Für DataGrip vor dem ersten Start `~/.config/JetBrains/DataGrip<version>` und `~/DataGripProjects` aus dem Backup kopieren.
- **Thunderbird:** altes Profil vor dem ersten Start nach `~/.var/app/org.mozilla.thunderbird/.thunderbird` kopieren, dann zuerst mit `flatpak run org.mozilla.thunderbird -P` starten und das alte Profil mit Haken auswählen. Beim normalen Start legt es sonst ein leeres an.
- **Backup:** Pika Backup einrichten und eine Datei testweise zurückholen. Mitsichern: `~/.var/app`, `~/.ssh`, `~/.local/share/keyrings`, `~/.config/JetBrains` und `~/DataGripProjects`. Datenbanken vorher als Dump sichern, `~/srv/mariadb` nicht im laufenden Betrieb kopieren.

## Prüfen

```bash
sudo bootc status                      # zeigt dieses Image
systemctl --failed                     # nur systemd-remount-fs ist normal, siehe unten
systemctl --user --failed              # muss leer sein
docker run --rm docker.io/library/hello-world
docker compose version
virsh -c qemu:///system list --all     # darf nicht nach dem Passwort fragen
flatpak list --user --app              # Apps kommen nach dem ersten Login im Hintergrund
```

Dann die Bildschirmfreigabe in Teams, Zoom und Slack testen. Friert sie unter COSMIC ein: abmelden, am Login "niri" wählen, Test wiederholen.

## Alltag

- **Paket dazu:** in `recipes/recipe.yml` unter `dnf` eintragen, pushen, nach dem Build `sudo bootc upgrade` und neu starten.
- **App dazu:** unter `default-flatpaks` eintragen. Sofort geht es mit `flatpak install --user flathub <id>`, dabei fällt auch eine falsche ID auf.
- **Updates:** werden automatisch geladen und greifen beim nächsten Neustart.
- **Etwas kaputt:** `sudo bootc rollback`, neu starten. Oder beim Start den älteren Eintrag wählen.
- **Neue Fedora-Version:** `image-version` im Rezept erhöhen und pushen.
- **Dotfiles geändert:** `chezmoi re-add`, dann `chezmoi cd`, committen und pushen.
- **Kein `rpm-ostree install`**, sonst verweigert bootc Updates.

## Bekannte Eigenheiten

- **`systemd-remount-fs` schlägt fehl:** harmlos. `/` ist ein schreibgeschütztes Overlay und lässt sich nicht neu einhängen.
- **`notify: false` bei den Flatpaks stehen lassen:** Beim Login ist der Benachrichtigungsdienst noch nicht bereit, der Dienst bricht sonst vor der Installation ab. Fehlt die Zeile, gilt `true`.
- **Hintergrundbild lässt sich nicht ändern:** `pkill cosmic-bg`, der Dienst startet von selbst neu.
- **Netz am Kabel hängt:** `network-fix`, siehe Abschnitt 2 der Neuinstallation.
- **Alle Dateien im Git geändert** nach dem Kopieren von einer externen Platte: Es sind nur die Dateirechte. Im Hauptordner des Repos zurücksetzen, Inhalte bleiben erhalten:

  ```bash
  git diff -p -R --no-ext-diff --no-color --diff-filter=M | grep -E '^(diff|(old|new) mode)' | git apply
  ```

- **`external compose provider`** bei `docker compose`: nur ein Hinweis, kein Fehler.
- **Am Netzteil** schläft der Laptop beim Zuklappen nicht ein, auch ohne Dock. Im Akkubetrieb schon.

## Lokal bauen statt GitHub

Auf dem laufenden Image ist die BlueBuild-CLI schon dabei. `cosign.pub` muss im Ordner liegen.

```bash
bluebuild switch recipes/recipe.yml
```

Updates baust du dann selbst mit demselben Befehl.

## Repo neu anlegen

Nur nötig, wenn das Repo oder der Signaturschlüssel ersetzt wird.

1. Schlüsselpaar erzeugen, Passwort leer lassen (nur Enter):

   ```bash
   skopeo generate-sigstore-key --output-prefix cosign
   ```

2. Inhalt von `cosign.private` auf GitHub unter Settings > Secrets and variables > Actions als `SIGNING_SECRET` eintragen. Eine Kopie gehört in den Passwortmanager. `cosign.private` nie committen (steht in `.gitignore`).
3. `cosign.pub` committen und pushen. Danach unter "Packages" prüfen, dass das Image öffentlich ist.

Achtung: Bestehende Rechner kennen nur den alten Schlüssel und lehnen Images mit dem neuen ab. Dort muss der Wechsel einmal von Hand erledigt werden.
