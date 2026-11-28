#!/bin/bash
set -e

CONFIG_FILE="/etc/wayvnc/config"
CONFIG_BACKUP="/etc/wayvnc/config.orig"
CONTROL_SCRIPT="/usr/sbin/wayvnc-control.py"
CONTROL_BACKUP="/usr/sbin/wayvnc-control.py.orig"

# Verifica permessi di root
if [ "$EUID" -ne 0 ]; then
    echo "Errore: esegui lo script con sudo (es. sudo ./vnc-no-password-patch.sh)"
    exit 1
fi

# Verifica presenza di wayvnc
if ! command -v wayvnc &> /dev/null; then
    echo "Errore: wayvnc non risulta installato su questo sistema."
    exit 1
fi

# Funzione di ripristino (Rollback)
rollback() {
    echo "=== Avvio ripristino configurazione originale ==="
    
    if [ -f "$CONFIG_BACKUP" ]; then
        cp -p "$CONFIG_BACKUP" "$CONFIG_FILE"
        rm -f "$CONFIG_BACKUP"
        echo "[OK] Ripristinato $CONFIG_FILE da $CONFIG_BACKUP"
    else
        echo "[INFO] Nessun backup trovato per $CONFIG_FILE"
    fi

    if [ -f "$CONTROL_BACKUP" ]; then
        cp -p "$CONTROL_BACKUP" "$CONTROL_SCRIPT"
        rm -f "$CONTROL_BACKUP"
        echo "[OK] Ripristinato $CONTROL_SCRIPT da $CONTROL_BACKUP"
    else
        echo "[INFO] Nessun backup trovato per $CONTROL_SCRIPT"
    fi

    echo "Riavvio servizi wayvnc e wayvnc-control..."
    systemctl restart wayvnc wayvnc-control
    echo "=== Ripristino completato! ==="
    exit 0
}

# Controllo argomenti
if [[ "$1" == "--uninstall" || "$1" == "-u" ]]; then
    rollback
fi

echo "=== Applicazione patch VNC senza password ==="

# 1. Backup e modifica /etc/wayvnc/config
if [ -f "$CONFIG_FILE" ]; then
    if [ ! -f "$CONFIG_BACKUP" ]; then
        cp -p "$CONFIG_FILE" "$CONFIG_BACKUP"
        echo "[OK] Backup creato: $CONFIG_BACKUP"
    else
        echo "[INFO] Backup $CONFIG_BACKUP già esistente, non sovrascritto."
    fi
else
    mkdir -p "$(dirname "$CONFIG_FILE")"
fi

cat << 'CONF' > "$CONFIG_FILE"
address=::
enable_auth=false
CONF
echo "[OK] Configurazione aggiornata in $CONFIG_FILE"

# 2. Backup e patch /usr/sbin/wayvnc-control.py
if [ ! -f "$CONTROL_SCRIPT" ]; then
    echo "Errore: $CONTROL_SCRIPT non trovato!"
    exit 1
fi

if [ ! -f "$CONTROL_BACKUP" ]; then
    cp -p "$CONTROL_SCRIPT" "$CONTROL_BACKUP"
    echo "[OK] Backup creato: $CONTROL_BACKUP"
else
    echo "[INFO] Backup $CONTROL_BACKUP già esistente, non sovrascritto."
fi

# Applica la patch preservando l'indentazione esatta
python3 - << 'PY'
script_path = "/usr/sbin/wayvnc-control.py"
with open(script_path, "r") as f:
    lines = f.readlines()

if any("# PATCH_NO_AUTH" in line for line in lines):
    print("[INFO] La patch su wayvnc-control.py è già applicata.")
else:
    new_lines = []
    patched = False
    for line in lines:
        new_lines.append(line)
        if "def is_client_allowed(self, client):" in line:
            # Rileva l'indentazione della riga def e aggiunge un livello (tab)
            indent = line[:len(line) - len(line.lstrip())]
            new_lines.append(f"{indent}\treturn True  # PATCH_NO_AUTH\n")
            patched = True
    if patched:
        with open(script_path, "w") as f:
            f.writelines(new_lines)
        print("[OK] Patch applicata con successo a wayvnc-control.py")
    else:
        print("[ERRORE] Impossibile trovare 'def is_client_allowed' nello script.")
        exit(1)
PY

# 3. Riavvio servizi
echo "Riavvio servizi wayvnc e wayvnc-control..."
systemctl restart wayvnc wayvnc-control
echo "=== Patch applicata e servizi riavviati con successo! ==="
