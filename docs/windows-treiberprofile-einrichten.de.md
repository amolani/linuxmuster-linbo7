# Windows-Treiberprofile einrichten

Seit linuxmuster.net 7.4 verteilt LINBO Windows-Treiber passend zum
Gerätemodell. Ein Windows-Image reicht damit für viele Modelle: Jeder Client
bekommt beim Synchronisieren nur die Treiber, die zu seiner Hardware passen.

Die edulution-Pakete erweitern das um die Befehle `lmncli linbo drivers`
(linuxmuster-cli7) und um eine Rückmeldung der Clients: Nach jedem Sync
sieht der Server, welche Treiber bereitgelegt wurden und wie die
Installation in Windows ausgegangen ist.

## So funktioniert es

```text
/srv/linbo/drivers/<profil>/   Treiberprofil: match.conf + Treiber
            │
            │  Profil einem Image zuweisen
            ▼
/srv/linbo/images/<image>/<image>.driverpostsync   (wird automatisch erzeugt)
            │
            │  Sync am Client: Hersteller/Modell vergleichen,
            │  nur passende Treiber übertragen
            ▼
C:\Drivers\LINBO   →   Windows installiert beim nächsten Start mit pnputil
            │
            │  Ergebnis an den Server melden
            ▼
/var/log/linuxmuster/linbo/<host>_drivers*.status   →   lmncli linbo drivers status
```

Ein Profil ist ein Ordner pro Gerätemodell. Der Ordnername ist frei wählbar
(Buchstaben, Ziffern, `.`, `_`, `-`), z. B. `lenovo-21l4`. Mit der
LINBO-Gruppe aus `devices.csv` hat er nichts zu tun.

Der Client hält die Treiber seiner Profile im Cache vor. Beim nächsten Sync
überträgt er nur, was sich auf dem Server geändert hat, und legt die Treiber
neu in `C:\Drivers\LINBO` bereit.

## Einmalig: Windows-Image vorbereiten

Damit Windows die Treiber beim Systemstart ohne Anmeldung installiert,
braucht das Windows auf dem Muster-Client einen Autostart-Task. Das Skript
dafür liefert linuxmuster-linbo7 als
`/srv/linbo/linuxmuster-win/Install-LinboDriverTask.ps1` mit. LINBO kopiert
diesen Ordner beim Synchronisieren und Starten nach `C:\linuxmuster-win`.

Im laufenden Windows des Muster-Clients `C:\linuxmuster-win\Install-LinboDriverTask.ps1`
als Administrator in einer PowerShell ausführen und danach das Image neu
erstellen.

Das Skript legt zwei Dateien an. LINBO prüft beim Sync, ob **beide**
vorhanden sind:

| Datei | Inhalt |
|---|---|
| `C:\Windows\System32\Tasks\LINBO-Driver-Install` | Task, läuft beim Systemstart als SYSTEM und ruft `C:\Drivers\LINBO\pnputil-install.cmd` auf |
| `C:\ProgramData\LINBO\Drivers\startup-task-ready` | genau die Zeichenkette `LINBO SYSTEM driver startup task v1` |

