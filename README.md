# fedora-work-os

Fedora COSMIC Atomic 45 als eigenes Image für die Arbeit, mit niri als Ersatzsitzung. GitHub Actions baut es bei jedem Push (außer bei reinen `.md`-Änderungen) und jeden Montag neu, der Rechner holt sich Updates von selbst.

Läuft auf: ThinkPad T14 Gen 1 (AMD) am USB-C-Dock mit zwei 4K-Monitoren.

## Was drin ist

| Bereich | Inhalt |
|---|---|
| Desktop | COSMIC, dazu niri mit DankMaterialShell für den Notfall |
| Shell und CLI | zsh, fzf, zoxide, ripgrep, fd, bat, btop, neovim, helix, chezmoi |
| Container | Podman mit `docker` und `docker compose` |
| Windows-VM | libvirt, virt-manager, UEFI und TPM |
| VPN | OpenVPN für den NetworkManager |
| Apps (Flatpak) | siehe `default-flatpaks` in `recipes/recipe.yml` |
| Eigener Befehl | `setup-folders` legt die Ordnerstruktur im Home an |

Eigene Dateien unter `files/system/` landen an derselben Stelle im Image:

| Datei | Zweck |
|---|---|
| `bootc-fetch-apply-updates.service.d/10-kein-neustart.conf` | Updates nur bereitlegen, nicht sofort neu starten |
| `logind.conf.d/10-deckel.conf` | Start mit zugeklapptem Laptop am Netzteil, ohne einzuschlafen |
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

### 2. Ordner anlegen

Ohne `sudo`, danach ab- und wieder anmelden:

```bash
setup-folders --dry-run
setup-folders --cleanup-timer
```

Der Timer verschiebt wöchentlich alles, was über 30 Tage in `~/inbox` liegt, nach `~/archive`. Gelöscht wird nichts.

### 3. SSH-Keys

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

### 4. Dotfiles, Shell und Sprachen

`.zshrc`, Git- und SSH-Config liegen in einem eigenen, privaten Repo:

```bash
GIT_SSH_COMMAND="ssh -i ~/.ssh/<key>" chezmoi init --apply git@github.com:rebuildable/dotfiles.git
sudo usermod --shell /usr/bin/zsh "$USER"
curl https://mise.run | sh
~/.local/bin/mise use -g node@lts python@3 go@latest rust@latest starship@latest
```

Ab- und wieder anmelden, damit zsh aktiv wird.

### 5. Monitore

Zwei 4K-Monitore mit 60 Hz bekommt das Dock unter diesem System nicht gleichzeitig hin. Deshalb in den COSMIC-Einstellungen für **beide**: 2560x1440, knapp 60 Hz, 100 %.

COSMIC speichert das pro Kombination von Bildschirmen, also zweimal einstellen: einmal mit offenem und einmal mit zugeklapptem Laptop. Danach dem Login mitgeben, der hat eigene Einstellungen:

```bash
sudo mkdir -p /var/lib/cosmic-greeter/.local/state/cosmic-comp
sudo cp ~/.local/state/cosmic-comp/outputs.ron /var/lib/cosmic-greeter/.local/state/cosmic-comp/
sudo chown -R cosmic-greeter: /var/lib/cosmic-greeter/.local
```

Nach jeder Änderung an den Monitoren wiederholen.

### 6. VPN

Die `.ovpn`-Datei gehört nicht in dieses Repo, darin stecken Schlüssel.

```bash
nmcli connection import type openvpn file <datei>.ovpn
nmcli --ask connection up <name>
```

`route`-Zeilen mit einem Hostnamen lehnt der Import ab. Dann die Zeile in einer Kopie entfernen und die Route mit der IP nachtragen:

```bash
nmcli connection modify <name> +ipv4.routes "<ip>/32"
```

Geht immer, auch ohne Import: `sudo openvpn <datei>.ovpn`

### 7. Der Rest

- **JetBrains:** Toolbox von der JetBrains-Seite laden und ins Home entpacken, darüber die IDEs installieren.
- **Thunderbird:** altes Profil vor dem ersten Start nach `~/.var/app/org.mozilla.thunderbird/.thunderbird` kopieren, dann einmal mit `flatpak run org.mozilla.thunderbird -P` auswählen.
- **Backup:** Pika Backup einrichten und eine Datei testweise zurückholen. Mitsichern: `~/.var/app` und `~/.ssh`.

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
