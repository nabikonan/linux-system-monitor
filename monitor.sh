#!/bin/bash

sudo cp system_monitor.sh /usr/local/bin/
sudo chmod +x /usr/local/bin/system_monitor.sh
sudo cp system_monitor.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now system_monitor.service
