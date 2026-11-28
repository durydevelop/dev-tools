#!/bin/bash
echo "=== STATO SERVIZI VNC ==="
sudo systemctl status wayvnc wayvnc-control --no-pager
echo ""
echo "=== PORTA 5900 IN ASCOLTO ==="
sudo ss -tulpn | grep 5900