Außerdem beschränkt es den Zugriff auf `C:\Drivers` auf SYSTEM und
Administratoren. Der Task führt die Batch-Datei nur aus, wenn diese Rechte
noch gesetzt sind; sonst gilt die Installation als nicht gelaufen
(`not-run`, siehe [Prüfen](#prüfen)). `C:\Drivers` bleibt deshalb im Image,
nur `C:\Drivers\LINBO` mit den bereitgelegten Treibern lässt LINBO beim
Erstellen und beim Synchronisieren eines Images aus.

Fehlt eine der beiden Dateien, installiert Windows die Treiber erst, wenn
sich ein Benutzer mit lokalen Administratorrechten anmeldet (RunOnce).

Images aus dem früheren Projekt „LINBO Patchless" funktionieren weiter:
`LINBO-Patchless-Driver-Install` zusammen mit
`C:\ProgramData\LINBO-Patchless\startup-task-ready` (Inhalt
`LINBO-Patchless SYSTEM startup task v1`) wird ebenfalls erkannt.

## Pro Gerätemodell

Die Befehle laufen auf dem Server als root. `lmncli` fragt vor dem Anlegen
und Löschen nach, `--yes` überspringt das.

### 1. Hersteller und Modell ermitteln

```sh
lmncli linbo drivers models
```

zeigt die Modelle aller Clients mit Hersteller, Modellname, Anzahl der
Geräte und dem passenden Profil. Die Daten stammen aus dem Hardware-Inventar,
das jeder Client beim Booten von LINBO hochlädt
(`/var/log/linuxmuster/linbo/<host>_hwinfo.gz`).

Ohne Inventar geht es am Client in der LINBO-Shell:

```sh
cat /sys/class/dmi/id/sys_vendor
cat /sys/class/dmi/id/product_name
```

### 2. Profil anlegen

Aus dem Inventar eines Clients:

```sh
lmncli linbo drivers create lenovo-21l4 --from-host r101-pc01
```

oder mit Hersteller und Modell:

```sh
lmncli linbo drivers create lenovo-21l4 --vendor LENOVO --product 21L4
```

Beides legt `/srv/linbo/drivers/lenovo-21l4/match.conf` an:

```ini
[match]
vendor = LENOVO
product = 21L4
```

- `vendor` muss genau stimmen, Groß- und Kleinschreibung zählt.
- `product` muss im Modellnamen nur *enthalten* sein: `21L4` passt auch auf
  `21L4S00P00`. Bei Lenovo kürzt `--from-host` den Modellnamen deshalb auf
  den Maschinentyp, damit das Profil für alle Ausstattungen des Modells gilt.
- `product = *` passt auf alle Modelle des Herstellers.
- `lmncli linbo drivers match` ändert Hersteller und Modell eines Profils.

### 3. Treiber ablegen

Entpackte Treiber mit `.inf`-Dateien in denselben Ordner kopieren,
Unterordner sind erlaubt:

```text
/srv/linbo/drivers/lenovo-21l4/
├── match.conf
├── netzwerk/…inf
└── grafik/…inf
```

EXE-Installer oder ZIP-Archive werden nicht verarbeitet, sie müssen vorher
entpackt werden. Die SCCM-Treiberpakete von Lenovo zum Beispiel lassen sich
mit `innoextract` entpacken.

### 4. Profil einem Image zuweisen

```sh
lmncli linbo drivers assign lenovo-21l4 win11
```

Dabei entstehen automatisch:

- `/srv/linbo/drivers/lenovo-21l4/image.conf`
- `/srv/linbo/images/win11/win11.driverpostsync`

Die `.driverpostsync` **nicht selbst anlegen oder bearbeiten.** Der Server
erkennt seine eigenen Dateien an der Kopfzeile
`# Managed-By: linuxmusterTools.linbo.driver_hooks v1`. Eine Datei ohne
diese Zeile gilt als fremd und wird nicht überschrieben; weitere Zuweisungen
für das Image schlagen dann fehl, bis die Datei entfernt wurde.

Ein Image kann beliebig viele Profile haben, ein Profil gehört zu genau
einem Image. `lmncli linbo drivers profiles` zeigt alle Profile mit ihrem
Image, `lmncli linbo drivers show lenovo-21l4` ein Profil mit den Clients,
auf die es passt.

### 5. Client synchronisieren

`Sync + Start` am Client ausführen. Der Rest passiert automatisch.

## Prüfen

```sh
lmncli linbo drivers status            # alle Clients
lmncli linbo drivers status r101-pc01  # ein Client
```

zeigt pro Client und Image, was der letzte Sync gemeldet hat:

| Spalte | Bedeutung |
|---|---|
| Synced | Zeitpunkt des Syncs, nach der Uhr des Clients |
| Result | `staged`: Treiber bereitgelegt · `no-match`: kein Profil passt auf das Modell · `no-inf`: passende Profile ohne `.inf`-Dateien · `failed`: Fehler beim Bereitlegen · `cleanup`: dem Image ist kein Profil mehr zugewiesen, alte Treiber wurden entfernt · `not-windows`: Die Partition enthält kein Windows. |
| Profiles, INF | passende Profile und Anzahl der bereitgelegten `.inf`-Dateien |
| Install | wer die Treiber installiert: `task` beim nächsten Systemstart, `runonce` bei der nächsten Anmeldung eines Administrators, `none` niemand, weil der RunOnce-Eintrag nicht in die Registry geschrieben werden konnte |
| Windows | wie die Installation in Windows ausgegangen ist, siehe unten |
| RC | Rückgabewert von `linbo_driverpostsync` |
| Current | `no`: Das Image wurde danach noch einmal ohne Treiber-Schritt synchronisiert, etwa mit einem älteren LINBO. Die Zeile beschreibt dann nicht mehr den Stand auf dem Client. |

Die Spalte **Windows** zeigt das Ergebnis von `pnputil`:

| Wert | Bedeutung |
|---|---|
| `installed` | Treiber installiert (`pnputil` 0, 1641 oder 3010) |
| `no-change` | nichts zu tun: kein passendes Gerät oder ein gleich guter Treiber ist schon aktiv (259) |
| `failed (rc)` | `pnputil` ist mit dem angegebenen Rückgabewert fehlgeschlagen |
| `not-run` | Die Installation ist vor dem nächsten Sync nicht fertig geworden: Windows wurde nicht gestartet, beim RunOnce-Weg hat sich kein Administrator angemeldet, oder der Task hat die Batch-Datei nicht ausgeführt. |
| `-` | noch keine Rückmeldung |

Dabei gilt:

- **Das Ergebnis kommt einen Sync später.** Während Windows installiert,
  läuft LINBO nicht. Erst der nächste Sync liest das Ergebnis aus
  `C:\Drivers\LINBO`, bevor er den Ordner löscht, und legt die Treiber danach
  neu bereit. Die Spalte Windows gehört also meist zur Bereitstellung vor der
  in derselben Zeile.
- Startet ein Client nur, ohne zu synchronisieren, bleibt das Ergebnis liegen
  und wird mit dem nächsten Sync gemeldet.
- Wird die Partition vor dem nächsten Sync partitioniert oder formatiert,
  geht das Ergebnis verloren. Ein Sync mit Formatieren („Neu installieren“)
  liest es vorher noch aus.

Die Meldungen liegen auf dem Server unter `/var/log/linuxmuster/linbo/`, je
Client und Image die letzte Zeile:

```text
<host>_drivers.status
202612021430 drivers: win11 format=1 result=staged profiles=lenovo-21l4 inf=12 install=task rc=0 token=0f3a9c1e5b7d2468

<host>_drivers-install.status
202612031015 install: win11 format=1 token=0f3a9c1e5b7d2468 result=installed rc=0
```

`token` ordnet das Ergebnis aus Windows der Bereitstellung zu.

Auf dem Client selbst:

| Wo | Was |
|---|---|
| `/cache/linbo-driverpostsync.log` (LINBO) | welches Profil gepasst hat und was übertragen wurde |
| `C:\Drivers\LINBO\` (Windows) | bereitgelegte Treiber, `pnputil-install.cmd`, `linbo-staging.txt` und nach der Installation `linbo-result.txt` |
| `C:\ProgramData\LINBO\Drivers\driver-install.log` (Windows) | Ausgabe von `pnputil` |

Im LINBO-Log steht auch, welcher Weg gewählt wurde: `SYSTEM startup task
detected` heißt Installation beim nächsten Start, `RunOnce fallback
registered … administrator logon required` heißt, der Task fehlt im Image.

## Zuweisung aufheben und Profil löschen

```sh
lmncli linbo drivers unassign lenovo-21l4
lmncli linbo drivers delete lenovo-21l4
```

Ein zugewiesenes Profil kann nicht gelöscht werden, erst die Zuweisung
aufheben. `delete` löscht den Profilordner mit allen Treibern. Hat ein Image
nach dem Aufheben kein Profil mehr, bleibt eine leere `.driverpostsync`
stehen. Das ist gewollt: So räumen die Clients ihre alten Treiber beim
nächsten Sync auf (Result `cleanup`).

Ohne `lmncli` gehen alle Schritte auch mit den Python-Aufrufen aus der
[README von linuxmusterTools.linbo](https://github.com/edulution-io/linuxmuster-tools/blob/lmn74/usr/lib/python3/dist-packages/linuxmusterTools/linbo/README.md#windows-driver-profiles).

## Alternativ: über die API

Profile und Zuweisungen gehen auch über `linuxmuster-api` unter
`/v1/linbo/drivers/...`, zum Beispiel die Zuweisung:

```sh
curl -X PUT -H "X-API-Key: <JWT>" -H "Content-Type: application/json" \
  -d '{"image": "win11"}' \
  https://<server>/v1/linbo/drivers/profiles/lenovo-21l4/image
```

Das JWT liefert `GET /v1/auth/` mit Benutzername und Passwort.

## Was 7.4 noch nicht kann

- Keine Oberfläche in der WebUI.
- Kein Hochladen oder Entpacken von Treibern über den Server.
- Der Status der Clients steht noch nicht in der API.
- Profile gelten für den ganzen Server, nicht pro Schule.
- Treiber, die Windows schon zum Starten braucht (z. B. Storage), müssen
  bereits im Image sein.

## Weiterführend

- [Architektur und Entwurfsentscheidungen](linbofs-windows-driver-profiles.md)
- [`lmncli linbo drivers`](https://github.com/edulution-io/linuxmuster-cli7/blob/main/usr/lib/python3/dist-packages/linuxmusterCli/typers/linbo.md#drivers)
- [README von linuxmusterTools.linbo](https://github.com/edulution-io/linuxmuster-tools/blob/lmn74/usr/lib/python3/dist-packages/linuxmusterTools/linbo/README.md)
- [PR #149](https://github.com/linuxmuster/linuxmuster-linbo7/pull/149),
  [PR #157](https://github.com/linuxmuster/linuxmuster-linbo7/pull/157)

Signed-off by: thomas@linuxmuster.net
Assisted by  : Claude
