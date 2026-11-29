#!/usr/bin/env bash
# Instala Docker y Git en una instancia EC2 con Amazon Linux 2023.
# Se ejecuta UNA vez en CADA nodo (manager y workers):  bash 00-instalar-docker.sh
set -euo pipefail

sudo dnf update -y
sudo dnf install -y docker git
sudo systemctl enable --now docker
# Permite usar docker sin sudo (vale desde la proxima sesion SSH).
sudo usermod -aG docker ec2-user

docker --version
echo "Docker instalado. Cierra la sesion y vuelve a entrar para usar docker sin sudo."
