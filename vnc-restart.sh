#!/bin/bash
echo "=== RIAVVIO SERVIZI VNC ==="
sudo systemctl restart wayvnc wayvnc-control
echo "=== PORTA 5900 IN ASCOLTO ==="
sudo ss -tulpn | grep 5900
