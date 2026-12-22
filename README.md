# fedora-work-os

Fedora COSMIC Atomic 45 als eigenes Image, mit niri als Ersatzsitzung.

**Noch nicht gebaut:** Das Rezept ist gegen das BlueBuild-Schema geprüft, der erste echte Build läuft bei dir.

## 1. Repo anlegen

1. Auf GitHub ein neues, leeres Repo `fedora-work-os` anlegen (öffentlich ist am einfachsten, es stehen keine Geheimnisse drin).
2. Schlüsselpaar zum Signieren erzeugen, Passwort leer lassen (nur Enter):

   ```bash
   skopeo generate-sigstore-key --output-prefix cosign
   ```

3. Inhalt von `cosign.private` auf GitHub unter Settings > Secrets and variables > Actions als `SIGNING_SECRET` eintragen. Eine Kopie gehört in den Passwortmanager. `cosign.private` nie committen (steht in `.gitignore`).
4. Hochladen:

   ```bash
   git init -b main
   git add .
   git status            # cosign.pub muss dabei sein, cosign.private nicht
   git commit -m "Erstes Rezept"
   git remote add origin git@github.com:<name>/fedora-work-os.git
   git push -u origin main
   ```

Unter "Actions" läuft jetzt der Build, danach jeden Montag. Ist das Image fertig, prüfe unter "Packages", dass es öffentlich ist.

## 2. Auf das Image wechseln

Auf einem frisch installierten Fedora COSMIC Atomic 45, zuerst in einer VM:

```bash
sudo rpm-ostree reset                  # nur falls du schon Pakete nachgelegt hast
sudo bootc switch ghcr.io/<name>/fedora-work-os:latest
systemctl reboot
```

Nach dem Neustart einmalig auf die signierte Variante, dann wieder neu starten:

```bash
sudo bootc switch --enforce-container-sigpolicy ghcr.io/<name>/fedora-work-os:latest
systemctl reboot
```

GitHub-Name in Kleinbuchstaben schreiben.

## 3. Einmalig im Home

```bash
sudo usermod --shell /usr/bin/zsh "$USER"
curl https://mise.run | sh
~/.local/bin/mise use -g node@lts python@3 go@latest rust@latest starship@latest
```

mise und starship werden erst aktiv, wenn sie in `~/.zshrc` stehen:

```bash
eval "$(~/.local/bin/mise activate zsh)"
eval "$(starship init zsh)"
eval "$(zoxide init zsh)"
source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh
source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
```

## 4. Prüfen

```bash
sudo bootc status                      # zeigt dein Image
systemctl --failed
docker run --rm docker.io/library/hello-world
docker compose version
virsh -c qemu:///system list --all     # darf nicht nach dem Passwort fragen
flatpak list --user                    # Apps kommen nach dem ersten Login im Hintergrund
```

Dann auf echter Hardware die Bildschirmfreigabe in Teams, Zoom und Slack testen. Friert sie unter COSMIC ein: abmelden, am Login "niri" wählen, Test wiederholen.

## Alltag

- **Paket dazu:** in `recipes/recipe.yml` eintragen, pushen, nach dem Build `sudo bootc upgrade` und neu starten.
- **Updates:** werden automatisch geladen und greifen beim nächsten Neustart.
- **Etwas kaputt:** `sudo bootc rollback`, neu starten.
- **Kein `rpm-ostree install`**, sonst verweigert bootc Updates.

## Lokal bauen statt GitHub

Auf dem laufenden Image ist die BlueBuild-CLI schon dabei. `cosign.pub` muss im Ordner liegen.

```bash
bluebuild switch recipes/recipe.yml
```

Updates baust du dann selbst mit demselben Befehl.
